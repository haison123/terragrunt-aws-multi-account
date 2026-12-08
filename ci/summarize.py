#!/usr/bin/env python3
"""Summarise the unit plans of a pipeline (MR comment, job report).

    python3 ci/summarize.py [plans-json dir name, default "plans"]

Reads $CI_OUT/affected.txt, deleted.txt, detect.env and the JSON plans written
by ci/run_units.sh plan ($CI_OUT/plans-json/<path below aws/>/tfplan.json, and
$CI_OUT/destroy-plans-json/... for the deleted units).
Writes $CI_OUT/summary.md (markdown, starts with the MR note marker) and
$CI_OUT/summary.json:
    {"units": N, "changed": N, "failed": N, "destroys": N, "deleted": N,
     "to_destroy": N, "moved": N,
     "per_unit": {"aws/...": {"status": "...", "create": .., ...,
                              "deleted": true, "env": "dev", "ci_destroy": true}}}
A unit without a JSON plan is "failed" (its plan did not finish).

A deleted unit has no code left at the head: its plan is the DESTROY plan made
in a worktree of the detection base. It counts in "changed" while it still has
resources to destroy and in "failed" when its destroy plan failed, so the
post-merge plan stays "not clean" until it is really gone.
"""
import json
import os
import sys

MARKER = "<!-- terragrunt:plan -->"
MAX_DETAIL_LINES = 300

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
out = os.environ.get("CI_OUT", "ci-out")
name = sys.argv[1] if len(sys.argv) > 1 else "plans"


def read_lines(path):
    try:
        return [l.strip() for l in open(path) if l.strip()]
    except FileNotFoundError:
        return []


def read_env(path):
    env = {}
    for line in read_lines(path):
        if "=" in line:
            k, v = line.split("=", 1)
            env[k] = v
    return env


def deleted_states():
    """$CI_OUT/deleted_state.json of ci/deleted_state.py ({} when missing)."""
    try:
        return json.load(open(os.path.join(out, "deleted_state.json")))
    except (OSError, ValueError):
        return {}


def destroy_policy():
    import deleted_state
    return deleted_state


def env_of(unit):
    import unit_path
    return unit_path.env_of(unit)


def kind(actions):
    if actions in (["no-op"], ["read"]):
        return None
    if "delete" in actions and "create" in actions:
        return "replace"
    if actions == ["create"]:
        return "create"
    if actions == ["update"]:
        return "update"
    if actions == ["delete"]:
        return "delete"
    return "+".join(actions)


def unit_plan(unit, plans=None):
    p = os.path.join(out, f"{plans or name}-json", unit[len("aws/"):], "tfplan.json")
    if not os.path.exists(p):
        return {"status": "failed"}
    plan = json.load(open(p))
    counts = {"create": 0, "update": 0, "delete": 0, "replace": 0, "import": 0, "move": 0}
    lines = []
    for rc in plan.get("resource_changes") or []:
        ch = rc.get("change") or {}
        k = kind(ch.get("actions") or [])
        moved = rc.get("previous_address")
        imp = ch.get("importing")
        if k:
            counts[k] = counts.get(k, 0) + 1
        if imp:
            counts["import"] += 1
        if moved:
            counts["move"] += 1
        if k or imp or moved:
            tag = k or ("import" if imp else "move")
            extra = f" (from `{moved}`)" if moved else ""
            lines.append(f"{tag:8s} {rc['address']}{extra}")
    outputs = [k for k, v in (plan.get("output_changes") or {}).items() if v.get("actions") != ["no-op"]]
    changed = any(counts[k] for k in ("create", "update", "delete", "replace", "import", "move"))
    return {
        "status": "changes" if changed else ("outputs only" if outputs else "no changes"),
        **counts,
        "outputs": len(outputs),
        "lines": lines,
    }


