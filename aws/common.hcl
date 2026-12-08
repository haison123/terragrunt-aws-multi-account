# Organisation-wide constants (layer 1), read by root.hcl, _envcommon files
# and the CI scripts (ci/state_backend.py). Replace the "example" values with
# your own before the first run.
locals {
  org_name = "example"

  # Home region of the organisation: state buckets live here unless an
  # account.hcl says otherwise (state_region).
  default_region = "ap-southeast-1"

  # The two roles bootstrap/ creates in every account (docs/ci.md):
  #   plan   read-only + read the state + write the MR locks: MR pipelines,
  #          drift schedules, and people by default
  #   apply  administrator: the manual apply job, and people on purpose
  #          (TG_IAC_ROLE=apply)
  iac_roles = {
    plan  = "terragrunt-plan"
    apply = "terragrunt-apply"
  }

  # State: one bucket per account, "<prefix>-<account_name>", in that account.
  # The CI's MR locks live in the same bucket, under terragrunt-mr-locks/.
  state_bucket_prefix = "example-tfstate"

  # Default tags of every resource (root.hcl adds Environment, Account and
  # TerragruntUnit; account.hcl may add more).
  tags = {
    Organization = "example"
    ManagedBy    = "terragrunt"
    Repository   = "terragrunt-aws-multi-account"
  }
}
