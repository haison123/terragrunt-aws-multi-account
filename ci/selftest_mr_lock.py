#!/usr/bin/env python3
"""Self-test of ci/mr_lock.py with an in-memory S3 and a fake GitLab - no AWS,
no network. Run from the repository root:

    python3 ci/selftest_mr_lock.py
"""
import contextlib
import hashlib
import io
import json
import os
import sys
import tempfile
import types

HERE = os.path.dirname(os.path.abspath(__file__))


# ----------------------------------------------------------------- fake boto3
class ClientError(Exception):
    def __init__(self, code_):
        super().__init__(code_)
        self.response = {"Error": {"Code": code_}}


class ParamValidationError(Exception):
    pass


STORE = {}  # (bucket, key) -> bytes


def etag(body):
    return '"' + hashlib.md5(body).hexdigest() + '"'


class FakeS3:
    def put_object(self, Bucket, Key, Body, ContentType=None, IfNoneMatch=None, IfMatch=None):
        if IfNoneMatch == "*" and (Bucket, Key) in STORE:
            raise ClientError("PreconditionFailed")
        if IfMatch is not None and ((Bucket, Key) not in STORE or etag(STORE[(Bucket, Key)]) != IfMatch):
            raise ClientError("PreconditionFailed")
        STORE[(Bucket, Key)] = Body

    def get_object(self, Bucket, Key):
        if (Bucket, Key) not in STORE:
            raise ClientError("NoSuchKey")
        return {"Body": io.BytesIO(STORE[(Bucket, Key)]), "ETag": etag(STORE[(Bucket, Key)])}

    def delete_object(self, Bucket, Key):
        STORE.pop((Bucket, Key), None)

    def get_paginator(self, _name):
        class P:
            def paginate(self, Bucket, Prefix):
                keys = [k for (b, k) in STORE if b == Bucket and k.startswith(Prefix)]
                return [{"Contents": [{"Key": k} for k in sorted(keys)]}]
        return P()


boto3 = types.ModuleType("boto3")
boto3.client = lambda *_a, **_k: FakeS3()
botocore = types.ModuleType("botocore")
exc = types.ModuleType("botocore.exceptions")
exc.ClientError, exc.ParamValidationError = ClientError, ParamValidationError
sys.modules.update({"boto3": boto3, "botocore": botocore, "botocore.exceptions": exc})
sys.path.insert(0, HERE)

import gitlab_api  # noqa: E402

MR_STATE = {}
NOTES = []
gitlab_api.enabled = lambda: True
gitlab_api.mr_state = lambda mr: MR_STATE.get(int(mr), "opened")
gitlab_api.upsert_mr_note = lambda mr, marker, body: NOTES.append((mr, body)) or True
gitlab_api.mrs_for_commit = lambda sha, message="": [int(x) for x in os.environ.get("TEST_MERGED_MR", "").split() if x]

import state_backend  # noqa: E402

state_backend.s3_client = lambda backend, role=None: FakeS3()   # no STS, no AWS

import mr_lock  # noqa: E402

PASS = FAIL = 0


def check(name, cond):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"PASS  {name}")
    else:
        FAIL += 1
        print(f"FAIL  {name}")


def run(*args, env=None):
    os.environ.update(env or {})
    sys.argv = ["mr_lock.py", *args]
    buf = io.StringIO()
    rc = 0
    with contextlib.redirect_stdout(buf):
        try:
            mr_lock.main()
        except SystemExit as e:
            rc = e.code if isinstance(e.code, int) else 1
    return rc, buf.getvalue()


def locks_of(mr):
    return sorted(k for (b, k), v in STORE.items() if json.loads(v)["mr"] == mr)


tmp = tempfile.mkdtemp()
os.environ["CI_OUT"] = mr_lock.OUT = tmp
A = "aws/aws-app-dev-01/ap-southeast-1/vpc/vpc"
B = "aws/aws-app-dev-01/_global/iam/roles"
C = "aws/aws-app-prd-01/ap-southeast-1/eks/app-prd/cluster"
A_LOCK = ("example-tfstate-aws-app-dev-01", "terragrunt-mr-locks/aws-app-dev-01/ap-southeast-1/vpc/vpc.json")


def affected(*units):
    open(os.path.join(tmp, "affected.txt"), "w").write("\n".join(units) + "\n")


