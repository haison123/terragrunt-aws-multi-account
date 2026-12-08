# Repository structure

The live configuration follows the layered layout Gruntwork recommends for
Terragrunt (the "classic" implicit-stack layout of `terragrunt-infrastructure-live-example`):
every folder level adds one piece of context, and a unit only states what is
specific to it.

## The five layers

| Layer | File | Holds | Read by |
|---|---|---|---|
| **L1** organisation | `aws/root.hcl`, `aws/common.hcl` | provider, remote state, guards, org-wide constants (name, home region, roles, tags) | every unit (`include "root"`) |
| **L2** account | `aws/<account>/account.hcl` | account id, env, OU, name prefix, tags, allowed services | root.hcl, `_envcommon`, units |
| **L3** region | `aws/<account>/<region>/region.hcl` | the AWS region and its AZs (`_global/region.hcl` for region-less services) | root.hcl, `_envcommon` |
| **L4** component | `aws/_envcommon/<service>/<resource>.hcl` | module source, dependencies, inputs and defaults shared by every account that runs the component | units (`include "envcommon"`) |
| **L5** unit | `aws/<account>/<region>/<service>/<resource>/terragrunt.hcl` | what differs in THIS account: a CIDR, a size, a version | Terragrunt |

```
aws/
├── root.hcl                     L1 provider, state, layer guard
├── common.hcl                   L1 org constants
├── _envcommon/                  L4 one file per component
│   ├── vpc/{vpc,security-groups}.hcl
│   ├── ec2/instances.hcl
│   ├── eks/{cluster,node-group,addons,pod-identity,access-entries}.hcl
│   ├── eks/versions.hcl         add-on builds per Kubernetes version (data)
│   ├── rds/instances.hcl
│   ├── s3/buckets.hcl
│   └── iam/roles.hcl
├── aws-app-dev-01/              L2 one folder per AWS account
│   ├── account.hcl
│   ├── _global/                 L3 region-less services (IAM, ...)
│   │   ├── region.hcl
│   │   └── iam/roles/terragrunt.hcl
│   └── ap-southeast-1/          L3
│       ├── region.hcl
│       ├── vpc/vpc/terragrunt.hcl                 L5 units
│       ├── vpc/security-groups/terragrunt.hcl
│       ├── ec2/instances/terragrunt.hcl
│       ├── rds/instances/terragrunt.hcl
│       ├── s3/buckets/terragrunt.hcl
│       └── eks/app-dev/                           one folder per cluster
│           ├── cluster.hcl                        name + Kubernetes version
│           ├── cluster/terragrunt.hcl             control plane
│           ├── node-group-general-1-37/terragrunt.hcl
│           ├── addons/terragrunt.hcl
│           ├── pod-identity/terragrunt.hcl
│           └── access-entries/terragrunt.hcl
├── aws-app-prd-01/              same units, production values
├── aws-management-shared-01/    Organizations only (SCPs)
└── aws-<function>-<env>-NN/     skeleton accounts: account.hcl, no units yet
```

There is no `env/` level: **one AWS account is one environment**, so the
account folder is the environment, and an account can move between OUs
without its code moving.

## How a unit is put together

`_envcommon` exists because the same component runs in several accounts: the
RDS instances, the EKS node groups of dev and of production are one design
with different sizes. Written once in `_envcommon/<service>/<resource>.hcl`
(module source, dependencies, shared inputs, defaults), each account's unit
keeps only its differences - so the diff between dev and production is the
diff between two small files, and a fix to the component reaches every
account in one MR (CI plans all the units that include it).

A unit includes the root and, when the component is used by more than one
account, its `_envcommon` file:

```hcl
# aws/aws-app-prd-01/ap-southeast-1/rds/instances/terragrunt.hcl
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/rds/instances.hcl"
  expose = true
}

inputs = {
  defaults = merge(include.envcommon.locals.defaults, {
    instance_class          = "db.m7g.large"
    multi_az                = true
    backup_retention_period = 30
  })
}
```

- The `_envcommon` file sets `terraform.source`, the `dependency` blocks and the
  inputs every account shares. It derives names and placement from the layers
  above (`account.hcl` name prefix, `region.hcl` region), so it never names an
  account.
- The unit's `inputs` win over the included ones **key by key** (Terragrunt's
  shallow merge). Top-level inputs are overridden directly (a node group's
  `instance_types`); a component whose tunables sit in one map keeps it in
  `locals` - `defaults` - so a unit changes one value with
  `merge(include.envcommon.locals.defaults, {...})` instead of restating all.
