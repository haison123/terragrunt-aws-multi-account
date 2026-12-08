# TFLint, run by Terragrunt's built-in tflint hook (aws/root.hcl, TG_TFLINT=true)
# against each unit's module with the unit's inputs as variables: invalid
# values (instance types, engine versions, ...) reaching AWS resources through
# the wrapper modules. call_module_type = "all" follows the wrappers into the
# terraform-aws-modules they call. The terraform ruleset (style, naming) is off
# here: the wrappers are checked by `terraform fmt` and `terraform test`
# (static:modules).
config {
  call_module_type = "all"
}

plugin "terraform" {
  enabled = false
}

plugin "aws" {
  enabled = true
  version = "0.38.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}
