#!/usr/bin/env python3
"""Checks before the manual apply job of a merge request into the default branch.

    python3 ci/apply_gate.py

Refuses (exit 1, reasons printed) unless every one of these holds:
  1. pipeline of a merge request whose target is the default branch
  2. the MR is open and its head is still this pipeline's commit (no push since)
  3. the MR branch contains the current default branch, OR the merge would
     change nothing this pipeline did not plan. Trial merge (commit object
     only) of the default branch into HEAD, then Terragrunt's Git filter:
     `...[HEAD...<trial merge>]` (what the default branch brings, plus every
     unit depending on one of those) must hold none of the planned units, and
     `[origin/<default>...<trial merge>]` (what the MR brings = what
     post-merge plans) must hold only planned units. A conflict, a failed
     check, or an MR that deletes units: rebase. The MR locks already keep two
     open MRs off the same unit; this catches shared files, units added on the
     default branch, and dependency outputs, which the locks do not.
  4. this pipeline's plans finished: summary.json with no failed plan (destroy
     plans included), and a plan file for every unit to apply or destroy
  5. every affected and every deleted unit is locked by this MR
  6. deleted units with resources left (their destroy plan deletes something):
     a. env in DESTROY_ENVS (default "*": every env, prd included)
     b. the MR carries the label unit-delete-approved
     c. only with DESTROY_REQUIRE_APPROVAL=true (default false): approved by
        someone other than the author
     d. the MR changes no other unit (destroy and apply are never mixed: split)
  7. every unit moved by the MR plans without create / delete / replace (its
     state was moved to the new key; otherwise apply would create duplicates)
No MR approval is required by this gate, for an apply or a destroy, unless
DESTROY_REQUIRE_APPROVAL=true for destroys (6c): who may run the job at all is
the protected environment of the apply job (docs/ci.md, "Credentials").
Writes $CI_OUT/apply_units.txt (affected units whose plan has changes; units
without changes are not applied) and $CI_OUT/destroy_units.txt (deleted units
whose destroy plan deletes something; already destroyed ones are skipped).

GITLAB_BOT_TOKEN is required (MR state, labels); without it the
gate fails closed.
"""
import json
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import deleted_state  # noqa: E402
import gitlab_api  # noqa: E402
from cilog import error, info, warn  # noqa: E402

DELETE_LABEL = "unit-delete-approved"

OUT = os.environ.get("CI_OUT", "ci-out")


def lines(name):
    try:
        return [l.strip() for l in open(os.path.join(OUT, name)) if l.strip()]
    except FileNotFoundError:
        return []


def unit_path(line):
    """A `terragrunt find` output line -> aws/<...> (same normalisation as ci/detect.sh), None if not a path."""
    line = line.strip()
    if line.startswith("./"):
        line = line[2:]
    if not re.match(r"^[a-z0-9]", line):
        return None
    return "aws/" + (line[len("aws/"):] if line.startswith("aws/") else line)


def find(expr):
    """`terragrunt find --filter expr` from the repository root -> (set of aws/<...> units, error or None)."""
    f = subprocess.run(["terragrunt", "find", "--working-dir", "aws", "--filter", expr], capture_output=True, text=True)
    if f.returncode != 0:
        return set(), f"terragrunt find --filter '{expr}' failed: {f.stderr.strip()[-300:]}"
    return {p for p in map(unit_path, f.stdout.splitlines()) if p}, None


