#!/usr/bin/env python3
"""Terragrunt auth provider of the CI (TG_AUTH_PROVIDER_CMD, set by ci/setup.sh):
which AWS role a unit runs as.

Terragrunt runs this in the directory of every unit it parses - the units of
the run and the dependencies whose outputs they read - and assumes the role it
prints with the job's GitLab ID token (AssumeRoleWithWebIdentity):

    {"awsRole": {"roleARN": "arn:aws:iam::<account_id>:role/<role>",
                 "roleSessionName": "gitlab-<job id>", "duration": 3600,
                 "webIdentityToken": "<GITLAB_OIDC_TOKEN_FILE>"}}

<account_id>: the account.hcl above the unit, so every unit gets credentials of
its own account and nothing else. <role>: common.hcl iac_roles[TG_IAC_ROLE],
"plan" unless the job sets TG_IAC_ROLE=apply. Whether the job may use that role
is decided by the role's trust policy in AWS (bootstrap/), not here.

The account folder is found by walking up from the working directory, so it
also works in the base worktree where deleted units are planned and destroyed.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from state_backend import hcl_map, hcl_string  # noqa: E402


def fail(msg):
    print(f"[ERROR] ci/aws_auth.py: {msg}", file=sys.stderr, flush=True)
    sys.exit(1)


def find_up(start, name, stop="root.hcl"):
    """Nearest `name` above `start` (inclusive), not above the folder holding `stop`."""
    d = os.path.abspath(start)
    while True:
        if os.path.isfile(os.path.join(d, name)):
            return os.path.join(d, name)
        if os.path.isfile(os.path.join(d, stop)) or os.path.dirname(d) == d:
            return None
        d = os.path.dirname(d)


def response(cwd, env):
    account_file = find_up(cwd, "account.hcl")
    if not account_file:
        fail(f"no account.hcl above {cwd}: not a unit of an account folder")
    common_file = find_up(cwd, "common.hcl")  # next to root.hcl
    if not common_file:
        fail(f"no common.hcl above {cwd}")
    account = open(account_file).read()
    name = hcl_string(account, "account_name") or os.path.basename(os.path.dirname(account_file))
    account_id = hcl_string(account, "account_id")
    if not account_id:
        fail(f"account {name} has no account_id yet ({account_file}): create the account first")
    roles = hcl_map(open(common_file).read(), "iac_roles")
    role = env.get("TG_IAC_ROLE", "plan")
    if role not in roles:
        fail(f"TG_IAC_ROLE={role}: must be one of {', '.join(roles) or '(no iac_roles in common.hcl)'}")
    token = env.get("GITLAB_OIDC_TOKEN_FILE", "")
    if not token or not os.path.isfile(token):
        fail("GITLAB_OIDC_TOKEN_FILE is not a file: the job needs id_tokens (.gitlab-ci.yml) and ci/setup.sh")
    session = f"gitlab-{env['CI_JOB_ID']}" if env.get("CI_JOB_ID") else "terragrunt-ci"
    return {"awsRole": {
        "roleARN": f"arn:aws:iam::{account_id}:role/{roles[role]}",
        "roleSessionName": session,
        "duration": int(env.get("TG_AUTH_SESSION_SECONDS", "3600")),
        "webIdentityToken": token,
    }}


if __name__ == "__main__":
    print(json.dumps(response(os.getcwd(), os.environ)))
