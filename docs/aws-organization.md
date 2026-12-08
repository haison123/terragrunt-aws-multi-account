# AWS organisation

A multi-account layout after AWS's *Organizing Your AWS Environment Using
Multiple Accounts*: the management account only governs, every workload
environment is its own account, shared capabilities (network, security, logs)
live in accounts of their own. The repository mirrors it one folder per
account (`aws/<account>/`).

## OUs and accounts

```
Root
├── aws-management-shared-01      Organizations, IAM Identity Center, billing - no workloads
├── Security
│   ├── aws-security-shared-01    GuardDuty / Security Hub / Access Analyzer delegated admin
│   ├── aws-logarchive-shared-01  organisation CloudTrail, Config, flow logs (immutable)
│   └── aws-backup-shared-01      central AWS Backup vaults (vault lock)
├── Infrastructure
│   ├── aws-network-prd-01        Transit Gateway, egress / inspection VPC (production)
│   ├── aws-network-nonprd-01     the same for dev
│   └── aws-platform-prd-01       CI runners, container registry, artifact buckets
├── Workloads
│   ├── Prd
│   │   └── aws-app-prd-01        the "app" workload, production
│   └── Dev
│       └── aws-app-dev-01        the "app" workload, dev
└── Sandbox                       personal / experiment accounts
```

| Account | OU | env | In this repo |
|---|---|---|---|
| `aws-management-shared-01` | Root | shared | SCPs (`_global/organizations/scps`); `allowed_services` = organizations, sso, budgets |
| `aws-app-dev-01` | Workloads/Dev | dev | VPC, security groups, EC2, EKS, RDS, S3, IAM - the sample workload |
| `aws-app-prd-01` | Workloads/Prd | prd | the same units, production values |
| `aws-security-shared-01`, `aws-logarchive-shared-01`, `aws-backup-shared-01` | Security | shared | skeleton (`account.hcl` without `account_id`) |
| `aws-network-prd-01`, `aws-network-nonprd-01`, `aws-platform-prd-01` | Infrastructure | prd / nonprd | skeleton |

A skeleton account documents the target layout; the layer guard refuses any
unit in it until its `account_id` is set and it is bootstrapped.

**Why no workload in the management account**: SCPs never apply to it, its
administrators can change the whole organisation, and its blast radius is
everything. `allowed_services` in its `account.hcl` makes `root.hcl` refuse a
VPC, a cluster or a database there.

**Why one account per environment**: the account is the strongest isolation
boundary AWS has (IAM, quotas, billing, blast radius). Dev and production
never share a role, a VPC or a state bucket, and environment parity is code
parity: the same `_envcommon` component with different unit values.

## Naming

`aws-<function>-<env>-<NN>`:

| Part | Values |
|---|---|
| function | `app` (a workload), `network`, `platform`, `security`, `logarchive`, `backup`, `management` |
| env | `dev`, `stg`, `prd`, `nonprd` (shared by dev + stg), `shared` (no environment), `sandbox` |
| NN | `01`, `02`, ... when a function needs more than one account per env |

`env` is also a field of `account.hcl`: CI groups units by it (drift
schedules, `DESTROY_ENVS`).

## IP plan

| Range | Use |
|---|---|
| `10.10.0.0/16` | `aws-app-dev-01` VPC |
| `10.20.0.0/16` | `aws-app-prd-01` VPC |
| `10.0.0.0/16` | reserved: network hub VPCs (egress / inspection) |
| `10.30.0.0/16` - `10.250.0.0/16` | next workload accounts, one /16 each |

Inside a workload VPC (`modules/vpc`, 3 AZs): private subnets `/19` per AZ
(EKS nodes and pods), public `/22` per AZ (load balancers, NAT), database
`/22` per AZ. Non-overlapping ranges keep a later Transit Gateway or peering
possible.

## Service control policies

`aws/aws-management-shared-01/_global/organizations/scps/` - one unit, the
policy documents as JSON files reviewed like code:

| Policy | Attached to | Denies |
|---|---|---|
| `deny-leave-organization` | Root | `organizations:LeaveOrganization` |
| `protect-security-baseline` | Root | stopping / deleting CloudTrail, Config, GuardDuty, Security Hub, Access Analyzer (except the apply role) |
| `protect-terraform-state` | Root | changing the `example-tfstate-*` buckets except by the apply role; changing the plan / apply roles except by the organisation admin role |
| `deny-root-user` | Security, Infrastructure, Workloads, Sandbox | any action by a member account's root user |
| `region-allowlist` | Workloads, Sandbox | any regional API outside `ap-southeast-1` (+ `us-east-1` for global services) |

SCPs never apply to the management account; that is one more reason it holds
nothing else.
