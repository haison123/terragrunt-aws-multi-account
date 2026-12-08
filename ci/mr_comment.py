#!/usr/bin/env python3
"""Post (or update in place) the plan summary note on the merge request.

    python3 ci/mr_comment.py

Body: $CI_OUT/summary.md, then $CI_OUT/locks.md, $CI_OUT/tflint.md and
$CI_OUT/checkov.md when those exist. One note per MR, found again by its
marker, so each pipeline replaces the previous summary.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gitlab_api  # noqa: E402

MARKER = "<!-- terragrunt:plan -->"
out = os.environ.get("CI_OUT", "ci-out")


def part(name):
    p = os.path.join(out, name)
    return open(p).read().strip() if os.path.exists(p) else ""


def main():
    mr = os.environ.get("CI_MERGE_REQUEST_IID")
    body = part("summary.md") or f"{MARKER}\n### Terragrunt plan\n\nNo summary: the plan stage did not run, see the pipeline."
    if not body.startswith(MARKER):
        body = MARKER + "\n" + body
    for extra in ("locks.md", "tflint.md", "checkov.md"):
        text = part(extra)
        if text:
            body += "\n\n" + text
    if len(body) > 900_000:
        body = body[:900_000] + "\n\n... truncated, see the pipeline artifacts"
    parts = [n for n in ("summary.md", "locks.md", "tflint.md", "checkov.md") if part(n)]
    print(f"[INFO] MR note from {', '.join(parts) or 'no job output (earlier jobs did not run)'}", flush=True)
    if not mr:
        print(body)
        return
    if gitlab_api.upsert_mr_note(mr, MARKER, body):
        print(f"[INFO] note <!-- terragrunt:plan --> written on MR !{mr} (updated in place on every pipeline)", flush=True)
    else:
        print(body)


if __name__ == "__main__":
    main()
