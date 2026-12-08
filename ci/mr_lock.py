#!/usr/bin/env python3
"""Merge-request locks on units (Atlantis-style), stored in S3.

A unit touched by an open MR is locked for that MR until the MR is merged and
its post-merge plan is clean, or the MR is closed. Another MR touching the same
unit fails its lock job and is told which MR holds it - unless the holder is
already MERGED (its post-merge plan was not clean): that MR can no longer
apply, so the new MR takes the lock over (conditional write on the ETag) and
reconciles the unit; its own post-merge decides again. These locks sit beside
Terraform's own state lock (<key>.tflock), which only covers one command.

Lock object: s3://<the unit's state bucket>/<MR_LOCK_PREFIX>/<unit path below
aws/>.json - in the unit's own account, next to its state (ci/state_backend.py),
written with `If-None-Match: *`, so two pipelines cannot both take it. The plan
role of every account may write that prefix and nothing else (bootstrap/).

    mr_lock.py acquire      lock $CI_OUT/affected.txt + deleted.txt for $CI_MERGE_REQUEST_IID
    mr_lock.py release N    drop every lock held by MR N
    mr_lock.py post-merge   default-branch pipeline: release the merged MR's locks
                            when $CI_OUT/summary.json is clean, else comment + fail
    mr_lock.py clean        schedule: release locks of closed MRs, report stale ones
    mr_lock.py list         print every lock
"""
import datetime as dt
import json
import os
import sys

from botocore.exceptions import ClientError, ParamValidationError

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gitlab_api  # noqa: E402
import state_backend  # noqa: E402
from cilog import info, warn  # noqa: E402

PREFIX = os.environ.get("MR_LOCK_PREFIX", "terragrunt-mr-locks")
TTL_DAYS = int(os.environ.get("MR_LOCK_TTL_DAYS", "7"))
OUT = os.environ.get("CI_OUT", "ci-out")
MARKER = "<!-- terragrunt:post-merge -->"
PLAN_MARKER = "<!-- terragrunt:plan -->"
CONFLICT = ("PreconditionFailed", "412", "ConditionalRequestConflict", "409")


def s3(backend):
    return state_backend.s3_client(backend)


def where(unit):
    """(backend, bucket, key) of a unit's lock. A unit is at least
    aws/<account>/<region>/<service>/<resource> (docs/structure.md)."""
    parts = unit.strip("/").split("/")
    if parts[0] != "aws" or len(parts) < 5:
        raise SystemExit(f"not a unit path (aws/<account>/<region>/<service>/<resource>): {unit}")
    backend = state_backend.backend_of(unit)
    return backend, backend["bucket"], f"{PREFIX}/{'/'.join(parts[1:])}.json"


def code(e):
    return e.response.get("Error", {}).get("Code", "")


def read(backend, bucket, key):
    o = s3(backend).get_object(Bucket=bucket, Key=key)
    return json.loads(o["Body"].read()), o["ETag"]


def all_locks():
    """Every lock object of every account that has an account_id."""
    created, _ = state_backend.accounts()
    for backend in created:
        bucket = backend["bucket"]
        try:
            pages = list(s3(backend).get_paginator("list_objects_v2").paginate(Bucket=bucket, Prefix=PREFIX + "/"))
        except ClientError as e:
            warn(f"cannot list s3://{bucket}/{PREFIX}/ ({code(e)}): locks of {backend['account_name']} skipped")
            continue
        for page in pages:
            for obj in page.get("Contents") or []:
                try:
                    data, _ = read(backend, bucket, obj["Key"])
                except ClientError as e:
                    if code(e) in ("NoSuchKey", "404"):
                        continue
                    raise
                yield backend, bucket, obj["Key"], data


