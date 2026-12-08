#!/usr/bin/env bash
# Run one Terraform command on a list of units, dependency-ordered.
#
#   ci/run_units.sh plan      units of $CI_OUT/affected.txt; plan -lock=false (read-only),
#                             plan files + JSON under $CI_OUT/plans/ and $CI_OUT/plans-json/.
#                             Units of $CI_OUT/deleted.txt: plan -destroy -lock=false in a
#                             worktree of the detection base (the head has no code for them),
#                             under $CI_OUT/destroy-plans/ and $CI_OUT/destroy-plans-json/
#   ci/run_units.sh validate  units of $CI_OUT/affected.txt; init + validate
#                             (TG_TFLINT=true adds the tflint hook of aws/root.hcl)
#   ci/run_units.sh tflint    the same units through the tflint hook, --no-auto-init: run
#                             right after `validate` in the same job, it reuses that init.
#                             Not blocking: always exits 0, the result goes to
#                             $CI_OUT/tflint.md (MR note) and $CI_OUT/validate-tflint.log
#   ci/run_units.sh apply     units of $CI_OUT/apply_units.txt (ci/apply_gate.py): applies the
#                             plan files the plan job saved in this pipeline; units of
#                             $CI_OUT/destroy_units.txt: applies their saved destroy plans in
#                             the base worktree, one unit at a time, dependents first
#
# Credentials: ci/setup.sh sets TG_AUTH_PROVIDER_CMD, so every unit - and every
# dependency read for its outputs - runs with its own account's plan role, or
# apply role in the apply job (TG_IAC_ROLE). The layer guard of aws/root.hcl
# still refuses a unit of an account without account_id, or in the wrong folder.
set -euo pipefail
mode=${1:?plan | validate | tflint | apply}
out=${CI_OUT:-ci-out}
root=$(git rev-parse --show-toplevel)
cd "$root"
. ci/log.sh
case $out in /*) abs_out=$out ;; *) abs_out=$root/$out ;; esac  # --out-dir needs an absolute path

# Worktree of the detection base: where deleted units still have their code.
base_worktree() {
  local base
  base=${DETECT_BASE:-$(sed -n 's/^DETECT_BASE=//p' "$out/detect.env" 2>/dev/null)}
  if [ -z "$base" ]; then
    error "deleted units but no DETECT_BASE (detect.env): cannot check out their code"
    return 1
  fi
  wt=${TG_BASE_WORKTREE:-/tmp/tg-base}
  # Every step checks its own exit code: called as `base_worktree || return 1`,
  # this function runs with set -e off, so a failed step would go unnoticed.
  if ! git cat-file -e "$base^{commit}" 2>/dev/null && ! git fetch -q origin "$base"; then
    error "base commit ${base:0:8} not found and not fetchable"
    return 1
  fi
  if [ "$(git -C "$wt" rev-parse HEAD 2>/dev/null)" != "$(git rev-parse "$base^{commit}")" ]; then
    # The runner reuses its clone (.git) but not /tmp: a worktree registered by an
    # earlier job is "missing but already registered" -> prune it, then add.
    git worktree remove -f "$wt" 2>/dev/null || true
    git worktree prune
    if ! git worktree add -q -f --detach "$wt" "$base"; then
      error "cannot create the base worktree $wt at ${base:0:8}"
      return 1
    fi
  fi
  if [ ! -d "$wt/aws" ]; then
    error "base worktree $wt has no aws/ folder"
    return 1
  fi
  info "base worktree $wt at ${base:0:8} (the code of the deleted units, as last merged)"
}

# Deleted units that need a destroy plan: their state still holds resources,
# or ci/deleted_state.py could not read it. An empty or absent state has nothing
# to destroy (a merged / split / already destroyed unit): planning it would only
# init Terraform in the base worktree. No deleted_state.json (the check failed):
# every deleted unit is planned.
deleted_to_plan() {
  python3 - "$out" <<'PY'
import json, os, sys
out = sys.argv[1]
deleted = [l.strip() for l in open(os.path.join(out, "deleted.txt")) if l.strip()]
try:
    states = json.load(open(os.path.join(out, "deleted_state.json")))
except (OSError, ValueError):
    states = {}
for u in deleted:
    s = states.get(u)
    if s is None or "error" in s or s.get("resources"):
        print(u)
PY
}

common=(run --all --non-interactive --provider-cache --parallelism "${TG_PARALLELISM:-4}")
filters_of() {  # list file -> --filter ./<path below aws>
  filters=()
  while read -r u; do
    [ -n "$u" ] && filters+=(--filter "./${u#aws/}")
  done < "$1"
}

run_plan() {
  local rc=0 start
  if [ -s "$out/deleted.txt" ]; then
    python3 ci/deleted_state.py || warn "deleted units: state check failed (see above)"
  fi
  rm -rf "${out:?}/plans" "${out:?}/plans-json" "${out:?}/destroy-plans" "${out:?}/destroy-plans-json"
  if [ -s "$out/affected.txt" ]; then
    info "plan of $(grep -c . "$out/affected.txt") unit(s) from $out/affected.txt:"
    sed 's/^/  /' "$out/affected.txt"
    info "terraform plan -lock=false (read-only, no state written); plan files -> $out/plans/, JSON -> $out/plans-json/"
    info "full output also in $out/plan.log (job artifact); dependency order and parallelism ${TG_PARALLELISM:-4}"
    filters_of "$out/affected.txt"
    start=$(date +%s)
    set +e
    terragrunt "${common[@]}" --working-dir aws "${filters[@]}" \
      --out-dir "$abs_out/plans" --json-out-dir "$abs_out/plans-json" \
      -- plan -lock=false -input=false -no-color 2>&1 | tee "$out/plan.log"
    rc=${PIPESTATUS[0]}
    set -e
    report plan "$rc" "$start"
  elif [ -s "$out/deleted.txt" ]; then
    info "no remaining unit to plan: this change only deletes units"
  else
    info "no units in $out/affected.txt: nothing to plan"
  fi
  if [ -s "$out/deleted.txt" ]; then
    local drc=0 skipped
    deleted_to_plan > "$out/deleted_plan.txt"
    skipped=$(( $(awk 'NF' "$out/deleted.txt" | wc -l) - $(awk 'NF' "$out/deleted_plan.txt" | wc -l) ))
    if [ "$skipped" -gt 0 ]; then
      info "$skipped deleted unit(s) with an empty or absent state (ci/deleted_state.py): nothing to destroy, no destroy plan"
    fi
  fi
  if [ -s "$out/deleted.txt" ] && [ -s "$out/deleted_plan.txt" ]; then
    base_worktree || return 1
    info "DESTROY plan of $(awk 'NF' "$out/deleted_plan.txt" | wc -l | tr -d ' ') deleted unit(s) in the base worktree:"
    sed 's/^/  /' "$out/deleted_plan.txt"
    info "terraform plan -destroy -lock=false (read-only); plan files -> $out/destroy-plans/, JSON -> $out/destroy-plans-json/, log $out/plan-destroy.log"
    filters_of "$out/deleted_plan.txt"
    start=$(date +%s)
    set +e
    terragrunt "${common[@]}" --working-dir "$wt/aws" "${filters[@]}" \
      --out-dir "$abs_out/destroy-plans" --json-out-dir "$abs_out/destroy-plans-json" \
      -- plan -destroy -lock=false -input=false -no-color 2>&1 | tee "$out/plan-destroy.log"
    drc=${PIPESTATUS[0]}
    set -e
    report "plan -destroy" "$drc" "$start"
    [ "$rc" -ne 0 ] || rc=$drc
  fi
  return "$rc"
}

run_apply() {
  local rc=0 start
  if [ -s "$out/apply_units.txt" ]; then
    info "apply of $(grep -c . "$out/apply_units.txt") unit(s) from $out/apply_units.txt:"
    sed 's/^/  /' "$out/apply_units.txt"
    info "terraform apply of the plan files saved by this pipeline's plan job ($out/plans/), no re-plan; log $out/apply.log"
    filters_of "$out/apply_units.txt"
    start=$(date +%s)
    set +e
    # Same plan files, same commit: Terraform refuses a plan whose state moved on.
    terragrunt "${common[@]}" --working-dir aws "${filters[@]}" --out-dir "$abs_out/plans" \
      -- apply -input=false -no-color 2>&1 | tee "$out/apply.log"
    rc=${PIPESTATUS[0]}
    set -e
    report apply "$rc" "$start"
    [ "$rc" -eq 0 ] || return "$rc"
  fi
  if [ -s "$out/destroy_units.txt" ]; then
    base_worktree || return 1
    # Dependents before their dependencies: reverse DAG order of the base tree,
    # then any unit find did not list.
    terragrunt find --working-dir "$wt/aws" --dag 2>/dev/null | sed 's#^\./##; s#^aws/##; s#^#aws/#' \
      | awk -v w="$out/destroy_units.txt" '
          FILENAME == w { want[$0] = 1; order[++m] = $0; next }
          ($0 in want) && !($0 in seen) { seen[$0] = 1; a[++n] = $0 }
          END { for (i = n; i > 0; i--) print a[i]; for (j = 1; j <= m; j++) if (!(order[j] in seen)) print order[j] }
        ' "$out/destroy_units.txt" - > "$out/destroy_order.txt"
    warn "DESTROY of $(grep -c . "$out/destroy_order.txt") deleted unit(s), one at a time, dependents first:"
    sed 's/^/  /' "$out/destroy_order.txt"
    info "terraform apply of the saved DESTROY plans ($out/destroy-plans/) in the base worktree, no re-plan; log $out/destroy.log"
    : > "$out/destroy.log"
    while read -r u; do
      [ -n "$u" ] || continue
      info "destroying $u"
      start=$(date +%s)
      set +e
      terragrunt "${common[@]}" --working-dir "$wt/aws" --filter "./${u#aws/}" --out-dir "$abs_out/destroy-plans" \
        -- apply -input=false -no-color 2>&1 | tee -a "$out/destroy.log"
      rc=${PIPESTATUS[0]}
      set -e
      report "destroy of ${u#aws/}" "$rc" "$start"
      [ "$rc" -eq 0 ] || return "$rc"
    done < "$out/destroy_order.txt"
  fi
  if [ ! -s "$out/apply_units.txt" ] && [ ! -s "$out/destroy_units.txt" ]; then
    info "nothing to apply or destroy (apply_units.txt and destroy_units.txt are empty)"
  fi
  return 0
}

report() {  # what rc start
  if [ "$2" -eq 0 ]; then
    info "terragrunt $1 finished in $(( $(date +%s) - $3 ))s, exit code 0"
  else
    error "terragrunt $1 failed after $(( $(date +%s) - $3 ))s, exit code $2 - search the log for 'Error' (unit name in brackets)"
  fi
}

case $mode in
  plan)
    run_plan ;;
  apply)
    run_apply ;;
  validate)
    if [ ! -s "$out/affected.txt" ]; then
      info "no units in $out/affected.txt: nothing to validate"
      exit 0
    fi
    info "validate of $(grep -c . "$out/affected.txt") unit(s) from $out/affected.txt:"
    sed 's/^/  /' "$out/affected.txt"
    log="$out/validate.log"
    [ "${TG_TFLINT:-false}" = "true" ] && log="$out/validate-tflint.log"
    info "terraform init + validate$([ "${TG_TFLINT:-false}" = "true" ] && echo ' + tflint hook (.tflint.hcl)')"
    info "full output also in $log (job artifact); dependency order and parallelism ${TG_PARALLELISM:-4}"
    filters_of "$out/affected.txt"
    start=$(date +%s)
    set +e
    terragrunt "${common[@]}" --working-dir aws "${filters[@]}" -- validate -no-color 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
    set -e
    report validate "$rc" "$start"
    exit "$rc" ;;
  tflint)
    tflint_md() { printf '#### TFLint\n\n%s\n' "$1" > "$out/tflint.md"; }
    if [ ! -s "$out/affected.txt" ]; then
      info "no units in $out/affected.txt: nothing to lint"
      tflint_md ":white_check_mark: passed (no unit to lint)"
      exit 0
    fi
    log="$out/validate-tflint.log"
    info "TFLint (.tflint.hcl, AWS ruleset) on the same $(grep -c . "$out/affected.txt") unit(s), through the tflint hook of aws/root.hcl"
    info "--no-auto-init: reuses the init of the validate pass above; not blocking yet; full output in $log"
    filters_of "$out/affected.txt"
    start=$(date +%s)
    set +e
    TG_TFLINT=true terragrunt "${common[@]}" --no-auto-init --working-dir aws "${filters[@]}" \
      -- validate -no-color 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
    set -e
    if [ "$rc" -eq 0 ]; then
      info "TFLint passed in $(( $(date +%s) - start ))s"
      tflint_md ":white_check_mark: passed"
    else
      warn "TFLint failed after $(( $(date +%s) - start ))s, exit code $rc - NOT blocking yet: search $log for 'issue(s) found' (unit name in brackets)"
      tflint_md ":warning: failed (not blocking yet) - see job ${CI_JOB_URL:-}"
    fi
    exit 0 ;;
  *)
    echo "unknown mode $mode" >&2; exit 2 ;;
esac
