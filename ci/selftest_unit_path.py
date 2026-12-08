#!/usr/bin/env python3
"""Self-test of ci/unit_path.py (no AWS): python3 ci/selftest_unit_path.py"""
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import unit_path  # noqa: E402

CASES = [
    ("aws/aws-app-dev-01/ap-southeast-1/rds/instances", "dev"),                    # account.hcl env
    ("aws/aws-app-prd-01/ap-southeast-1/eks/app-prd/cluster", "prd"),
    ("aws/aws-app-prd-01/_global/iam/roles", "prd"),
    ("aws/aws-management-shared-01/_global/organizations/scps", "shared"),
    ("aws/aws-network-nonprd-01/ap-southeast-1/vpc/vpc", "nonprd"),                # skeleton account.hcl
    ("aws/aws-gone-stg-01/ap-southeast-1/s3/buckets", "stg"),                      # no account.hcl: folder suffix
    ("aws/aws-sandbox-01/ap-southeast-1/s3/x", "sandbox"),
    ("aws/some-account/ap-southeast-1/s3/x", "prd"),                               # neither: fail safe
]
failed = 0
for unit, want in CASES:
    got = unit_path.env_of(unit)
    ok = got == want
    failed += not ok
    print(f"{'PASS' if ok else 'FAIL'}  {unit} -> {got}" + ("" if ok else f" (want {want})"))

units = "\n".join(u for u, _ in CASES) + "\n"
here = os.path.dirname(os.path.abspath(__file__))
out = subprocess.run([sys.executable, os.path.join(here, "unit_path.py"), "filter-envs", "dev stg"],
                     input=units, capture_output=True, text=True, check=True).stdout.split()
want = [u for u, e in CASES if e in ("dev", "stg")]
ok = out == want
failed += not ok
print(f"{'PASS' if ok else 'FAIL'}  filter-envs 'dev stg' -> {len(out)} unit(s)" + ("" if ok else f" (want {want})"))
try:
    unit_path.env_of("aws")
    failed += 1
    print("FAIL  aws (no account folder) should be refused")
except ValueError:
    print("PASS  aws (no account folder) refused")
print(f"\n{'passed' if not failed else 'FAILED'}: {len(CASES) + 2 - failed}/{len(CASES) + 2}")
sys.exit(1 if failed else 0)