def default_branch_drift(default, units):
    """None when HEAD contains origin/<default>. Otherwise, for the units this pipeline planned:
    {"hits": [planned units that what the default branch merged since the branch reaches],
     "unplanned": [units the merge would change for this MR that this pipeline did not plan],
     "reached": n} or {"error": why it cannot be worked out}."""
    subprocess.run(["git", "fetch", "-q", "origin", default], check=True)
    if subprocess.run(["git", "merge-base", "--is-ancestor", f"origin/{default}", "HEAD"]).returncode == 0:
        return None
    # The code the merge would put on the default branch, as a commit object: no checkout, no ref.
    mt = subprocess.run(["git", "merge-tree", "--write-tree", "HEAD", f"origin/{default}"],
                        capture_output=True, text=True)
    if mt.returncode == 1:
        return {"error": f"it conflicts with {default}"}
    if mt.returncode != 0 or not mt.stdout.split():
        return {"error": f"git merge-tree failed: {mt.stderr.strip()[-300:]}"}
    ident = {f"GIT_{who}_{what}": val for who in ("AUTHOR", "COMMITTER")
             for what, val in (("NAME", "apply-gate"), ("EMAIL", "apply-gate@ci.invalid"))}
    ct = subprocess.run(["git", "commit-tree", mt.stdout.split()[0], "-p", "HEAD", "-p", f"origin/{default}",
                         "-m", "apply gate: trial merge"], capture_output=True, text=True, env={**os.environ, **ident})
    if ct.returncode != 0:
        return {"error": f"git commit-tree failed: {ct.stderr.strip()[-300:]}"}
    merged = ct.stdout.strip()
    # 1. What the default branch brings into this MR's code: [HEAD...merged] = units whose directory or
    #    a file they read differs; `...` before it = plus every unit that depends on one of them (a
    #    dependency block reads its outputs). None of them may be a unit this pipeline planned.
    reached, err = find(f"...[HEAD...{merged}]")
    if err:
        return {"error": err}
    # 2. What this MR brings into the default branch: [origin/<default>...merged] = the units post-merge
    #    plans. All must be units this pipeline planned - e.g. a unit added on the default branch that
    #    reads a file this MR changes would otherwise reach it unplanned. Units the merge removes (this
    #    MR's moves) are not checked: a moved unit's new path is in `units`.
    post, err = find(f"[origin/{default}...{merged}]")
    if err:
        return {"error": err}
    unplanned = sorted(u for u in post - set(units)
                       if subprocess.run(["git", "cat-file", "-e", f"{merged}:{u}/terragrunt.hcl"],
                                         capture_output=True).returncode == 0)
    info(f"branch is behind {default}: trial merge {merged[:8]}; {len(reached)} unit(s) changed by "
         f"{default}'s side or depending on one: {', '.join(sorted(u[len('aws/'):] for u in reached)) or 'none'}; "
         f"{len(post)} unit(s) changed by this MR's side: {', '.join(sorted(u[len('aws/'):] for u in post)) or 'none'}")
    return {"hits": sorted(u for u in units if u in reached), "unplanned": unplanned, "reached": len(reached)}


def locks_held(units, mr):
    import mr_lock
    missing = []
    for unit in units:
        try:
            backend, bucket, key = mr_lock.where(unit)
            data, _ = mr_lock.read(backend, bucket, key)
        except Exception:  # noqa: BLE001 - no lock object at all
            missing.append(unit)
            continue
        if int(data.get("mr", -1)) != int(mr):
            missing.append(unit)
    return missing


