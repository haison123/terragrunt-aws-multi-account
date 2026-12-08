#!/usr/bin/env python3
"""After the apply job: post the result on the MR as its own note
(marker <!-- terragrunt:apply -->, updated in place on a re-run)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gitlab_api  # noqa: E402

MARKER = "<!-- terragrunt:apply -->"
out = os.environ.get("CI_OUT", "ci-out")
status = os.environ.get("CI_JOB_STATUS", "unknown")


def read_lines(name):
    try:
        return [l.strip() for l in open(os.path.join(out, name)) if l.strip()]
    except FileNotFoundError:
        return []


units = read_lines("apply_units.txt")
destroyed = read_lines("destroy_order.txt") or read_lines("destroy_units.txt")
tail = ""
for log in ("apply.log", "destroy.log"):
    try:
        tail += "".join(open(os.path.join(out, log)).readlines()[-40:])
    except FileNotFoundError:
        pass
if not tail:
    tail = "(no apply / destroy log: the apply gate refused, or there was nothing to do - see the job log)"

icon = ":white_check_mark:" if status == "success" else ":x:"
body = [MARKER, f"### Terragrunt apply - {icon} {status}", "",
        f"Commit `{os.environ.get('CI_COMMIT_SHORT_SHA', '')}` by {os.environ.get('GITLAB_USER_LOGIN', '?')}, "
        f"job {os.environ.get('CI_JOB_URL', '')}", ""]
if units:
    body += ["Units applied:", *[f"- `{u[len('aws/'):]}`" for u in units], ""]
if destroyed:
    body += [":boom: Deleted units destroyed (saved destroy plans, dependents first):",
             *[f"- `{u[len('aws/'):]}`" for u in destroyed], ""]
body += ["<details><summary>Log (last 40 lines)</summary>", "", "```", tail.rstrip(), "```", "", "</details>"]
text = "\n".join(body) + "\n"
mr = os.environ.get("CI_MERGE_REQUEST_IID")
print(f"[INFO] apply {status}: {len(units)} unit(s) applied, {len(destroyed)} deleted unit(s) destroyed; "
      f"report note <!-- terragrunt:apply --> on MR !{mr}", flush=True)
if not (mr and gitlab_api.upsert_mr_note(mr, MARKER, text)):
    print(text)
