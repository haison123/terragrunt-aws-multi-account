# terragrunt-aws-multi-account

A Terragrunt live repository for a multi-account AWS organisation, built to
show two things:

1. **A layered repository structure**, after Gruntwork's recommended layout:
   organisation → account → region → component → unit, each layer one small
   file, each unit only what is specific to it.
2. **An Atlantis-style CI flow on plain GitLab CI**: plan in the merge request,
   per-unit locks, apply from the merge request before it merges - with
   per-account OIDC roles instead of stored keys, and no Atlantis server.

The sample workload ("app") runs in a dev and a production account: VPC,
security groups, EC2, EKS, RDS, S3 and IAM, built from local wrapper modules
around [terraform-aws-modules](https://github.com/terraform-aws-modules).

| | |
|---|---|
| Tools | Terraform 1.15, Terragrunt 1.2 (`.terraform-version`, `.terragrunt-version`) |
| Cloud | AWS Organizations: 9 accounts, 3 implemented (management, app dev, app prd), 6 skeletons |
| CI | GitLab CI, GitLab OIDC → per-account IAM roles |
| Docs | [structure](docs/structure.md) · [CI](docs/ci.md) · [AWS organisation](docs/aws-organization.md) · [modules](modules/README.md) · [bootstrap](bootstrap/README.md) |

---

## 1. Layer structure

Every folder level adds one piece of context. A unit's path says which
account, region and service it belongs to - and `root.hcl` derives the
provider, the state location and the guards from that path alone.

```
aws/
├── root.hcl ─────────────────── L1  provider · remote state · layer guard
├── common.hcl ───────────────── L1  org name, home region, roles, tags
├── _envcommon/ ──────────────── L4  one file per component, shared by all accounts
│   ├── vpc/vpc.hcl
│   ├── rds/instances.hcl
│   └── eks/{cluster,node-group,addons,pod-identity,access-entries}.hcl
├── aws-app-prd-01/
│   ├── account.hcl ──────────── L2  account id, env, OU, name prefix, tags
│   ├── _global/
│   │   ├── region.hcl ───────── L3  region-less services (IAM)
│   │   └── iam/roles/terragrunt.hcl
│   └── ap-southeast-1/
│       ├── region.hcl ───────── L3  region + AZs
│       ├── vpc/vpc/terragrunt.hcl ──────────── L5  units: only what differs here
│       ├── rds/instances/terragrunt.hcl
│       └── eks/app-prd/                         one folder per cluster
│           ├── cluster.hcl                      name + Kubernetes version
│           ├── cluster/terragrunt.hcl           control plane
│           ├── node-group-general-1-37/         one unit per node group
│           ├── addons/                          coredns, EBS CSI, metrics-server
│           ├── pod-identity/                    service account -> IAM role
│           └── access-entries/                  who may use the Kubernetes API
├── aws-app-dev-01/ ...           same units, dev values
└── aws-management-shared-01/     Organizations only - SCPs
```

| Layer | File | Holds |
|---|---|---|
| L1 organisation | `root.hcl`, `common.hcl` | provider + state generation, layer guard, org constants |
| L2 account | `<account>/account.hcl` | one AWS account = one environment: id, env, OU, name prefix, tags |
| L3 region | `<account>/<region>/region.hcl` | region and AZs; `_global/` for IAM-like services |
| L4 component | `_envcommon/<service>/<resource>.hcl` | module source, dependencies, shared inputs and tunable defaults |
| L5 unit | `<account>/<region>/<service>/<resource>/terragrunt.hcl` | the values that differ in this account |

### One component, two environments

The component is written once ([`_envcommon/rds/instances.hcl`](aws/_envcommon/rds/instances.hcl)):
module source, dependencies on the account's VPC and security groups, names
from `account.hcl`, and the tunables in `locals.defaults`. Each unit changes
only what differs:

```hcl
# aws/aws-app-dev-01/ap-southeast-1/rds/instances/terragrunt.hcl
inputs = {
  defaults = merge(include.envcommon.locals.defaults, {
    deletion_protection     = false
    skip_final_snapshot     = true
    backup_retention_period = 1
  })
}

# aws/aws-app-prd-01/ap-southeast-1/rds/instances/terragrunt.hcl
inputs = {
  defaults = merge(include.envcommon.locals.defaults, {
    instance_class          = "db.m7g.large"
    multi_az                = true
    backup_retention_period = 30
  })
}
```

Environment parity is code parity: the diff between dev and production is
those few lines.

### An EKS cluster is a folder of units

Each part of a cluster with its own lifecycle is its own unit, so its own
state and its own plan: a new IAM association for a workload never touches
the control plane.

```
eks/app-dev/
├── cluster.hcl                  cluster_name, kubernetes_version
├── cluster/                     control plane + node DaemonSet add-ons + admin access
├── node-group-general-1-37/     name = purpose + Kubernetes version of its nodes
├── addons/                      coredns, EBS CSI (Pod Identity), metrics-server
├── pod-identity/                service account -> IAM role (roles in _global/iam/roles)
└── access-entries/              bastion and developers (view; dev also edits `app`)
```

Terragrunt orders them: `cluster` -> `node-group-*` -> `addons` (add-ons that
need nodes would wait `DEGRADED` until the apply times out if created with the
control plane). A node group reads its version from its folder name, so an
upgrade is a new `node-group-general-1-38/` plus deleting the old folder -
both ordinary MRs ([docs/structure.md](docs/structure.md#eks-clusters)).

### The path is enforced, not just conventional

`root.hcl` checks every unit against the layers above it before `plan`,
`apply`, `destroy`, `import` and `refresh`:

```
BLOCKED: account aws-network-prd-01 has no account_id yet (account.hcl): create the account first
BLOCKED: service vpc is not allowed in aws-management-shared-01 (allowed_services: organizations, sso, budgets)
BLOCKED: folder us-east-1 but region.hcl says ap-southeast-1
```

A unit pasted into the wrong folder never plans against the wrong account or
region, and the management account can only ever hold Organizations
resources.

### What the layers buy

- **One account = one environment.** No `env/` folder level; isolation is the
  AWS account. Workloads stay out of the management account.
- **Per-account state.** `s3://example-tfstate-<account>/<unit path>/terraform.tfstate`,
  S3-native locking. A unit's credentials, resources and state are all in one
  account.
- **Dependencies anchored on the account folder**, mock outputs for
  `init`/`validate` only - a plan never runs on invented values.
- **Wrapper modules with guardrails** (`modules/`): many resources per unit
  from `defaults` + a map; encryption, IMDSv2, no public databases, no
  world-open security groups without an explicit opt-in. Each has a
  `terraform test` suite with a mocked provider.

Details: [docs/structure.md](docs/structure.md).

---

## 2. CI flow (Atlantis-style)

```mermaid
sequenceDiagram
    autonumber
    actor Dev
    participant MR as Merge request
    participant CI as GitLab CI
    participant AWS as AWS (unit's own account)
    Dev->>MR: push branch
    CI->>CI: detect - units the change reaches (Terragrunt Git filter)
    CI->>CI: static - fmt, hcl validate, validate + TFLint, module tests
    CI->>AWS: lock - one S3 object per unit (If-None-Match)
    CI->>AWS: plan - plan role (read-only), saved plan files
    CI->>MR: checkov on the plan JSON, plan note per unit
    Dev->>CI: run "apply" (manual, protected environment)
    CI->>CI: apply gate - MR open at this head, locks held, main has not moved under it
    CI->>AWS: apply the SAVED plans - apply role
    Dev->>MR: merge
    CI->>AWS: post-merge plan - clean? release the locks
```

| Step | What makes it safe |
|---|---|
| **Detect** | `terragrunt find --filter '[base...head]'`: a unit is planned when its folder changed **or a file it reads changed** - `account.hcl`, an `_envcommon` file, a module file. A module change plans every unit using it; a docs change plans nothing |
| **Lock** | One lock per unit per open MR, in the unit's state bucket, written with `If-None-Match: *`. Two MRs never plan/apply the same unit; a lock is released only when the merged code and AWS agree (clean post-merge plan) |
| **Plan** | Read-only role, `-lock=false`; the plan files are kept as artifacts. Checkov scans the plan JSON (the resources as they will really be), and one MR note shows every unit's changes |
| **Apply** | Manual, from the MR, **only the saved plans** - no re-plan. The gate refuses when the MR moved, a plan failed, a lock is missing, or `main` changed something this MR depends on (trial merge + Git filter, so unrelated merges do not force a rebase) |
| **Merge** | *Pipelines must succeed*: an MR that changes infrastructure cannot merge unapplied. The post-merge plan proves it; drift schedules keep proving it |
| **Delete / move** | A deleted unit is planned as a destroy from the base commit and destroyed by the same manual job (label `unit-delete-approved`); a moved unit (its state key changes) is refused until its state moved |

### Credentials: OIDC, per account, plan vs apply

No AWS keys anywhere. Each job's GitLab ID token goes to Terragrunt's
**auth provider** ([`ci/aws_auth.py`](ci/aws_auth.py)), which Terragrunt runs
in every unit's directory: it returns the role **of that unit's account**, so
one pipeline spanning dev, prd and management gets three sets of credentials,
each valid in one account only.

| Role (every account) | Can | Trusted by |
|---|---|---|
| `terragrunt-plan` | read configuration (not data), read state, write MR locks | any branch pipeline of the project |
| `terragrunt-apply` | administer | only jobs deploying to the **protected** `terragrunt-apply` environment (the ID token's `sub` carries `environment_protected:true`) |

That closes the classic hole of apply-before-merge on GitLab: an MR author can
edit the pipeline, but no job of theirs can assume the apply role unless they
are allowed to deploy to the protected environment. Saved plans contain no
role ARN (`root.hcl` generates no `assume_role` when the auth provider is
set), so the plan made by the plan role is applied by the apply role.

Details: [docs/ci.md](docs/ci.md).

---

## Repository map

| Path | What |
|---|---|
| [`aws/`](aws) | the live configuration: `root.hcl`, `common.hcl`, `_envcommon/`, one folder per account |
| [`modules/`](modules) | wrapper modules + `terraform test` suites |
| [`ci/`](ci) | pipeline scripts: detection, locks, apply gate, auth provider, MR notes - with self-tests |
| [`.gitlab-ci.yml`](.gitlab-ci.yml) | the pipeline |
| [`bootstrap/`](bootstrap) | per-account prerequisites: state bucket, GitLab OIDC provider, plan/apply roles |
| [`docs/`](docs) | structure, CI, AWS organisation |

## Getting started

1. **Make it yours**: replace the placeholders - `example` in `aws/common.hcl`
   (org name, bucket prefix), the account ids in each `account.hcl`
   (`111111111111`, `222222222222`, `999999999999`), the OU ids in
   `aws-management-shared-01/account.hcl`.
2. **Bootstrap** each account with units ([bootstrap/](bootstrap/README.md)),
   and do the GitLab one-time setup ([docs/ci.md](docs/ci.md#one-time-setup)).
3. **Work locally** with your own SSO session (the plan role by default):

   ```sh
   terragrunt hcl fmt --working-dir aws             # format
   terragrunt find --working-dir aws --dag          # units in dependency order
   cd aws/aws-app-dev-01/ap-southeast-1/vpc/vpc
   terragrunt plan                                   # as terragrunt-plan
   ```

   Changes go through a merge request; `TG_IAC_ROLE=apply` exists for
   break-glass only.

Checks that need no AWS account:

```sh
terragrunt hcl fmt --check --working-dir aws && terragrunt hcl validate --working-dir aws
for m in modules/*/ bootstrap/; do (cd $m && terraform init -backend=false >/dev/null && terraform test); done
for t in ci/selftest_*.py; do python3 $t; done
```

## Design decisions

| Decision | Why | Trade-off |
|---|---|---|
| Classic `_envcommon` layout, not `terragrunt.stack.hcl` | every unit is a real folder: easy to review, `git log` per unit, the Git filter works per folder | some boilerplate per unit (two `include` blocks) |
| One account per environment | strongest isolation AWS offers; no env folder level | more accounts to bootstrap (a StackSet does it at scale) |
| Per-account state bucket | state, resources and credentials share one account; no central bucket every pipeline can write | one bucket per account |
| Local wrapper modules | one MR changes a module and plans every unit using it | every account gets a module change at once - at scale, version modules in their own repo |
| Atlantis flow on GitLab CI | no server to run; plans and applies are pipeline jobs with artifacts and audit | the apply-before-merge safety relies on protected environments (GitLab Premium) |
| Apply only saved plans | what was reviewed is what is applied; Terraform refuses a stale plan | a pipeline re-run after any change in the meantime |

## Status

This repository is a reference design, not a running estate: the
configuration, modules and CI scripts are validated without an AWS account -
`hcl validate`, `terraform validate` of every unit, `terraform test` of every
module and of `bootstrap/` (mocked provider), the self-tests of the CI scripts,
and the Git-filter detection on real commits. Account ids, OU ids and the
GitLab project path are placeholders.
