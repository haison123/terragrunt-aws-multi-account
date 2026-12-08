# What one AWS account needs before the pipeline can manage it (README.md):
#
#   - the state bucket <state_bucket_prefix>-<account_name> (also holds the
#     CI's MR locks under <mr_lock_prefix>/)
#   - the GitLab OIDC provider: CI jobs get AWS credentials from their ID token
#   - terragrunt-plan: read-only, trusted by every branch pipeline of this
#     project (MR plans) and by people
#   - terragrunt-apply: administrator, trusted only by jobs that deploy to a
#     PROTECTED environment of the apply tier - the manual apply job - and by
#     the people listed for it
#
# The pipeline never changes these: they are what lets it run (chicken and
# egg), and the SCP protect-terraform-state keeps everyone else off them.

locals {
  bucket      = "${var.state_bucket_prefix}-${var.account_name}"
  bucket_arn  = "arn:aws:s3:::${local.bucket}"
  oidc_host   = trimprefix(trimprefix(var.gitlab_url, "https://"), "http://")
  sub_any_ref = "project_path:${var.gitlab_project_path}:ref_type:branch:ref:*"

  # Sub claim of a job that deploys to a protected environment, with the
  # project setting ci_id_token_sub_claim_components = [project_path,
  # ref_type, ref, environment_protected, deployment_tier] (README.md step 1).
  # A branch name cannot contain ":", so no branch can forge the suffix.
  sub_protected_env = "${local.sub_any_ref}:environment_protected:true:deployment_tier:${var.apply_environment_tier}"
}

# --------------------------------------------------------------- state bucket
resource "aws_s3_bucket" "state" {
  bucket = local.bucket

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

data "aws_iam_policy_document" "bucket" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.bucket_arn, "${local.bucket_arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid       = "DenyBucketDeletion"
    effect    = "Deny"
    actions   = ["s3:DeleteBucket"]
    resources = [local.bucket_arn]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.bucket.json

  depends_on = [aws_s3_bucket_public_access_block.state]
}

resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "state-noncurrent-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days           = var.noncurrent_state_days
      newer_noncurrent_versions = 20
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  rule {
    id     = "mr-locks"
    status = "Enabled"
    filter {
      prefix = "${var.mr_lock_prefix}/"
    }
    noncurrent_version_expiration {
      noncurrent_days = 7
    }
    expiration {
      expired_object_delete_marker = true
    }
  }

  depends_on = [aws_s3_bucket_versioning.state]
}

# ----------------------------------------------------------------- GitLab OIDC
resource "aws_iam_openid_connect_provider" "gitlab" {
  url            = var.gitlab_url
  client_id_list = [var.gitlab_url]
}

# A trust statement for people: their roles (SSO permission sets, ...) may be
# in other accounts, so the principal is each of those accounts and the
# condition names the roles.
locals {
  human_accounts = {
    plan  = distinct([for a in var.human_plan_principal_arns : "arn:aws:iam::${split(":", a)[4]}:root"])
    apply = distinct([for a in var.human_apply_principal_arns : "arn:aws:iam::${split(":", a)[4]}:root"])
  }
}

data "aws_iam_policy_document" "trust" {
  for_each = {
    plan  = { sub = local.sub_any_ref, humans = var.human_plan_principal_arns }
    apply = { sub = local.sub_protected_env, humans = var.human_apply_principal_arns }
  }

  statement {
    sid     = "GitLabJobsOfThisProject"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.gitlab.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = [var.gitlab_url]
    }
    condition {
      test     = "StringLike"
      variable = "${local.oidc_host}:sub"
      values   = [each.value.sub]
    }
  }

  dynamic "statement" {
    for_each = length(each.value.humans) > 0 ? [1] : []
    content {
      sid     = "People"
      actions = ["sts:AssumeRole", "sts:SetSourceIdentity"]
      principals {
        type        = "AWS"
        identifiers = local.human_accounts[each.key]
      }
      condition {
        test     = "ArnLike"
        variable = "aws:PrincipalArn"
        values   = each.value.humans
      }
    }
  }
}

# ------------------------------------------------------------------ plan role
resource "aws_iam_role" "plan" {
  name                 = var.plan_role_name
  description          = "Terragrunt plan (CI merge request pipelines, drift checks, people): read-only"
  assume_role_policy   = data.aws_iam_policy_document.trust["plan"].json
  max_session_duration = var.max_session_duration
}

resource "aws_iam_role_policy_attachment" "plan_read_only" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

data "aws_iam_policy_document" "plan" {
  statement {
    sid       = "ReadState"
    actions   = ["s3:ListBucket", "s3:GetObject", "s3:GetObjectVersion"]
    resources = [local.bucket_arn, "${local.bucket_arn}/*"]
  }

  statement {
    sid       = "WriteMergeRequestLocks"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.bucket_arn}/${var.mr_lock_prefix}/*"]
  }

  # ReadOnlyAccess also reads DATA - every object, secret and parameter. A
  # plan only needs the configuration of resources, and the plan role is
  # reachable from any branch, so data reads are denied (a starting point:
  # add what your workloads store).
  statement {
    sid           = "DenyObjectDataOutsideState"
    effect        = "Deny"
    actions       = ["s3:GetObject", "s3:GetObjectVersion"]
    not_resources = ["${local.bucket_arn}/*"]
  }

  statement {
    sid    = "DenySecretAndDataReads"
    effect = "Deny"
    actions = [
      "secretsmanager:GetSecretValue",
      "dynamodb:GetItem",
      "dynamodb:BatchGetItem",
      "dynamodb:Query",
      "dynamodb:Scan",
      "sqs:ReceiveMessage",
      "kinesis:GetRecords",
    ]
    resources = ["*"]
  }

  # Except AWS's public parameters (AMI ids: modules/ec2-instances).
  statement {
    sid           = "DenyParameterValues"
    effect        = "Deny"
    actions       = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    not_resources = ["arn:aws:ssm:*::parameter/aws/service/*"]
  }
}

resource "aws_iam_role_policy" "plan" {
  name   = "terragrunt-plan"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan.json
}

# ----------------------------------------------------------------- apply role
resource "aws_iam_role" "apply" {
  name                 = var.apply_role_name
  description          = "Terragrunt apply (the protected CI apply job, break-glass people): administrator"
  assume_role_policy   = data.aws_iam_policy_document.trust["apply"].json
  max_session_duration = var.max_session_duration
}

resource "aws_iam_role_policy_attachment" "apply_admin" {
  role       = aws_iam_role.apply.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}
