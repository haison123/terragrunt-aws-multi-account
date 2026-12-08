#!/usr/bin/env python3
"""What a unit path says (README.md, docs/structure.md):

    aws/<account>/<region | _global>/<service>/<resource>
    aws/<account>/<region>/eks/<cluster>/<resource>

owner_dir(unit): aws/<account>, the folder holding account.hcl.

env_of(unit): `env` of that account.hcl - the value root.hcl uses. Without
the file (an account folder deleted with its units) the suffix of the folder
name: aws-<function>-(dev|stg|prd|nonprd|shared|sandbox)-NN. Neither -> prd,
fail safe: the unit stays in the prd drift schedule (UNIT_ENVS) and a destroy
counts as a prd destroy (DESTROY_ENVS).

    python3 ci/unit_path.py filter-envs "prd" < units.txt   # the units of these envs (stdin -> stdout)
    python3 ci/unit_path.py env aws/...                      # one unit's env
"""
import os
import re
import sys

ENVS = ("dev", "stg", "prd", "nonprd", "shared", "sandbox")
ENV_RE = re.compile(r"-(" + "|".join(ENVS) + r")(?:-\d+)?$")
FAIL_SAFE_ENV = "prd"
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ACCOUNT_ENV_RE = re.compile(r'^\s*env\s*=\s*"([a-z]+)"', re.M)


def owner_dir(unit):
    """aws/<account>/... -> aws/<account>."""
    parts = unit.strip("/").split("/")
    if len(parts) < 2 or parts[0] != "aws" or not parts[1]:
        raise ValueError(f"not a path below aws/<account>/: {unit}")
    return "/".join(parts[:2])


def env_of(unit, repo=REPO):
    d = owner_dir(unit)
    try:
        m = ACCOUNT_ENV_RE.search(open(os.path.join(repo, d, "account.hcl")).read())
        if m:
            return m.group(1)
    except FileNotFoundError:
        pass
    m = ENV_RE.search(os.path.basename(d))
    return m.group(1) if m else FAIL_SAFE_ENV


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "filter-envs":
        envs = set(sys.argv[2].split())
        for line in sys.stdin:
            u = line.strip()
            if u and env_of(u) in envs:
                print(u)
    elif len(sys.argv) == 3 and sys.argv[1] == "env":
        print(env_of(sys.argv[2]))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
