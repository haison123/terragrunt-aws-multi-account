# bootstrap

What an AWS account needs **before** the pipeline can manage it - the one
piece the pipeline cannot create for itself. A plain Terraform root module,
run once per account by an administrator:

| Resource | Why |
|---|---|
| S3 bucket `example-tfstate-<account_name>` | the account's state (`aws/root.hcl` derives the same name) and the CI's MR locks (`terragrunt-mr-locks/`); versioned, encrypted, public access blocked, TLS only, cannot be deleted |
| IAM OIDC provider for GitLab | CI jobs exchange their ID token for AWS credentials - no stored keys |
| Role `terragrunt-plan` | read-only (data reads denied), reads the state, writes MR locks; trusted by every branch pipeline of the project and by the people listed |
| Role `terragrunt-apply` | administrator; trusted only by jobs deploying to the **protected** environment of the apply tier, and by the people listed (break-glass) |

The trust conditions are explained in [docs/ci.md](../docs/ci.md#credentials).
The SCP `protect-terraform-state` keeps everyone but the organisation admin
role off the roles, and everyone but the apply role off the bucket.

## Run it in an account

Prerequisites: the account exists, its `aws/<account>/account.hcl` has the
`account_id`, and you hold administrator credentials **in that account** (for a
new member account: `OrganizationAccountAccessRole` from the management
account).

1. **GitLab project** (once for all accounts): ID token `sub` claim components
   and the protected environment - [docs/ci.md, One-time setup](../docs/ci.md#one-time-setup).
2. **Apply**, one workspace (= one local state) per account:

   ```sh
   cd bootstrap
   cp example.tfvars accounts/aws-app-dev-01.tfvars    # edit: id, project path, people
   terraform init
   terraform workspace select -or-create aws-app-dev-01
   terraform plan  -var-file=accounts/aws-app-dev-01.tfvars
   terraform apply -var-file=accounts/aws-app-dev-01.tfvars
   ```

3. **Keep the state** next to the account's others (it is not in git):

   ```sh
   aws s3 cp terraform.tfstate.d/aws-app-dev-01/terraform.tfstate \
     s3://example-tfstate-aws-app-dev-01/bootstrap/terraform.tfstate
   ```

   To change the account later, copy it back to the same path first.
4. **Check** what the apply role accepts against a real token: decode the
   `GITLAB_OIDC_TOKEN` of an apply job once and compare its `sub` with the
   `apply_role_sub` output.

The management account is bootstrapped the same way: its roles manage the
SCPs (`aws/aws-management-shared-01/`).

## Many accounts

For a handful of accounts the loop above is enough. For dozens, deploy the
same resources with a **CloudFormation StackSet** (service-managed, targeting
OUs): every new account in the OU gets its bucket and roles automatically,
before anyone adds a unit for it.

`terraform test` (`tests/`, mocked provider) checks the names and trust
conditions the rest of the repository relies on; CI runs it in
`static:modules`.
