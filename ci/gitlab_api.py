"""Minimal GitLab REST client for the CI scripts (stdlib only).

Token: GITLAB_BOT_TOKEN - a project access token, role Reporter, scope `api`
(MR notes, MR lookups). CI_JOB_TOKEN cannot write notes. Without the token the
helpers return None and the caller degrades (prints instead of commenting).
"""
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

API = os.environ.get("CI_API_V4_URL", "https://gitlab.com/api/v4")
PROJECT = os.environ.get("CI_PROJECT_ID", "")
TOKEN = os.environ.get("GITLAB_BOT_TOKEN", "")


def enabled():
    return bool(TOKEN and PROJECT)


def call(method, path, data=None):
    if not enabled():
        return None
    url = f"{API}/projects/{urllib.parse.quote(str(PROJECT), safe='')}{path}"
    body = None
    headers = {"PRIVATE-TOKEN": TOKEN}
    if data is not None:
        body = json.dumps(data).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        print(f"[WARN] GitLab API {method} {path}: HTTP {e.code} {e.read()[:300]!r}", file=sys.stderr, flush=True)
        raise


def upsert_mr_note(mr_iid, marker, body):
    """Create the MR note that starts with `marker`, or update it in place."""
    if not enabled():
        print("[WARN] GITLAB_BOT_TOKEN not set: MR note not written, printed in the log instead", file=sys.stderr, flush=True)
        return False
    for page in range(1, 6):
        notes = call("GET", f"/merge_requests/{mr_iid}/notes?per_page=100&page={page}&sort=desc&order_by=updated_at") or []
        for n in notes:
            if (n.get("body") or "").startswith(marker):
                call("PUT", f"/merge_requests/{mr_iid}/notes/{n['id']}", {"body": body})
                return True
        if len(notes) < 100:
            break
    call("POST", f"/merge_requests/{mr_iid}/notes", {"body": body})
    return True


def mr_state(mr_iid):
    mr = call("GET", f"/merge_requests/{mr_iid}")
    return (mr or {}).get("state")


def mrs_for_commit(sha, message=""):
    """MR iids that brought `sha` into the target branch.

    The default merge commit message ends with "See merge request <path>!<iid>";
    squash / fast-forward merges need the API."""
    found = {int(m) for m in re.findall(r"See merge request \S+!(\d+)", message or "")}
    if found:
        return sorted(found)
    res = call("GET", f"/repository/commits/{sha}/merge_requests") or []
    return sorted({m["iid"] for m in res if m.get("state") == "merged"})
