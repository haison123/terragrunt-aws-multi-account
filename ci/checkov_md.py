#!/usr/bin/env python3
"""Turn checkov's JUnit report ($CI_OUT/checkov.xml) into $CI_OUT/checkov.md for
the MR note: findings accepted by .checkov.baseline, then failed checks per
resource, the blocking ones (.checkov.yaml hard-fail-on) first."""
import os
import re
import xml.etree.ElementTree as ET

out = os.environ.get("CI_OUT", "ci-out")
src = os.path.join(out, "checkov.xml")
hard = set(re.findall(r"CKV2?_[A-Z]+_\d+", open(".checkov.yaml").read().split("hard-fail-on:", 1)[-1]))
lines = ["#### Checkov (plan JSON)", ""]
if not os.path.exists(src):
    lines.append("No report (no plans, or checkov did not run).")
else:
    failed, accepted = [], []
    for tc in ET.parse(src).getroot().iter("testcase"):
        name = tc.get("name") or ""
        m = re.search(r"(CKV2?_[A-Z]+_\d+)", name)
        cid = m.group(1) if m else "?"
        skipped = tc.find("skipped")
        if skipped is not None and skipped.get("message") == "baseline-skipped":
            accepted.append((cid, tc.get("classname") or ""))
        if tc.find("failure") is None:
            continue
        failed.append((cid in hard, cid, name, tc.get("classname") or ""))
    if accepted:
        lines.append(f"{len(accepted)} finding(s) accepted by `.checkov.baseline` (not blocking):")
        lines += [f"- {cid} `{res.split('/tfplan.json.', 1)[0].lstrip('/')}`: `{res.split('/tfplan.json.', 1)[-1]}`"
                  for cid, res in accepted[:30]]
        lines.append("")
    if not failed:
        lines.append(":white_check_mark: no failed checks")
    else:
        blocking = sum(1 for f in failed if f[0])
        lines.append(f"{len(failed)} failed check(s), **{blocking} blocking** (`.checkov.yaml` hard-fail-on).")
        lines += ["", "<details><summary>Findings</summary>", "", "| Blocking | Check | Resource |", "|---|---|---|"]
        for is_hard, cid, name, res in sorted(failed, key=lambda f: (not f[0], f[1]))[:200]:
            lines.append(f"| {':no_entry:' if is_hard else ''} | {cid} {name.split(cid, 1)[-1].strip(' :-]')[:90]} | `{res[:120]}` |")
        lines += ["", "</details>"]
open(os.path.join(out, "checkov.md"), "w").write("\n".join(lines) + "\n")
print("\n".join(lines))
