#!/usr/bin/env python3
"""Units deleted by the change: what their state holds and who destroys them.

    python3 ci/deleted_state.py

A unit deleted by the MR has no terragrunt.hcl at the head. ci/run_units.sh
plans its destroy in a worktree of the detection base (where the unit still
exists); this script runs first and explains, per deleted unit, the state
object, every managed resource still in it and what happens next:

  - env in DESTROY_ENVS (default "*": every env, prd included): the manual
    apply job destroys it with the saved destroy plan (label
    unit-delete-approved; no MR approval unless DESTROY_REQUIRE_APPROVAL=true);
  - an env left out of DESTROY_ENVS: CI does not destroy it - destroy locally
    from the default branch, then re-run the pipeline.

Read-only (plan role), exit 0. Writes $CI_OUT/deleted_state.json
    {"aws/...": {"bucket", "key", "env", "ci_destroy",
                 "resources": [{"address", "id"}]} | {..., "error": "AccessDenied"}}
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import unit_path  # noqa: E402
from cilog import info, warn  # noqa: E402

OUT = os.environ.get("CI_OUT", "ci-out")
DEFAULT_DESTROY_ENVS = "*"  # every env, prd included


def destroy_envs(env=os.environ):
    return env.get("DESTROY_ENVS", DEFAULT_DESTROY_ENVS).split()


def destroy_envs_label(env=os.environ):
    envs = destroy_envs(env)
    return "every env" if "*" in envs else (" ".join(envs) or "no env")


def env_of(unit):
    """The env of the unit's account (ci/unit_path.py); prd when unknown."""
    return unit_path.env_of(unit)


def ci_destroy_allowed(unit, env=os.environ):
    envs = destroy_envs(env)
    return "*" in envs or env_of(unit) in envs


def approval_required(env=os.environ):
    # no approval by default, like a plain apply
    return env.get("DESTROY_REQUIRE_APPROVAL", "false").lower() == "true"


def read_lines(path):
    try:
        return [l.strip() for l in open(path) if l.strip()]
    except FileNotFoundError:
        return []


def state_of(unit):
    import state_backend as sb
    key = sb.state_key(unit)
    res = {"bucket": None, "key": key, "env": env_of(unit), "ci_destroy": ci_destroy_allowed(unit)}
    try:
        backend = sb.backend_of(unit)  # the unit's own account: its bucket, its plan role
        res["bucket"] = backend["bucket"]
        body = sb.s3_client(backend, "plan").get_object(Bucket=backend["bucket"], Key=key)["Body"].read()
        state = json.loads(body)
    except (Exception, SystemExit) as e:  # noqa: BLE001 - reported, the destroy plan is the reference
        code = getattr(e, "response", {}).get("Error", {}).get("Code", e.__class__.__name__)
        if code in ("NoSuchKey", "404"):
            return {**res, "resources": [], "absent": True}
        return {**res, "error": code if code != "SystemExit" else str(e)}
    resources = []
    for r in state.get("resources") or []:
        if r.get("mode") != "managed":
            continue
        addr = (f"{r['module']}." if r.get("module") else "") + f"{r['type']}.{r['name']}"
        for inst in r.get("instances") or []:
            ik = inst.get("index_key")
            resources.append({
                "address": addr + ("" if ik is None else f"[{json.dumps(ik)}]"),
                "id": str((inst.get("attributes") or {}).get("id", "")),
            })
    return {**res, "resources": resources}


def main():
    deleted = read_lines(os.path.join(OUT, "deleted.txt"))
    if not deleted:
        return
    base = ""
    for line in read_lines(os.path.join(OUT, "detect.env")):
        if line.startswith("DETECT_BASE="):
            base = line.split("=", 1)[1][:8]
    gate = "label unit-delete-approved" + (", approved by someone other than the author" if approval_required() else "")
    warn(f"{len(deleted)} unit(s) deleted by this change: no terragrunt.hcl at the head, so they are planned "
         f"as DESTROY in a worktree of the base{f' {base}' if base else ''} where they still exist "
         f"(CI destroys in: {destroy_envs_label()}):")
    result, left = {}, 0
    for u in deleted:
        s = state_of(u)
        result[u] = s
        print("", flush=True)
        warn(f"deleted unit {u[len('aws/'):]}  (env {s['env']})")
        info(f"  state s3://{s['bucket']}/{s['key']}")
        if "error" in s:
            warn(f"  state not readable ({s['error']}): the destroy plan below is the reference")
            continue
        if not s["resources"]:
            info("  state " + ("absent" if s.get("absent") else "empty") + ": nothing left in AWS, nothing to destroy")
            continue
        left += len(s["resources"])
        info(f"  {len(s['resources'])} resource(s) still in state:")
        for r in s["resources"]:
            print(f"      - {r['address']}" + (f"   id={r['id']}" if r["id"] else ""), flush=True)
        if s["ci_destroy"]:
            info(f"  -> destroyed by the manual apply job with the saved destroy plan ({gate}); then merge")
        else:
            warn(f"  -> env {s['env']} is not in DESTROY_ENVS: CI does not destroy it. Destroy locally from the "
                 f"default branch (cd {u} && TG_IAC_ROLE=apply terragrunt destroy), re-run this pipeline, then merge")
    print("", flush=True)
    info(f"deleted units: {left} resource(s) still in their state")
    json.dump(result, open(os.path.join(OUT, "deleted_state.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