affected(A, B)
rc, _ = run("acquire", env={"CI_MERGE_REQUEST_IID": "1"})
check("MR 1 locks A and B", rc == 0 and len(locks_of(1)) == 2)
check("lock lives in the unit's own state bucket", A_LOCK in STORE)

affected(B, C)
rc, out = run("acquire", env={"CI_MERGE_REQUEST_IID": "2"})
check("MR 2 blocked on B (held by MR 1)", rc == 1 and "held by !1" in out)
check("MR 2 took nothing (C rolled back)", locks_of(2) == [])

affected(A, B)
rc, _ = run("acquire", env={"CI_MERGE_REQUEST_IID": "1"})
check("MR 1 re-acquires its own locks", rc == 0 and len(locks_of(1)) == 2)

affected(C)
rc, _ = run("acquire", env={"CI_MERGE_REQUEST_IID": "2"})
check("MR 2 locks C (other account's bucket)", rc == 0 and len(locks_of(2)) == 1
      and ("example-tfstate-aws-app-prd-01", "terragrunt-mr-locks/aws-app-prd-01/ap-southeast-1/eks/app-prd/cluster.json") in STORE)

json.dump({"changed": 1, "failed": 0}, open(os.path.join(tmp, "summary.json"), "w"))
open(os.path.join(tmp, "summary.md"), "w").write("<!-- terragrunt:plan -->\n### Terragrunt plan\n")
rc, _ = run("post-merge", env={"TEST_MERGED_MR": "1"})
check("post-merge with changes keeps MR 1 locks and fails", rc == 1 and len(locks_of(1)) == 2 and NOTES
      and NOTES[-1][1].startswith("<!-- terragrunt:post-merge -->"))

json.dump({"changed": 0, "failed": 0}, open(os.path.join(tmp, "summary.json"), "w"))
rc, _ = run("post-merge", env={"TEST_MERGED_MR": "1"})
check("clean post-merge releases MR 1", rc == 0 and locks_of(1) == [] and len(locks_of(2)) == 1)

MR_STATE[2] = "closed"
rc, _ = run("clean")
check("clean releases the closed MR 2", rc == 0 and locks_of(2) == [])

try:
    mr_lock.where("aws/aws-app-dev-01/vpc")
    check("a path that is not a unit is refused", False)
except SystemExit:
    check("a path that is not a unit is refused", True)

affected(A)
run("acquire", env={"CI_MERGE_REQUEST_IID": "3"})
MR_STATE[3] = "merged"
rc, out = run("clean")
check("clean reports a merged MR still holding locks", rc == 1 and "still holds" in out)

# A merged MR whose post-merge was not clean still holds A: a new MR takes it over.
affected(A, C)
rc, out = run("acquire", env={"CI_MERGE_REQUEST_IID": "4"})
doc_a = json.loads(STORE[A_LOCK])
check("MR 4 takes over A from merged MR 3", rc == 0 and doc_a["mr"] == 4 and doc_a.get("took_over_from") == 3
      and "TAKEN OVER from merged !3" in out and locks_of(3) == [])
check("takeover listed in locks.md", "taken over" in open(os.path.join(tmp, "locks.md")).read())

# All or nothing: a takeover is handed back when another unit is held by an OPEN MR.
affected(B)
run("acquire", env={"CI_MERGE_REQUEST_IID": "5"})            # open MR 5 holds B
MR_STATE[4] = "merged"                                       # MR 4 merged, not clean: still holds A and C
affected(A, B)
rc, out = run("acquire", env={"CI_MERGE_REQUEST_IID": "6"})
doc_a = json.loads(STORE[A_LOCK])
check("MR 6 blocked by open MR 5 hands A back to merged MR 4", rc == 1 and "held by !5" in out
      and doc_a["mr"] == 4 and locks_of(6) == [])

# Unknown holder state (no token): never taken over.
gitlab_api.enabled = lambda: False
affected(C)
rc, out = run("acquire", env={"CI_MERGE_REQUEST_IID": "7"})
check("no token: a merged holder is not taken over", rc == 1 and "held by !4" in out)
gitlab_api.enabled = lambda: True

print(f"\npassed {PASS}, failed {FAIL}")
sys.exit(1 if FAIL else 0)
