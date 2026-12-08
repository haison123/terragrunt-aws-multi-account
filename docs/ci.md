# CI: Atlantis-style flow on GitLab CI

`.gitlab-ci.yml` + `ci/`. The workflow is the one [Atlantis](https://www.runatlantis.io/)
made popular - **plan in the merge request, apply from the merge request
before it merges, one MR at a time per unit** - built from plain GitLab CI
jobs, so there is no Atlantis server to run, patch and secure.

| Atlantis | Here |
|---|---|
| `atlantis plan` on every MR push | `detect` + `plan` jobs; one MR note with the plan per unit, updated in place |
| Project locks: one open PR per project | `lock` job: one S3 lock object per unit, held until merge (+ clean post-merge plan) or close |
| `atlantis apply` comment, then merge | manual `apply` job from the MR; *Pipelines must succeed* blocks the merge until it ran |
| `apply_requirements: [approved, mergeable]` | `ci/apply_gate.py` (7 checks below) + protected environment |
| Server-side credentials | GitLab OIDC per job; each unit gets its own account's role |
| Repo-level `autoplan` `when_modified` | Terragrunt's Git filter: the units a change reaches, module files included |

## Flow

```mermaid
flowchart LR
  subgraph MR["Merge request into main"]
    D[detect<br/>Git filter] --> S[static<br/>fmt · hcl validate · validate+tflint<br/>module tests · moved/deleted units]
    D --> L[lock<br/>S3 If-None-Match]
    L --> P[plan<br/>plan role, -lock=false<br/>saved plan files]
    P --> C[checkov<br/>plan JSON]
    P --> N[mr-comment]
    C --> N
    S --> A
    N --> A{{apply - manual<br/>apply gate<br/>apply role, protected env}}
  end
  A -->|merge| M
  subgraph M["Push to main"]
    D2[detect] --> P2[plan] --> PM[post-merge<br/>clean? release locks]
  end
```

| When | Jobs | What happens |
|---|---|---|
| Any MR | `detect` | Units changed between the MR diff base and its head: `terragrunt find --filter '[base...head]'` - a unit whose directory changed, or that reads a changed file: `root.hcl`, `common.hcl`, `account.hcl`, `region.hcl`, an `_envcommon` file, **a file of its local module**. Deleted units (`terragrunt.hcl` gone at the head) and moved units (git rename) are listed apart |
| | `static:hcl` | Every `.hcl` under `aws/`, no AWS, no init: `terragrunt hcl fmt --check`, `terragrunt hcl validate` |
| | `static:validate` | The affected units: `init` + `terraform validate` (blocking), then TFLint through the hook of `aws/root.hcl` reusing the same init (not blocking; result in the MR note) |
| | `static:modules` | When `modules/` or `bootstrap/` change: `terraform fmt` + `terraform test` with a mocked AWS provider |
| | `static:ci` | When `ci/` changes: the self-tests of the CI scripts (fake S3, GitLab, git) |
| | `static:deleted-units` | Fails on a **moved** unit until the label `unit-move-approved`, on a **deleted** unit until `unit-delete-approved` |
| MR into `main` | `lock` | This MR's lock on every affected and deleted unit; another open MR holding one fails the job and is named in the note |
| | `plan` | `plan -lock=false` with the **plan role** (read-only): plan files + JSON as artifacts, `ci-out/summary.md`. Deleted units: `plan -destroy` in a worktree of the detection base |
| | `checkov` | Checkov on the plan JSON (`.checkov.yaml`): fails on security groups open to the world, reports the rest |
| | `mr-comment` | One MR note: plan table per unit, resource changes, locks, TFLint, Checkov |
| | `apply` (manual) | Only when the MR changes `aws/` or `modules/`. `ci/apply_gate.py`, then applies **the plan files this pipeline saved** with the **apply role**. Not `allow_failure`: the MR cannot merge before it is applied. Result posted as a second MR note |
| Push to `main` | `detect` + `plan` + `checkov` | The merged units, planned again. A `main` pipeline is never auto-cancelled: it covers only its own push and releases only its own MR's locks |
| | `post-merge` | Clean plan -> releases the merged MR's locks. Otherwise comments on the MR, keeps the locks, fails |
| Schedule `SCHEDULE_TASK=drift` | `detect` + `plan` + `drift:report` | Every unit of `UNIT_ENVS`; fails on any change or failed plan |
| Schedule `SCHEDULE_TASK=clean-locks` | `clean-locks` | Releases locks of closed MRs; fails on a merged MR still holding locks or a lock older than `MR_LOCK_TTL_DAYS` |
| Run pipeline (web) | `detect` + `plan` + `checkov` | `TG_UNITS="aws/... aws/..."` or `ALL_UNITS=true` (optionally `UNIT_ENVS="prd"`) |

An MR into any other branch gets the static checks only - never a lock, a
plan or an apply.

## Detection

The pipeline never plans "everything under the folder that changed". It asks
Terragrunt which units a change **reaches** (`ci/detect.sh`):

| Change in the MR | Units planned |
|---|---|
| `aws/aws-app-dev-01/ap-southeast-1/vpc/vpc/terragrunt.hcl` | that unit |
| `aws/_envcommon/rds/instances.hcl` | the rds units of every account |
| `aws/aws-app-prd-01/account.hcl` | every unit of that account |
| `aws/common.hcl` / `aws/root.hcl` | every unit |
| `modules/eks-node-group/main.tf` / `aws/_envcommon/eks/node-group.hcl` | the node group units of every cluster |
| `aws/aws-app-dev-01/ap-southeast-1/eks/app-dev/cluster.hcl` | every unit of that cluster |
| a new `eks/<cluster>/node-group-<name>/` folder | that unit; deleting the folder plans its destroy (deleted units) |
| a policy JSON of the SCP unit | the SCP unit |
| `docs/`, `README.md`, `ci/` | none (static checks only) |

Terragrunt tracks the files a unit reads in `locals` (`read_terragrunt_config`,
`file`, ...) and its module source. Files read directly in `inputs` are not
tracked: read them in `locals` (the SCP unit does). Plan only what changed, but
everything it touches - the dependents of a changed unit are not re-planned
(their inputs only change after the apply); the apply gate checks them against
`main` (check 3).

## MR locks

`ci/mr_lock.py`. One object per unit **in the unit's own state bucket**,
`s3://<state bucket>/terragrunt-mr-locks/<unit path below aws/>.json` (MR, branch,
commit, pipeline, since), written with `If-None-Match: *` so two pipelines
cannot both take a unit. All or nothing: when one unit is held by another MR,
the units this run had just taken are given back.

- Held until the MR merges **and** its post-merge plan is clean, or the MR is
  closed (`clean-locks`). A merge that leaves AWS and the code disagreeing
  keeps the lock: nobody else can build on a unit in an unknown state.
- A lock held by an MR that is already merged (its post-merge plan was not
  clean) is **taken over** by the next MR touching the unit (conditional write
  on the ETag, `took_over_from` in the lock): that MR reconciles the unit.
- Separate from Terraform's state lock (`<key>.tflock`), which lasts one command.
- `python3 ci/mr_lock.py list` / `release <iid>` by hand.

## Apply gate

`ci/apply_gate.py` refuses the apply unless:

1. the pipeline is an MR pipeline into `main`;
2. the MR is open and its head is still this pipeline's commit;
3. the branch contains the current `main`, **or** the merge would change
   nothing this pipeline did not plan. The gate builds a trial merge of
   `origin/main` into the MR head (`git merge-tree --write-tree` +
   `git commit-tree`: a commit object, no checkout) and checks both sides with
   the Git filter:
   - `...[HEAD...<trial merge>]` - what `main` brings into the MR, plus every
     unit depending on one of those: none of the MR's planned units may be in it;
   - `[origin/main...<trial merge>]` - what the MR brings into `main`, i.e. what
     post-merge plans: every one must be a unit this pipeline planned.

   So an MR behind `main` only rebases when `main` changed something it
   depends on - shared files, a dependency's outputs, a new unit reading a
   file the MR changes - not after every unrelated merge;
4. this pipeline's plans all finished, with a plan file for every unit to
   apply or destroy;
5. every affected and deleted unit is locked by this MR;
6. deleted units with resources left: env in `DESTROY_ENVS`, label
   `unit-delete-approved`, an approval by someone else if
   `DESTROY_REQUIRE_APPROVAL=true`, and no other unit in the MR (destroy and
   apply are never mixed);
7. every moved unit plans without create / destroy (its state was moved first).

Then `ci/run_units.sh apply` applies the saved plan files - no re-plan.
Terraform itself refuses a saved plan whose state changed since ("stale
plan"): re-run the pipeline. `ci/selftest_apply_gate.py` covers the gate with
30 cases.

## Deleting a unit

Delete the unit's directory in an MR of its own; the pipeline destroys its
resources before the merge.

1. `git rm -r aws/<...>/<unit>` - nothing else in the MR. A unit another unit
   still reads through `dependency` fails `static:hcl`: remove that dependency
   in an earlier MR.
2. `plan` checks out the detection base (the last `main` that has the unit) in
   a worktree and runs `plan -destroy` there; `ci/deleted_state.py` logs every
   resource still in its state. The MR note shows the destroy count.
3. Label `unit-delete-approved` once the destroy plan is what you want.
4. `apply` applies the saved destroy plans in the base worktree, one unit at a
   time, dependents first.
5. Merge. `post-merge` plans the destroy again: nothing left -> locks released.

Terragrunt's `--filter-allow-destroy` plans removed units in temporary
worktrees too, but saved plan files are not documented for them, so the
pipeline manages its own worktree and applies exactly the plan shown in the MR.

## Credentials

No AWS keys are stored anywhere, and the runner has no instance role
(`ci/setup.sh` disables IMDS). A job that needs AWS declares an ID token:

```yaml
.aws:plan:
  id_tokens:
    GITLAB_OIDC_TOKEN:
      aud: $CI_SERVER_URL
  variables:
    TG_IAC_ROLE: plan
```

`ci/setup.sh` writes the token to a file and sets `TG_AUTH_PROVIDER_CMD` to
`ci/aws_auth.py`. Terragrunt runs that command **in every unit's directory**
(dependencies included); it finds the unit's `account.hcl` and answers

```json
{"awsRole": {"roleARN": "arn:aws:iam::<account_id>:role/terragrunt-plan",
             "webIdentityToken": "<token file>", "roleSessionName": "gitlab-<job id>"}}
```

so Terragrunt calls `AssumeRoleWithWebIdentity` straight into the unit's own
account. With an auth provider set, `aws/root.hcl` generates the provider and
backend **without** `assume_role`: the saved plan holds no role ARN, and the
apply job applies it as the apply role. People (no auth provider) get an
`assume_role` into the same roles from their own session.

Each account has two roles ([`bootstrap/`](../bootstrap/README.md)):

| Role | Permissions | Trusted by (`sub` claim) |
|---|---|---|
| `terragrunt-plan` | `ReadOnlyAccess` minus data reads (S3 objects outside the state bucket, secret values, parameters, queue messages); read state; write `terragrunt-mr-locks/` | any branch of this project: `project_path:<group>/<project>:ref_type:branch:ref:*` |
| `terragrunt-apply` | `AdministratorAccess` | only jobs deploying to a **protected** environment of tier production: `...:ref:*:environment_protected:true:deployment_tier:production` |

The apply job declares `environment: terragrunt-apply` (tier production).
With the project's `ci_id_token_sub_claim_components` set to
`[project_path, ref_type, ref, environment_protected, deployment_tier]`
(GitLab 18.7+), the token of such a job ends in
`:environment_protected:true:deployment_tier:production`. A branch name
cannot contain `:`, so no branch forges that suffix.

That is what makes apply-before-merge safe in GitLab: the pipeline definition
comes from the MR branch, so an MR author could add a job of their own - but a
job that targets the protected environment only runs for the people allowed to
deploy there, and any other job's token cannot assume the apply role. MRs from
forks never match `project_path`. The plan role stays reachable from any
branch - it is the price of planning MRs - which is why it cannot read data.

Protected environments need **GitLab Premium**. On the Free tier, keep the
apply role on the protected default branch (`sub` = `...:ref:main`) and apply
after the merge instead (Terraform's usual flow, not Atlantis').

## Reading a job log

Each job starts with a banner (`ci/banner.sh`): its `JOB_DESCRIPTION`, the
pipeline, MR, commit and runner. Terragrunt jobs add the tool versions and,
per account, the state bucket and the role the job will use - the first things
to check on an `AccessDenied`. The scripts log with fixed prefixes: `[INFO]`
(a step, its input and result), `[WARN]` (unit held by another MR, moved or
deleted units), `[ERROR]` (why the job fails: each reason of a refused apply,
failed units). Terraform's output follows, one line per unit prefixed with the
unit path in brackets; the full logs are `ci-out/*.log` artifacts.

## One-time setup

1. **Branch protection**: protect `main` (push: no one), *Pipelines must
   succeed*, merge method **merge commit** (post-merge finds the MR from "See
   merge request ...!N"; squash / fast-forward fall back to the API).
2. **ID token `sub` claim** (GitLab 18.7+, Maintainer):
   ```sh
   curl --request PUT --header "PRIVATE-TOKEN: <token>" \
     --data "ci_id_token_sub_claim_components[]=project_path" \
     --data "ci_id_token_sub_claim_components[]=ref_type" \
     --data "ci_id_token_sub_claim_components[]=ref" \
     --data "ci_id_token_sub_claim_components[]=environment_protected" \
     --data "ci_id_token_sub_claim_components[]=deployment_tier" \
     "$CI_API_V4_URL/projects/<project id>"
   ```
3. **Protected environment** `terragrunt-apply` (Settings > CI/CD > Protected
   environments): allowed to deploy = the platform team; optionally required
   approvals.
4. **Accounts**: run [`bootstrap/`](../bootstrap/README.md) in every account
   that has units (state bucket, OIDC provider, both roles).
5. **Bot token**: project access token, role Reporter, scope `api` -> CI/CD
   variable `GITLAB_BOT_TOKEN`, masked, not protected (MR pipelines run on
   unprotected branches). Reporter cannot push or merge. Without it the MR
   note goes to the job log and the apply gate fails closed.
6. **Labels** `unit-delete-approved`, `unit-move-approved`.
7. **Schedules** on `main`: `SCHEDULE_TASK=drift`, one schedule per group of
   envs (e.g. `UNIT_ENVS="dev"` and `UNIT_ENVS="prd"`), each at a time its
   environments are up; `SCHEDULE_TASK=clean-locks` daily.
8. **CI image**: `CI_REGISTRY_IMAGE=registry.gitlab.com/<group>/<project> bash ci/image/build.sh`.

## Pinned tools

Every Terragrunt job runs on `CI_IMAGE` (this project's registry):
`hashicorp/terraform:$TF_VERSION` + Terragrunt, TFLint and its AWS ruleset,
python3 + boto3. Versions and checksums are the variables at the top of
`.gitlab-ci.yml`; `ci/image/Dockerfile` verifies the sha256 of each download,
and `ci/setup.sh` installs a missing tool the same way (a job on another image
still works, just slower). To change a version: edit `.gitlab-ci.yml`, bump the
`-rN` suffix of `CI_IMAGE`, build, merge. Provider binaries are cached
(`.tg-provider-cache/`, Terragrunt's provider cache); `TG_PARALLELISM` sets how
many units run at once - raise it with the runner's memory.

## Running the scripts locally

```sh
python3 ci/selftest_apply_gate.py     # 30 cases, fakes only
python3 ci/selftest_mr_lock.py        # in-memory S3, fake GitLab
python3 ci/selftest_state_backend.py  # bucket/key/role resolution, auth provider
python3 ci/selftest_unit_path.py

# what would an MR plan?
CI_MERGE_REQUEST_DIFF_BASE_SHA=$(git merge-base origin/main HEAD) ci/detect.sh
```

## Next steps

- Revert of an abandoned MR that was applied (re-apply `main` for its units).
- TFLint blocking; Checkov rules reviewed with security.
- Cross-account dependencies (a unit reading another account's outputs) work
  with the auth provider as is, but need the plan role of the other account.