- To add to a nested map built from dependency outputs, a unit sets
  `merge_strategy = "deep"` on its envcommon include: its inputs are merged
  into the component's recursively (dev's `access-entries` adds one policy to
  the `developers` entry).
- A component used by one account only (the SCPs of the management account)
  is written in its unit, without an `_envcommon` file.

`root.hcl` exposes what the folders say - `include.root.locals.account_id`,
`.env`, `.aws_region`, `.eks_cluster`, `.tags` - so units and `_envcommon`
files read context, never repeat it.

## Placement rules

| Rule | Enforced by |
|---|---|
| A unit lives at `aws/<account>/<region or _global>/<service>/<resource>` | layer guard |
| The region folder and `region.hcl` agree | layer guard |
| An account without `account_id` (skeleton) has no runnable unit | layer guard, `ci/aws_auth.py` |
| The management account runs only `organizations`, `sso`, `budgets` (`allowed_services`) | layer guard |
| Region-less services (IAM, Organizations, Route 53 zones) live under `_global/` (provider region us-east-1) | convention |
| Everything whose life follows an EKS cluster lives under `eks/<cluster>/` with a `cluster.hcl` | convention (`include.root.locals.eks_cluster`) |
| Dependencies are anchored on the account folder: `"${local.account_dir}/<region>/<service>/<resource>"`, or inside a cluster on its folder: `"${local.cluster_dir}/cluster"` | convention: moving a unit inside its account keeps its dependents valid |
| Mock outputs only for `init` and `validate` | convention: a `plan` never runs on invented values |

### Layer guard

`root.hcl` computes `layer_error` from the unit's path and refuses `plan`,
`apply`, `destroy`, `import` and `refresh` (a `before_hook`) when it is set:

```
BLOCKED: account aws-network-prd-01 has no account_id yet (account.hcl): create the account first
BLOCKED: service vpc is not allowed in aws-management-shared-01 (allowed_services: organizations, sso, budgets)
BLOCKED: folder us-east-1 but region.hcl says ap-southeast-1
```

It catches the mistakes code review misses: a unit pasted into the wrong
account or region folder would otherwise plan happily against the wrong
provider configuration.

## Naming

| What | Convention | Example |
|---|---|---|
| Account folder | `aws-<function>-<env>-<NN>` | `aws-app-prd-01`, `aws-network-nonprd-01` |
| Resource names | `<workload>-<env>-<what>` (`account.hcl` `name_prefix`) | `app-prd-vpc`, `app-prd-postgres` |
| S3 buckets | `<org>-<name_prefix>-<what>` (globally unique) | `example-app-prd-assets` |
| EKS node groups | `<purpose>-<k8s version>` - a version upgrade creates new groups | `general-1-37` |
| Tags | `Organization`, `ManagedBy`, `Repository` (common.hcl), `Environment`, `Account`, `TerragruntUnit` (root.hcl), account tags | `TerragruntUnit = aws-app-prd-01/ap-southeast-1/vpc/vpc` |

`TerragruntUnit` leads from any resource in the console back to its folder.

## EKS clusters

A cluster is a folder of units, one per lifecycle, so adding a workload's IAM
association never touches the control plane's state, and each piece has its
own plan:

| Unit | Module | Holds | Runs after |
|---|---|---|---|
| `cluster.hcl` | - | `cluster_name`, `kubernetes_version` (read by every unit below) | - |
| `cluster/` | `eks-cluster` | control plane, KMS key, cluster + node security groups, the add-ons a node needs to become Ready (`vpc-cni`, `kube-proxy`, `eks-pod-identity-agent`), cluster-admin access entries | `vpc/vpc` |
| `node-group-<name>/` | `eks-node-group` | one managed node group with its launch template (encrypted gp3, IMDSv2 hop 1) and node role (SSM) | `cluster/` |
| `addons/` | `eks-addons` | add-ons that run as Deployments: `coredns`, `aws-ebs-csi-driver` (Pod Identity), `metrics-server` | every `node-group-*/` (its `dependencies` block is built from the folders) |
| `pod-identity/` | `eks-pod-identity` | service account -> IAM role associations; the roles are in `_global/iam/roles` | `cluster/`, `iam/roles` |
| `access-entries/` | `eks-access-entries` | who else may use the API: the SSM bastion (view), developers (view; dev also edits `app`) | `cluster/`, `ec2/instances` |

