# Service control policies of the organisation. The management account holds
# them because only it can; SCPs never apply to the management account itself.
# One collection unit: the policy documents are the JSON files of policies/,
# reviewed like code, their targets the organisation ids of account.hcl.
# No _envcommon: a component used by one account only is written in its unit.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = "${get_repo_root()}/modules//organizations-scps"
}

locals {
  account = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  ou      = local.account.organizational_units

  # Read in locals, not in inputs: Terragrunt tracks files read here, so the
  # Git filter in CI plans this unit when a policy document changes.
  policy = { for f in fileset("${get_terragrunt_dir()}/policies", "*.json") :
    trimsuffix(f, ".json") => file("${get_terragrunt_dir()}/policies/${f}")
  }
}

inputs = {
  policies = {
    deny-leave-organization = {
      description = "No account can leave the organisation"
      content     = local.policy["deny-leave-organization"]
      target_ids  = [local.account.organization_root_id]
    }
    protect-security-baseline = {
      description = "CloudTrail, AWS Config, GuardDuty, Security Hub and Access Analyzer cannot be turned off"
      content     = local.policy["protect-security-baseline"]
      target_ids  = [local.account.organization_root_id]
    }
    protect-terraform-state = {
      description = "Only the apply role changes the Terraform state buckets; nobody but the organisation admin changes the pipeline roles"
      content     = local.policy["protect-terraform-state"]
      target_ids  = [local.account.organization_root_id]
    }
    deny-root-user = {
      description = "The root user of member accounts is not used"
      content     = local.policy["deny-root-user"]
      target_ids  = [local.ou.security, local.ou.infrastructure, local.ou.workloads, local.ou.sandbox]
    }
    region-allowlist = {
      description = "Workloads run in ap-southeast-1; us-east-1 only for global services"
      content     = local.policy["region-allowlist"]
      target_ids  = [local.ou.workloads, local.ou.sandbox]
    }
  }
}