def check(env=os.environ, api=gitlab_api, drift=default_branch_drift, locks=locks_held):
    """Returns (reasons, units_to_apply, units_to_destroy). Pure enough to self-test with fakes."""
    reasons = []
    mr = env.get("CI_MERGE_REQUEST_IID")
    default = env.get("CI_DEFAULT_BRANCH", "main")
    if not mr or env.get("CI_MERGE_REQUEST_TARGET_BRANCH_NAME") != default:
        return [f"apply runs only in merge request pipelines targeting {default}"], [], []
    if not api.enabled():
        return ["GITLAB_BOT_TOKEN is not set: cannot check the MR state"], [], []

    mr_info = api.call("GET", f"/merge_requests/{mr}") or {}
    author = (mr_info.get("author") or {}).get("username")

    def approvers():
        appr = api.call("GET", f"/merge_requests/{mr}/approvals") or {}
        return [a["user"]["username"] for a in appr.get("approved_by") or [] if a.get("user")]

    if mr_info.get("state") != "opened":
        reasons.append(f"MR !{mr} is {mr_info.get('state')}, not opened")
    if mr_info.get("sha") != env.get("CI_COMMIT_SHA"):
        reasons.append("the MR head moved since this pipeline: run the new pipeline")
    affected = lines("affected.txt")
    deleted = lines("deleted.txt")
    d = drift(default, affected)
    if d is not None:
        again = "rebase, then the new pipeline plans again"
        if deleted:
            reasons.append(f"branch is behind {default} and the MR deletes units (destroy plans of the base): {again}")
        elif d.get("error"):
            reasons.append(f"branch is behind {default} and {d['error']}: {again}")
        elif d.get("hits") or d.get("unplanned"):
            why = []
            if d.get("hits"):
                why.append(f"its changes since the branch reach {', '.join(u[len('aws/'):] for u in d['hits'])} "
                           "(changed, a file they read, or a dependency)")
            if d.get("unplanned"):
                why.append(f"the merge would also change {', '.join(u[len('aws/'):] for u in d['unplanned'])}, "
                           f"not planned by this pipeline (on {default} only, reading a file this MR changes)")
            reasons.append(f"branch is behind {default}: {'; '.join(why)}: {again}")
        else:
            info(f"branch is behind {default}, but its changes since the branch reach none of the "
                 f"{len(affected)} unit(s) of this MR: no rebase needed")
    summary_path = os.path.join(OUT, "summary.json")
    if not os.path.exists(summary_path):
        return reasons + ["no plan summary in this pipeline"], [], []
    summary = json.load(open(summary_path))
    if summary.get("failed"):
        reasons.append(f"{summary['failed']} plan(s) failed")
    for m in lines("moved.txt"):
        new = m.split(" -> ")[-1]
        r = summary["per_unit"].get(new, {})
        if r.get("create") or r.get("delete") or r.get("replace") or r.get("status") == "failed":
            reasons.append(f"moved unit {new[len('aws/'):]} plans create/delete: move its state first")

    to_apply = [u for u in affected if summary["per_unit"].get(u, {}).get("status") == "changes"]
    for u in to_apply:
        if not os.path.exists(os.path.join(OUT, "plans", u[len("aws/"):], "tfplan.tfplan")):
            reasons.append(f"no saved plan for {u}")
    to_destroy = []
    for u in deleted:
        r = summary["per_unit"].get(u, {})
        rel = u[len("aws/"):]
        if not r or r.get("status") == "failed":
            reasons.append(f"destroy plan of deleted unit {rel} failed or missing (plan job, plan-destroy.log)")
            continue
        if not r.get("delete"):
            continue  # nothing left in its state: already destroyed
        to_destroy.append(u)
        if not deleted_state.ci_destroy_allowed(u, env):
            reasons.append(f"deleted unit {rel} is in env {deleted_state.env_of(u)}: CI destroys only in "
                           f"{deleted_state.destroy_envs_label(env)} (DESTROY_ENVS). Destroy it locally "
                           f"from the default branch (cd {u} && TG_IAC_ROLE=apply terragrunt destroy), re-run the pipeline, then merge")
        if not os.path.exists(os.path.join(OUT, "destroy-plans", rel, "tfplan.tfplan")):
            reasons.append(f"no saved destroy plan for {u}")
    if to_destroy:
        if DELETE_LABEL not in (mr_info.get("labels") or []):
            reasons.append(f"the MR destroys {len(to_destroy)} deleted unit(s): add the label {DELETE_LABEL}")
        if deleted_state.approval_required(env) and not [a for a in approvers() if a != author]:
            reasons.append("the MR destroys deleted units: it needs an approval by someone other than the author "
                           f"({author})")
        if to_apply:
            reasons.append(f"the MR destroys {len(to_destroy)} deleted unit(s) and changes {len(to_apply)} other "
                           "unit(s): destroy and apply are never mixed - move the deletion to its own MR")
    missing = locks(affected + deleted, mr)
    if missing:
        reasons.append("units not locked by this MR: " + ", ".join(m[len("aws/"):] for m in missing))
    return reasons, to_apply, to_destroy


def main():
    env = os.environ
    info(f"apply gate for MR !{env.get('CI_MERGE_REQUEST_IID', '?')} at {env.get('CI_COMMIT_SHORT_SHA', '?')}: "
         "MR pipeline into the default branch, MR open with this head, branch up to date with it or its changes "
         "since the branch reaching none of its units, plans finished with "
         "saved plan files, units locked by this MR, moved units without create/destroy; deleted units destroyed "
         f"({deleted_state.destroy_envs_label(env)}) with the label {DELETE_LABEL}"
         + (" and an approval by someone other than the author" if deleted_state.approval_required(env) else "")
         + ", never mixed with other changes")
    info(f"affected units: {len(lines('affected.txt'))}, moved: {len(lines('moved.txt'))}, deleted: {len(lines('deleted.txt'))}")
    reasons, units, destroy = check()
    if reasons:
        error("APPLY REFUSED:")
        for r in reasons:
            error(f"  - {r}")
        sys.exit(1)
    open(os.path.join(OUT, "apply_units.txt"), "w").write("".join(u + "\n" for u in units))
    open(os.path.join(OUT, "destroy_units.txt"), "w").write("".join(u + "\n" for u in destroy))
    info(f"apply gate passed: {len(units)} unit(s) with changes to apply (units without changes are skipped)")
    for u in units:
        print(f"  {u}")
    if destroy:
        warn(f"{len(destroy)} deleted unit(s) to DESTROY with their saved destroy plans:")
        for u in destroy:
            print(f"  {u}")
    already = [u for u in lines("deleted.txt") if u not in destroy]
    if already:
        info(f"{len(already)} deleted unit(s) with nothing left in their state (already destroyed): skipped")


if __name__ == "__main__":
    main()
