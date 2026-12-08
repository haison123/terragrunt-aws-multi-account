#!/usr/bin/env python3
"""Self-test of ci/apply_gate.py with fakes (no GitLab, no AWS, no git).

    python3 ci/selftest_apply_gate.py
"""
import json
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import apply_gate  # noqa: E402

tmp = tempfile.mkdtemp()
apply_gate.OUT = tmp
U1 = "aws/aws-app-dev-01/ap-southeast-1/vpc/vpc"
U2 = "aws/aws-app-dev-01/_global/iam/roles"

D1 = "aws/aws-app-dev-01/ap-southeast-1/sqs/old-queue"   # env dev (account.hcl)
D2 = "aws/aws-app-prd-01/ap-southeast-1/sqs/old-queue"   # env prd


def setup(failed=0, deleted=(), plan_files=True, moved_creates=None, affected=(U1, U2), destroy_left=1,
          destroy_files=True, destroy_failed=False):
    open(os.path.join(tmp, "affected.txt"), "w").write("".join(u + "\n" for u in affected))
    open(os.path.join(tmp, "deleted.txt"), "w").write("".join(u + "\n" for u in deleted))
    open(os.path.join(tmp, "moved.txt"), "w").write("" if moved_creates is None else f"aws/old/u2 -> {U2}\n")
    u2 = {"status": "changes", "create": 3} if moved_creates else {"status": "no changes"}
    per = {U1: {"status": "changes"}, U2: u2}
    for d in deleted:
        per[d] = ({"status": "failed"} if destroy_failed else
                  {"status": "changes" if destroy_left else "no changes", "delete": destroy_left, "deleted": True})
    json.dump({"failed": failed + (len(deleted) if destroy_failed else 0), "per_unit": per},
              open(os.path.join(tmp, "summary.json"), "w"))
    for d in (U1, *deleted):
        sub = "plans" if d == U1 else "destroy-plans"
        p = os.path.join(tmp, sub, d[len("aws/"):])
        os.makedirs(p, exist_ok=True)
        f = os.path.join(p, "tfplan.tfplan")
        if (plan_files if d == U1 else destroy_files):
            open(f, "w").write("x")
        elif os.path.exists(f):
            os.remove(f)


class Api:
    def __init__(self, token=True, state="opened", sha="abc", approvers=("reviewer",), author="dev",
                 labels=("unit-delete-approved",)):
        self.token, self.state, self.sha, self.approvers, self.author = token, state, sha, approvers, author
        self.labels = list(labels)

    def enabled(self):
        return self.token

    def call(self, method, path):
        if path.endswith("/approvals"):
            return {"approved_by": [{"user": {"username": a}} for a in self.approvers]}
        return {"state": self.state, "sha": self.sha, "author": {"username": self.author}, "labels": self.labels}


ENV = {"CI_MERGE_REQUEST_IID": "7", "CI_MERGE_REQUEST_TARGET_BRANCH_NAME": "main",
       "CI_DEFAULT_BRANCH": "main", "CI_COMMIT_SHA": "abc"}
P = F = 0


def case(name, expect_ok, needle="", env=None, api=None, drift=None, missing=(), destroy=None, seen=None):
    global P, F
    locked = []
    reasons, units, to_destroy = apply_gate.check(env=env or ENV, api=api or Api(), drift=lambda _d, _u: drift,
                                                  locks=lambda u, _m: locked.extend(u) or list(missing))
    ok = (not reasons) == expect_ok and (not needle or any(needle in r for r in reasons))
    if destroy is not None:
        ok = ok and to_destroy == list(destroy)
    if seen is not None:
        ok = ok and all(u in locked for u in seen)
    print(("PASS " if ok else "FAIL ") + f" {name}: {reasons or (units, to_destroy)}")
    P, F = P + ok, F + (not ok)


setup()
case("all good -> only the unit with changes", True)
case("MR into another branch", False, "only in merge request pipelines", env={**ENV, "CI_MERGE_REQUEST_TARGET_BRANCH_NAME": "dev"})
case("no bot token: fail closed", False, "GITLAB_BOT_TOKEN", api=Api(token=False))
case("no approval needed", True, api=Api(approvers=()))
case("head moved", False, "head moved", api=Api(sha="def"))
case("MR closed", False, "not opened", api=Api(state="closed"))
# behind main: refused only when main's changes since the branch reach one of the MR's units
case("behind main, its changes reach none of the units: apply", True,
     drift={"hits": [], "unplanned": [], "reached": 1})
case("behind main, its changes reach a unit of the MR", False, "its changes since the branch reach",
     drift={"hits": [U1], "unplanned": [], "reached": 12})
case("behind main, the merge changes a unit added on main that reads a file of the MR", False,
     "not planned by this pipeline", drift={"hits": [], "unplanned": ["aws/aws-app-dev-01/ap-southeast-1/sqs/new"],
                                            "reached": 1})
case("behind main, conflict with main", False, "conflicts with main",
     drift={"error": "it conflicts with main"})
case("behind main, the check failed: refuse", False, "terragrunt find",
     drift={"error": "terragrunt find --filter '...[HEAD...x]' failed: boom"})
case("unit not locked", False, "not locked", missing=[U2])
setup(failed=1)
case("a plan failed", False, "plan(s) failed")
# deleted units: destroyed by the apply job with their saved destroy plan
setup(deleted=(D1,), affected=())
case("delete-only MR (dev): destroy with the label", True, destroy=[D1], seen=[D1])
setup(deleted=(D2,), affected=())
case("delete-only MR (prd): allowed by the default DESTROY_ENVS=*", True, destroy=[D2])
case("prd left out of DESTROY_ENVS: destroy locally", False, "Destroy it locally",
     env={**ENV, "DESTROY_ENVS": "dev stg"})
setup(deleted=(D1,), affected=())
case("delete-only MR behind main: always rebase", False, "deletes units",
     drift={"hits": [], "unplanned": [], "reached": 0})
case("destroy without the label", False, "add the label unit-delete-approved", api=Api(labels=()))
case("destroy without approval: allowed by default", True, api=Api(approvers=()), destroy=[D1])
APPROVAL = {**ENV, "DESTROY_REQUIRE_APPROVAL": "true"}
case("DESTROY_REQUIRE_APPROVAL=true, no approval", False, "approval by someone other than the author",
     env=APPROVAL, api=Api(approvers=()))
case("DESTROY_REQUIRE_APPROVAL=true, approved only by its author", False,
     "approval by someone other than the author", env=APPROVAL, api=Api(approvers=("dev",)))
case("DESTROY_REQUIRE_APPROVAL=true, approved by someone else", True, env=APPROVAL, destroy=[D1])
case("deleted unit not locked", False, "not locked", missing=[D1])
setup(deleted=(D1,), affected=(), destroy_files=False)
case("destroy plan file missing", False, "no saved destroy plan")
setup(deleted=(D1,), affected=(), destroy_failed=True)
case("destroy plan failed", False, "destroy plan of deleted unit")
setup(deleted=(D1,), affected=(), destroy_left=0)
case("deleted unit already destroyed: nothing to do, no label/approval needed", True,
     api=Api(approvers=(), labels=()), destroy=[])
setup(deleted=(D1,))
case("destroy mixed with other changes: split", False, "never mixed")
setup(plan_files=False)
case("plan file missing", False, "no saved plan")
setup(moved_creates=False)
case("moved unit whose state moved (no changes)", True)
setup(moved_creates=True)
case("moved unit planning creates (state not moved)", False, "move its state first")
print(f"\npassed {P}, failed {F}")
sys.exit(1 if F else 0)
