# Wrapper modules

Each module wraps one [terraform-aws-modules](https://github.com/terraform-aws-modules)
module, pinned to an exact version, and turns it into a **collection**: one
unit creates many resources of one kind from a `defaults` object and a map of
items. The organisation's guardrails are fixed in the wrapper, so a unit cannot
turn them off. Where terraform-aws-modules has no module for a resource (it
creates EKS add-ons, access entries and Pod Identity associations only inside
its `eks` module), the wrapper uses plain resources with the same pattern.

| Module | Wraps | Creates | Fixed guardrails |
|---|---|---|---|
| `vpc` | `vpc` 6.9.0 (+ `vpc-endpoints`) | one VPC: private / public / database subnets computed from the CIDR, NAT (`single`, `per_az`, `none`), S3 gateway endpoint, flow logs | default security group stripped, EKS / load balancer subnet tags |
| `security-groups` | `security-group` 6.0.0 | security groups from a map; rules from CIDRs, prefix lists, other groups of the map (by key) or self | public ingress (0.0.0.0/0, ::/0) needs `allow_public_ingress`; every rule has a source |
| `ec2-instances` | `ec2-instance` 6.4.1 | instances from a map, spread over the given subnets | IMDSv2, encrypted gp3, no public IP, SSM agent role always attached |
| `rds-instances` | `rds` 7.2.2 | DB instances from a map (PostgreSQL by default) | encrypted, master password in Secrets Manager, not public |
| `s3-buckets` | `s3-bucket` 5.18.0 | buckets from a map | all public access blocked, bucket owner enforced, TLS only, SSE, lifecycle (noncurrent versions, multipart) |
| `iam-roles` | `iam` 6.12.0 (`iam-role`) | roles from a map: AWS service, EKS Pod Identity or role trust; managed + inline policies | a trust is required; no `*` action on `*` resource |
| `eks-cluster` | `eks` 21.30.2 | one control plane: KMS, cluster + node security groups, node DaemonSet add-ons, cluster-admin access entries | API authentication mode, private endpoint by default (never 0.0.0.0/0), IRSA off (Pod Identity agent required), add-ons that need nodes refused |
| `eks-node-group` | `eks` 21.30.2 (`eks-managed-node-group`) | one managed node group, its launch template and node role | name ends with its Kubernetes version (read from it), AMI fixed at creation, IMDSv2 hop 1, encrypted gp3, SSM on the node role |
| `eks-addons` | - | EKS add-ons that run on nodes, with their Pod Identity association | pinned version required, `preserve`, never overwrites a self-managed install on create |
| `eks-pod-identity` | - | Pod Identity associations from a map | one association per service account, role ARN checked |
| `eks-access-entries` | - | access entries + access policy associations (cluster or namespace scope) | no cluster-admin (granted with the cluster), no `system:masters`, an entry must grant something |
| `organizations-scps` | - | SCPs from a map of JSON documents + their attachments | JSON valid and within the 5120-character limit |

## The pattern

```hcl
locals {
  instances = { for k, v in var.instances : k => {
    instance_class = coalesce(v.instance_class, var.defaults.instance_class)
    multi_az       = coalesce(v.multi_az, var.defaults.multi_az)
    # ...
  } }
}

module "db" {
  source   = "terraform-aws-modules/rds/aws"
  version  = "7.2.2"
  for_each = local.instances

  identifier     = "${var.name_prefix}-${each.key}"
  instance_class = each.value.instance_class
  multi_az       = each.value.multi_az
  # ...
  storage_encrypted           = true # guardrails: not inputs
  manage_master_user_password = true
  publicly_accessible         = false
}
```

- **Placement is a top-level input** (subnets, security groups, VPC): one unit
  = one network placement, read from dependencies.
- **`defaults` holds sizing and behaviour**; an item overrides only what it
  sets. Units tune per environment with
  `merge(include.envcommon.locals.defaults, {...})` (docs/structure.md).
- **Names** come from `name_prefix` + the map key (`app-prd` + `postgres`), so
  a key is a stable identity: renaming it replaces the resource.

## Tests

Every module has `tests/<module>.tftest.hcl`: `terraform test` with a mocked
AWS provider (`_mocks/aws.tfmock.hcl` gives realistic values where AWS
validates them), plan only - no account, no credentials. They check the
guardrails and the validations (e.g. a security group open to the world
without `allow_public_ingress` is rejected).

```sh
cd modules/vpc && terraform init -backend=false && terraform test
```

CI runs them in `static:modules` when `modules/` changes.

## Versioning

These modules live in the live repository to keep the showcase in one place:
an MR that changes a module plans every unit using it, and the change reaches
every account at once. For production-scale use, move them to their own
repository, tag releases, and pin units to `?ref=vX.Y.Z` so dev takes a new
version before production.
