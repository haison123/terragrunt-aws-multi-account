#!/usr/bin/env python3
"""Self-test of ci/state_backend.py and ci/aws_auth.py (no AWS): which bucket,
key and role a unit uses - the rules of aws/root.hcl.

    python3 ci/selftest_state_backend.py
"""
import contextlib
import io
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import aws_auth  # noqa: E402
import state_backend as sb  # noqa: E402

failures = 0


def check(name, got, want):
    global failures
    if got != want:
        failures += 1
        print(f"FAIL {name}: got {got!r}, want {want!r}")
    else:
        print(f"ok   {name}")


def refused(name, fn):
    global failures
    try:
        with contextlib.redirect_stderr(io.StringIO()):
            fn()
        failures += 1
        print(f"FAIL {name}: not refused")
    except SystemExit:
        print(f"ok   {name}")


# 1. The real repo (aws/common.hcl, aws/*/account.hcl).
check("common.hcl roles", sb.ROLES, {"plan": "terragrunt-plan", "apply": "terragrunt-apply"})
b = sb.backend_of("aws/aws-app-dev-01/ap-southeast-1/vpc/vpc")
check("dev unit -> its account's bucket", (b["bucket"], b["region"], b["account_id"]),
      ("example-tfstate-aws-app-dev-01", "ap-southeast-1", "111111111111"))
check("state key = path below aws/", sb.state_key("aws/aws-app-dev-01/ap-southeast-1/vpc/vpc"),
      "aws-app-dev-01/ap-southeast-1/vpc/vpc/terraform.tfstate")
check("plan role by default", sb.role_arn(b, sb.mode({})), "arn:aws:iam::111111111111:role/terragrunt-plan")
check("apply role", sb.role_arn(b, sb.mode({"TG_IAC_ROLE": "apply"})), "arn:aws:iam::111111111111:role/terragrunt-apply")
refused("unknown TG_IAC_ROLE refused", lambda: sb.mode({"TG_IAC_ROLE": "admin"}))
b = sb.backend_of("aws/aws-management-shared-01/_global/organizations/scps")
check("management account bucket", b["bucket"], "example-tfstate-aws-management-shared-01")
created, skeleton = sb.accounts()
check("accounts with an account_id include app dev/prd and management",
      {"aws-app-dev-01", "aws-app-prd-01", "aws-management-shared-01"} <= {a["account_name"] for a in created}, True)
check("every account folder is either created or skeleton", len(created) + len(skeleton),
      len([d for d in os.listdir(os.path.join(sb.REPO, "aws")) if os.path.isfile(os.path.join(sb.REPO, "aws", d, "account.hcl"))]))

# 2. Synthetic trees: account.hcl overrides, aws_auth.py from a unit directory.
with tempfile.TemporaryDirectory() as tmp:
    aws = os.path.join(tmp, "aws")

    def write(rel, body):
        os.makedirs(os.path.dirname(os.path.join(aws, rel)), exist_ok=True)
        open(os.path.join(aws, rel), "w").write(body)

    write("root.hcl", "# root\n")
    write("common.hcl", 'locals {\n  iac_roles = {\n    plan  = "p-role"\n    apply = "a-role"\n  }\n}\n')
    write("aws-x-dev-01/account.hcl", 'locals {\n  account_name = "aws-x-dev-01"\n  account_id = "333333333333"\n'
                                      '  # state_region = "not-this-one"\n  state_region = "eu-west-1"\n}\n')
    write("aws-x-dev-01/eu-west-1/vpc/vpc/terragrunt.hcl", "")
    write("aws-y-prd-01/account.hcl", 'locals {\n  account_name = "aws-y-prd-01"\n  account_id = ""\n}\n')
    write("aws-y-prd-01/eu-west-1/vpc/vpc/terragrunt.hcl", "")
    token = os.path.join(tmp, "token")
    open(token, "w").write("jwt")

    b = sb.backend_of("aws/aws-x-dev-01/eu-west-1/vpc/vpc", repo=tmp)
    check("state_region override (comment ignored)", (b["bucket"], b["region"]), ("example-tfstate-aws-x-dev-01", "eu-west-1"))

    unit = os.path.join(aws, "aws-x-dev-01/eu-west-1/vpc/vpc")
    env = {"GITLAB_OIDC_TOKEN_FILE": token, "CI_JOB_ID": "42"}
    r = aws_auth.response(unit, env)["awsRole"]
    check("auth: plan role of the unit's account", (r["roleARN"], r["roleSessionName"], r["webIdentityToken"]),
          ("arn:aws:iam::333333333333:role/p-role", "gitlab-42", token))
    r = aws_auth.response(unit, {**env, "TG_IAC_ROLE": "apply"})["awsRole"]
    check("auth: apply role with TG_IAC_ROLE=apply", r["roleARN"], "arn:aws:iam::333333333333:role/a-role")
    refused("role of a skeleton account refused",
            lambda: sb.role_arn(sb.backend_of("aws/aws-y-prd-01/eu-west-1/vpc/vpc", repo=tmp), "plan"))
    refused("auth: skeleton account refused",
            lambda: aws_auth.response(os.path.join(aws, "aws-y-prd-01/eu-west-1/vpc/vpc"), env))
    refused("auth: no token file refused", lambda: aws_auth.response(unit, {"CI_JOB_ID": "42"}))
    refused("auth: unknown role refused", lambda: aws_auth.response(unit, {**env, "TG_IAC_ROLE": "root"}))
    refused("auth: outside an account folder refused", lambda: aws_auth.response(aws, env))

print(f"\n{'FAILED' if failures else 'all passed'} ({failures} failure(s))")
sys.exit(1 if failures else 0)