Why `addons/` is apart from `cluster/`: an add-on whose pods cannot be
scheduled stays `DEGRADED`, and Terraform waits for `ACTIVE` until it times
out. Created with the control plane, before the node-group units exist,
`coredns` would fail every first apply.

Add-on builds are pinned per Kubernetes version in
[`_envcommon/eks/versions.hcl`](../aws/_envcommon/eks/versions.hcl): a cluster
takes the line of its `kubernetes_version`, so add-ons move with the cluster
version, one environment at a time.

### Node groups and upgrades

The node group name ends with the Kubernetes version it runs and the module
reads the version from it (`general-1-37` -> 1.37); the unit's folder is
`node-group-<name>`, and the `_envcommon` file takes the name from the folder.
A group never changes version in place. Upgrading a cluster from 1.37 to 1.38:

1. Add the `"1.38"` line to `_envcommon/eks/versions.hcl`, set
   `kubernetes_version = "1.38"` in `<cluster>/cluster.hcl`. The MR plans the
   units of that cluster; only the control plane and the add-ons change (the
   1.37 nodes keep running: EKS supports nodes older than the control plane).
2. Copy `node-group-general-1-37/` to `node-group-general-1-38/`. The MR
   plans one new node group.
3. Cordon and drain the 1.37 nodes (`kubectl drain`), outside Terraform.
4. Delete `node-group-general-1-37/`. CI plans its destroy from the base
   commit (deleted units, [docs/ci.md](ci.md)).

Dev first, production when dev is proven: each step is one small MR per
account. The AMI release of a group is fixed when it is created (no "latest"
lookup at plan time, which would roll the nodes on any apply); set
`ami_release_version` in the unit to move it on purpose.

## State

One S3 bucket per account, in that account: `<state_bucket_prefix>-<account_name>`
(created by [`bootstrap/`](../bootstrap/README.md)). The key is the unit's path
below `aws/`, locking is S3-native (`use_lockfile`):

```
s3://example-tfstate-aws-app-prd-01/aws-app-prd-01/ap-southeast-1/vpc/vpc/terraform.tfstate
```

A unit's credentials, its resources and its state are all in the same account,
so one role per account covers everything a plan or an apply touches, and
deleting an account takes its state with it.

### Moving or renaming a unit

The state key follows the path, so moving a unit is moving its state. CI
flags a moved unit (`static:deleted-units`, label `unit-move-approved`) and the
apply gate refuses it until its plan shows no create/destroy:

```sh
cd aws/aws-app-dev-01/ap-southeast-1/ec2
(cd instances && TG_IAC_ROLE=apply terragrunt run -- state pull > /tmp/instances.tfstate)
git mv instances bastion
(cd bastion && TG_IAC_ROLE=apply terragrunt run -- state push /tmp/instances.tfstate)
(cd bastion && terragrunt plan)   # must show "No changes"
```

After the merge, delete the old state object. Inside one unit, prefer
`moved {}` blocks: they need no state surgery.

## Modules

Units use the local wrapper modules in [`modules/`](../modules/README.md)
(sourced with `${get_repo_root()}/modules//<name>`), each wrapping a pinned
[terraform-aws-modules](https://github.com/terraform-aws-modules) module to
create many resources of one kind from a `defaults` + map input, with the
organisation's guardrails built in.

Local modules keep this showcase self-contained: a module change and the units
it affects are planned in the same MR (Terragrunt's Git filter tracks the
module files each unit reads). The price is that every account gets a module
change at once. In a larger organisation the wrappers move to their own
repository with tags, and units pin `?ref=vX.Y.Z` - dev first, production
when proven.

Every unit commits its `.terraform.lock.hcl` (hashes for every platform), so a
provider version changes only through a reviewed MR.

## Adding things

**A unit for an existing component** - create the folder, include root +
envcommon, set only what differs. `terragrunt hcl fmt`, then open an MR: CI
plans it.

**A new component** - add the module under `modules/` (with a test), an
`_envcommon/<service>/<resource>.hcl`, and the units. Declare dependencies on
`local.account_dir` paths with init/validate mocks.

**A new account** - create it in AWS Organizations, add
`aws/<account>/account.hcl` (id, env, OU, name prefix), run
[`bootstrap/`](../bootstrap/README.md) in it, then add region folders and
units. Until `account_id` is set, the layer guard refuses its units.

**A new region** - `aws/<account>/<region>/region.hcl`, and allow it in the
`region-allowlist` SCP.