def lock_doc(mr):
    return {
        "mr": int(mr),
        "mr_url": os.environ.get("CI_MERGE_REQUEST_PROJECT_URL", "") + f"/-/merge_requests/{mr}",
        "source_branch": os.environ.get("CI_MERGE_REQUEST_SOURCE_BRANCH_NAME", ""),
        "sha": os.environ.get("CI_COMMIT_SHA", ""),
        "pipeline": os.environ.get("CI_PIPELINE_URL", ""),
        "user": os.environ.get("GITLAB_USER_LOGIN", os.environ.get("USER", "")),
        "since": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
    }


def put(backend, bucket, key, doc, **cond):
    s3(backend).put_object(Bucket=bucket, Key=key, Body=json.dumps(doc).encode(),
                           ContentType="application/json", **cond)


def acquire():
    mr = os.environ.get("CI_MERGE_REQUEST_IID")
    if not mr:
        raise SystemExit("acquire runs in merge request pipelines only (CI_MERGE_REQUEST_IID)")
    units = []
    for name in ("affected.txt", "deleted.txt"):  # a deleted unit is destroyed from this MR: lock it too
        try:
            units += [l.strip() for l in open(os.path.join(OUT, name)) if l.strip() and l.strip() not in units]
        except FileNotFoundError:
            pass
    info(f"MR !{mr}: locking {len(units)} unit(s) (affected + deleted) under {PREFIX}/ of each account's "
         "state bucket (If-None-Match: *)")
    new, kept, conflicts, taken = [], [], {}, []  # taken: (unit, previous holder doc)
    states = {}

    def merged(holder_mr):
        if holder_mr not in states:
            try:
                states[holder_mr] = gitlab_api.mr_state(holder_mr) if gitlab_api.enabled() else None
            except Exception:  # noqa: BLE001 - unknown state: never take over
                states[holder_mr] = None
        return states[holder_mr] == "merged"

    for unit in units:
        backend, bucket, key = where(unit)
        doc = lock_doc(mr)
        try:
            put(backend, bucket, key, doc, IfNoneMatch="*")
            new.append(unit)
            info(f"  locked (new)        {unit}")
        except ParamValidationError as e:
            raise SystemExit(f"boto3/botocore too old for S3 conditional writes (IfNoneMatch): {e}")
        except ClientError as e:
            if code(e) not in CONFLICT:
                raise
            holder, etag = read(backend, bucket, key)
            hmr = int(holder.get("mr", -1))
            if hmr == int(mr):
                doc["since"] = holder.get("since", doc["since"])
                put(backend, bucket, key, doc)
                kept.append(unit)
                info(f"  locked (refreshed)  {unit} - already held by this MR")
            elif merged(hmr):
                doc["took_over_from"] = hmr
                try:
                    put(backend, bucket, key, doc, IfMatch=etag)
                except ClientError as e2:
                    if code(e2) not in CONFLICT:
                        raise
                    conflicts[unit] = holder  # changed under us: treat as held
                    warn(f"  HELD BY !{hmr}  {unit} (changed while taking it over)")
                    continue
                taken.append((unit, holder))
                warn(f"  TAKEN OVER from merged !{hmr}  {unit} - its post-merge plan was not clean; this MR reconciles it")
            else:
                conflicts[unit] = holder
                warn(f"  HELD BY !{holder.get('mr')}  {unit} ({holder.get('source_branch', '')}, since {holder.get('since', '?')})")
    lines = ["#### Unit locks", ""]
    if conflicts:
        warn(f"{len(conflicts)} unit(s) held by another MR: giving back the {len(new)} lock(s) this run took (all or nothing)")
        for unit in new:  # all or nothing: give back what this run took
            backend, bucket, key = where(unit)
            s3(backend).delete_object(Bucket=bucket, Key=key)
        for unit, holder in taken:  # and hand taken-over locks back
            backend, bucket, key = where(unit)
            put(backend, bucket, key, holder)
        lines.append(":lock: **Locked by another merge request** - merge or close it first, then re-run this pipeline:")
        lines += [f"- `{u[len('aws/'):]}` held by !{h.get('mr')} ({h.get('source_branch', '')}, since {h.get('since', '?')})"
                  for u, h in sorted(conflicts.items())]
    else:
        lines.append(f":lock: {len(new) + len(kept) + len(taken)} unit(s) locked by this MR until it is merged with a "
                     f"clean post-merge plan, or closed.")
        if taken:
            lines.append(f":unlock: {len(taken)} lock(s) taken over from merged MR(s) whose post-merge plan was not "
                         "clean - this MR's plan and apply reconcile them:")
            lines += [f"- `{u[len('aws/'):]}` from !{h.get('mr')}" for u, h in sorted(taken, key=lambda t: t[0])]
    open(os.path.join(OUT, "locks.md"), "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))
    if conflicts:
        sys.exit(1)


def release(mr):
    n = 0
    for backend, bucket, key, data in all_locks():
        if int(data.get("mr", -1)) == int(mr):
            s3(backend).delete_object(Bucket=bucket, Key=key)
            info(f"released s3://{bucket}/{key} (MR !{mr})")
            n += 1
    info(f"MR !{mr}: {n} lock(s) released")
    return n


def post_merge():
    summary = json.load(open(os.path.join(OUT, "summary.json")))
    sha = os.environ.get("CI_COMMIT_SHA", "")
    mrs = gitlab_api.mrs_for_commit(sha, os.environ.get("CI_COMMIT_MESSAGE", ""))
    clean = summary["changed"] == 0 and summary["failed"] == 0
    info(f"post-merge plan of {sha[:8]}: {summary.get('changed')} unit(s) with changes, {summary.get('failed')} failed "
         f"-> {'clean: release the locks' if clean else 'NOT clean: keep the locks, comment on the MR'}")
    info(f"merged MR(s) of this commit: {', '.join('!' + str(m) for m in mrs) or 'none found'}")
    if not mrs:
        info(f"no merge request found for {sha}; nothing to release")
        sys.exit(0 if clean else 1)
    if clean:
        for mr in mrs:
            release(mr)
        return
    body = open(os.path.join(OUT, "summary.md")).read().replace(PLAN_MARKER, MARKER, 1)
    body = (MARKER + "\n:no_entry: **Post-merge plan is not clean** - the unit locks of this MR are kept until "
            "the code and the infrastructure agree again (apply, or fix the code in a new MR).\n\n"
            + body.split("\n", 1)[1])
    for mr in mrs:
        if not gitlab_api.upsert_mr_note(mr, MARKER, body):
            print(body)
    sys.exit(1)


def clean():
    now = dt.datetime.now(dt.timezone.utc)
    by_mr = {}
    for backend, bucket, key, data in all_locks():
        by_mr.setdefault(int(data.get("mr", -1)), []).append((backend, bucket, key, data))
    problems = []
    for mr, locks in sorted(by_mr.items()):
        state = gitlab_api.mr_state(mr) if gitlab_api.enabled() else None
        oldest = min(dt.datetime.fromisoformat(d.get("since")) for *_, d in locks)
        age = (now - oldest).days
        info(f"MR !{mr}: {len(locks)} lock(s), state {state or 'unknown (no token)'}, oldest {age} day(s)")
        if state == "closed":
            release(mr)
        elif state == "merged":
            problems.append(f"MR !{mr} is merged but still holds {len(locks)} lock(s): its post-merge plan was not clean")
        elif age > TTL_DAYS:
            problems.append(f"MR !{mr} holds {len(locks)} lock(s) for {age} days")
    for p in problems:
        warn(p)
    sys.exit(1 if problems else 0)


def list_locks():
    for _, bucket, key, data in all_locks():
        print(f"s3://{bucket}/{key}  MR !{data.get('mr')}  {data.get('source_branch', '')}  since {data.get('since')}")


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "acquire":
        acquire()
    elif cmd == "release" and len(sys.argv) > 2:
        release(sys.argv[2])
    elif cmd == "post-merge":
        post_merge()
    elif cmd == "clean":
        clean()
    elif cmd == "list":
        list_locks()
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
