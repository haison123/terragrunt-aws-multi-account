# Root configuration - included by every unit:
#
#   include "root" {
#     path   = find_in_parent_folders("root.hcl")
#     expose = true
#   }
#
# Layers (README.md, docs/structure.md). Each layer is one small file; a unit
# only states what is specific to it:
#
#   L1  aws/root.hcl, aws/common.hcl          provider, remote state, guards, org-wide constants
#   L2  aws/<account>/account.hcl             one AWS account = one environment (id, env, OU, tags)
#   L3  aws/<account>/<region>/region.hcl     the region (or _global for region-less services)
#   L4  aws/_envcommon/<service>/<res>.hcl    a component's config shared by every account using it
#   L5  aws/<account>/<region>/<service>/<resource>/terragrunt.hcl
#                                             the unit: what differs in this account
#
# Everything below is derived from the folder of the unit, so a unit's path says
# which account, region and service it belongs to - and nothing else.

locals {
  common = read_terragrunt_config(find_in_parent_folders("common.hcl")).locals

  # L2 - the account folder (the one holding account.hcl). Units and
  # _envcommon files anchor their dependencies on it:
  #   config_path = "${local.account_dir}/<region>/<service>/<resource>"
  account_file = find_in_parent_folders("account.hcl")
  account_dir  = dirname(local.account_file)
  account      = read_terragrunt_config(local.account_file).locals

  # L3 - region.hcl of the region folder (ap-southeast-1/, _global/, ...).
  region = read_terragrunt_config(find_in_parent_folders("region.hcl")).locals

  # <region>/<service>/<resource> below the account folder.
  unit_path  = split("/", trimprefix(get_terragrunt_dir(), "${local.account_dir}/"))
  region_dir = local.unit_path[0]
  service    = try(local.unit_path[1], "")

  account_name = local.account.account_name
  account_id   = local.account.account_id
  env          = local.account.env
  aws_region   = local.region.aws_region

  # The EKS cluster of a unit under <region>/eks/<cluster>/ (cluster.hcl), "" elsewhere.
  cluster_file = find_in_parent_folders("cluster.hcl", "")
  eks_cluster  = local.cluster_file == "" ? "" : read_terragrunt_config(local.cluster_file).locals.cluster_name

  # Default tags of every resource: organisation (common.hcl), account
  # (account.hcl), and the unit that manages it - so any resource in the
  # console leads back to its folder in this repository.
  tags = merge(
    local.common.tags,
    {
      Environment    = local.env
      Account        = local.account_name
      TerragruntUnit = path_relative_to_include()
    },
    try(local.account.tags, {}),
  )

  # Who Terraform is in the account. Every account has a plan role and an
  # apply role (common.hcl iac_roles, created by bootstrap/); the state lives
  # in the account's own bucket.
  #   - CI: Terragrunt's auth provider command (ci/aws_auth.py, set through
  #     TG_AUTH_PROVIDER_CMD) gives every unit credentials of ITS account's
  #     role through GitLab OIDC. The provider and the backend use them as
  #     they are: no assume_role is generated, so a saved plan holds no role
  #     and the apply job applies it with the apply role.
  #   - People: the provider and the backend assume the role from their own
  #     session; the plan role unless TG_IAC_ROLE=apply.
  ci_auth      = get_env("TG_AUTH_PROVIDER_CMD", "") != ""
  iac_role     = get_env("TG_IAC_ROLE", "plan")
  iac_role_arn = "arn:aws:iam::${local.account_id}:role/${local.common.iac_roles[local.iac_role]}"
  state_bucket = "${local.common.state_bucket_prefix}-${local.account_name}"
  state_region = try(local.account.state_region, local.common.default_region)

  # ---------------------------------------------------------------------------
  # Layer guard. A unit is refused (plan, apply, destroy, import, refresh) when
  #   - its account has no account_id yet (skeleton: the account is not created);
  #   - the first folder below the account is not a region name or _global;
  #   - that folder and region.hcl disagree (the provider region must be the
  #     region the folder says);
  #   - its service is not in the account's allowed_services (when set): the
  #     management account runs AWS Organizations, never workloads.
  # ---------------------------------------------------------------------------
  allowed_services = try(local.account.allowed_services, [])
  layer_error = (
    local.account_id == "" ? "account ${local.account_name} has no account_id yet (account.hcl): create the account first" :
    !can(regex("^(_global|[a-z]{2}(-gov)?-[a-z]+-[0-9]+)$", local.region_dir)) ? "the first folder below the account must be a region or _global, not ${local.region_dir}" :
    local.region_dir != "_global" && local.region_dir != local.aws_region ? "folder ${local.region_dir} but region.hcl says ${local.aws_region}" :
    length(local.allowed_services) > 0 && !contains(local.allowed_services, local.service) ? "service ${local.service} is not allowed in ${local.account_name} (allowed_services: ${join(", ", local.allowed_services)})" :
    ""
  )
}

terraform_version_constraint  = ">= 1.11, < 2.0"
terragrunt_version_constraint = ">= 1.2, < 2.0"

terraform {
  # Hooks merge by name with the unit's own terraform block (which sets source).
  before_hook "layer_guard" {
    commands = ["plan", "apply", "destroy", "import", "refresh"]
    execute  = local.layer_error == "" ? ["true"] : ["sh", "-c", "echo 'BLOCKED: ${local.layer_error}' >&2; exit 1"]
  }

  # TFLint, built into Terragrunt (the unit's inputs passed as variables). Off
  # by default; the CI static:validate job sets TG_TFLINT=true. Rules: .tflint.hcl.
  before_hook "tflint" {
    commands = ["validate", "plan"]
    execute  = ["tflint", "--minimum-failure-severity=error", "--config", "${get_repo_root()}/.tflint.hcl"]
    if       = get_env("TG_TFLINT", "false") == "true"
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    provider "aws" {
      region              = "${local.aws_region}"
      allowed_account_ids = ["${local.account_id}"]
    %{~if !local.ci_auth}

      assume_role {
        role_arn     = "${local.iac_role_arn}"
        session_name = "terragrunt-${local.account_name}"
      }
    %{~endif}

      default_tags {
        tags = ${jsonencode(local.tags)}
      }
    }
  EOF
}

remote_state {
  backend = "s3"
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  # One bucket per account (created by bootstrap/), with the same identity as
  # the provider. Key = the unit's path below aws/: moving or renaming a unit
  # moves its state (docs/structure.md).
  config = merge(
    {
      bucket       = local.state_bucket
      key          = "${path_relative_to_include()}/terraform.tfstate"
      region       = local.state_region
      encrypt      = true
      use_lockfile = true

      # The bucket is created and hardened by bootstrap/: Terragrunt never changes it.
      disable_bucket_update = true
    },
    # People only (see iac_role_arn above). A for expression, not a
    # conditional: the two branches would have different object types.
    { for k, v in {
      assume_role = {
        role_arn     = local.iac_role_arn
        session_name = "terragrunt-state-${local.account_name}"
      }
    } : k => v if !local.ci_auth },
  )
}