def main():
    units = read_lines(os.path.join(out, "affected.txt"))
    deleted = read_lines(os.path.join(out, "deleted.txt"))
    moved = read_lines(os.path.join(out, "moved.txt"))
    env = read_env(os.path.join(out, "detect.env"))
    per = {u: unit_plan(u) for u in units}
    pol = destroy_policy() if deleted else None
    states = deleted_states() if deleted else {}
    for u in deleted:
        per[u] = unit_plan(u, "destroy-plans")
        s = states.get(u)
        if per[u]["status"] == "failed" and s is not None and "error" not in s and not s.get("resources"):
            # no destroy plan on purpose (ci/run_units.sh): its state is empty or absent
            per[u] = {"status": "no changes", "create": 0, "update": 0, "delete": 0, "replace": 0,
                      "import": 0, "move": 0, "outputs": 0, "lines": [], "state_empty": True}
        per[u].update(deleted=True, env=pol.env_of(u),
                      ci_destroy=pol.ci_destroy_allowed(u))

    failed = [u for u in units + deleted if per[u]["status"] == "failed"]
    changed = [u for u in units + deleted if per[u]["status"] == "changes"]
    destroys = sum(per[u].get("delete", 0) + per[u].get("replace", 0) for u in units)
    to_destroy = sum(per[u].get("delete", 0) for u in deleted)

    sha = os.environ.get("CI_COMMIT_SHORT_SHA", "local")
    mode = env.get("DETECT_MODE", "?")
    md = [MARKER, f"### Terragrunt plan - `{sha}`", ""]
    md.append(f"Detection: **{mode}**" + (f" (base `{env['DETECT_BASE'][:8]}`)" if env.get("DETECT_BASE") else "")
              + f" · units: **{len(units)}** · with changes: **{len([u for u in changed if u in units])}**"
              + f" · failed: **{len(failed)}**"
              + (f" · destroy/replace: **{destroys}** :warning:" if destroys else "")
              + (f" · deleted units: **{len(deleted)}**" + (f" (to destroy: **{to_destroy}**) :boom:" if to_destroy else "")
                 if deleted else ""))
    md.append("")
    if moved:
        md.append(":warning: **Moved units** - the state key follows the path: move the state first (docs/ci.md); "
                  "a moved unit planning creates means its state did not move:")
        md += [f"- `{m}`" for m in moved]
        md.append("")
    if deleted:
        envs = pol.destroy_envs_label()
        gate = "label `unit-delete-approved`" + (" + approval by someone other than the author"
                                                 if pol.approval_required() else "")
        base = f" `{env['DETECT_BASE'][:8]}`" if env.get("DETECT_BASE") else ""
        md.append(f":boom: **Deleted units** - no code left at the head: planned as **DESTROY** in a worktree of the "
                  f"base{base}. CI destroys them ({envs}) from "
                  f"the manual apply job ({gate}); elsewhere destroy locally from the default branch, re-run, then merge (docs/ci.md):")
        md += ["", "| Deleted unit | Env | Destroy plan | destroy | Destroyed by |", "|---|---|---|---|---|"]
        for u in deleted:
            r = per[u]
            if r["status"] == "failed":
                plan, n, by = ":x: **failed**", "", "fix the destroy plan first (plan job log, `plan-destroy.log`)"
            elif r.get("delete"):
                plan, n = ":boom: destroy", str(r["delete"])
                by = "CI apply job" if r["ci_destroy"] else f":warning: you, locally (env `{r['env']}` not in DESTROY_ENVS)"
            else:
                plan, n, by = (":white_check_mark: nothing left" + (" (state empty: not planned)" if r.get("state_empty") else ""),
                               "0", "- (already destroyed: merge)")
            md.append(f"| `{u[len('aws/'):]}` | {r['env']} | {plan} | {n} | {by} |")
        md.append("")
    if units:
        md.append("| Unit | Env | Plan | add | change | destroy | replace | import/move | outputs |")
        md.append("|---|---|---|---|---|---|---|---|---|")
        for u in units:
            r = per[u]
            if r["status"] == "failed":
                md.append(f"| `{u[len('aws/'):]}` | {env_of(u)} | :x: **failed** | | | | | | |")
                continue
            icon = {"changes": ":large_orange_diamond:", "outputs only": ":white_circle:", "no changes": ":white_check_mark:"}[r["status"]]
            warn = " :warning:" if r["delete"] or r["replace"] else ""
            md.append(f"| `{u[len('aws/'):]}` | {env_of(u)} | {icon} {r['status']}{warn} | {r['create']} | {r['update']} "
                      f"| {r['delete']} | {r['replace']} | {r['import'] + r['move']} | {r['outputs']} |")
        md.append("")
    detail = []
    for u in changed:
        detail.append(f"# {u[len('aws/'):]}" + ("   (deleted unit: DESTROY plan, base worktree)" if u in deleted else ""))
        detail += per[u]["lines"]
    if detail:
        cut = detail[:MAX_DETAIL_LINES]
        md += ["<details><summary>Resource changes</summary>", "", "```", *cut]
        if len(detail) > len(cut):
            md.append(f"... {len(detail) - len(cut)} more lines - see the plan job artifacts")
        md += ["```", "", "</details>", ""]
    if failed:
        md.append("Failed plans: see the plan job log.")
    url = os.environ.get("CI_PIPELINE_URL")
    if url:
        md.append(f"Pipeline: {url}")

    open(os.path.join(out, "summary.md"), "w").write("\n".join(md) + "\n")
    json.dump({
        "units": len(units), "changed": len(changed), "failed": len(failed),
        "destroys": destroys, "deleted": len(deleted), "to_destroy": to_destroy, "moved": len(moved),
        "per_unit": {u: {k: v for k, v in per[u].items() if k != "lines"} for u in units + deleted},
    }, open(os.path.join(out, "summary.json"), "w"), indent=1)
    print(f"[INFO] {len(units)} unit plan(s) summarised: {len([u for u in changed if u in units])} with changes, "
          f"{destroys} destroy/replace; {len(deleted)} deleted unit(s) planned as DESTROY: {to_destroy} resource(s) "
          f"to destroy; {len(failed)} failed -> {out}/summary.md, summary.json", flush=True)
    for u in failed:
        log = "plan-destroy.log" if u in deleted else "plan.log"
        print(f"[ERROR] plan failed: {u} (see {out}/{log})", flush=True)
    print("\n".join(md))


if __name__ == "__main__":
    main()
