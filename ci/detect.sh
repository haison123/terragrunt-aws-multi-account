#!/usr/bin/env bash
# Which units does this pipeline cover?
#
#   TG_UNITS set ............ exactly those (space separated, paths from the repo root)
#   merge request ........... units changed between the MR diff base and its head
#   push to the default ..... units changed by the push (before...after);
#     branch                  everything when the branch is new (before = 000...)
#   schedule / ALL_UNITS=true every unit; with UNIT_ENVS="prd" (or "dev stg")
#                             only the units of those envs (env of the account,
#                             ci/unit_path.py)
#
# "Changed" is Terragrunt's Git filter: a unit whose directory changed or that
# reads a changed file: root.hcl, common.hcl, account.hcl, region.hcl,
# _envcommon/*.hcl, a file of a local module under modules/ (Terragrunt tracks
# the files a unit reads, its module source included). Units gone from the
# head are listed apart: moved (git rename of terragrunt.hcl - the state key
# changes with the path, so the state must be moved) or deleted (planned as
# DESTROY from a worktree of the base; destroyed only by the manual apply job).
#
# Writes $CI_OUT/affected.txt, deleted.txt, moved.txt ("old -> new"), detect.env.
set -euo pipefail
out=${CI_OUT:-ci-out}
mkdir -p "$out"
cd "$(git rev-parse --show-toplevel)"
. ci/log.sh

# terragrunt find prints paths below aws/ without a filter and from the repository
# root with a Git filter: normalise both to aws/<...>. grep || true: no match is fine.
normalise() { { grep -E '^[a-z0-9]' || true; } | sed 's#^aws/##; s#^#aws/#'; }
all_units() { terragrunt find --working-dir aws 2>/dev/null | normalise; }

zero=0000000000000000000000000000000000000000
base="" head="${CI_COMMIT_SHA:-HEAD}" mode=""
if [ -n "${TG_UNITS:-}" ]; then
  mode=explicit why="TG_UNITS is set (Run pipeline)"
elif [ "${ALL_UNITS:-false}" = "true" ] || [ "${CI_PIPELINE_SOURCE:-}" = "schedule" ]; then
  mode=all why="ALL_UNITS=true or a scheduled pipeline"
elif [ -n "${CI_MERGE_REQUEST_DIFF_BASE_SHA:-}" ]; then
  mode=mr base=$CI_MERGE_REQUEST_DIFF_BASE_SHA why="merge request: its diff base -> head"
elif [ -n "${CI_COMMIT_BEFORE_SHA:-}" ] && [ "${CI_COMMIT_BEFORE_SHA}" != "$zero" ]; then
  mode=push base=$CI_COMMIT_BEFORE_SHA why="push: the commit before the push -> head"
else
  mode=all why="new branch or no previous commit"
fi
info "detection mode '$mode': $why"
case $mode in
  mr|push) info "Terragrunt Git filter [${base:0:8}...${head:0:8}]: units whose directory changed or that read a changed file (root.hcl, common.hcl, account.hcl, _envcommon, modules/, ...)" ;;
  all)     info "every unit under aws/${UNIT_ENVS:+ of the envs $UNIT_ENVS}" ;;
  explicit) info "units: $TG_UNITS" ;;
esac

case $mode in
  explicit) printf '%s\n' $TG_UNITS | sed 's#/$##' > "$out/affected.txt" ;;
  all)      all_units > "$out/affected.txt"
            if [ -n "${UNIT_ENVS:-}" ]; then
              info "UNIT_ENVS='$UNIT_ENVS': only the units of these envs (env of the account, ci/unit_path.py)"
              python3 ci/unit_path.py filter-envs "$UNIT_ENVS" < "$out/affected.txt" > "$out/affected.tmp"
              mv "$out/affected.tmp" "$out/affected.txt"
            fi ;;
  *)        terragrunt find --working-dir aws --filter "[$base...$head]" 2>/dev/null \
              | normalise > "$out/affected.txt" ;;
esac
sort -u -o "$out/affected.txt" "$out/affected.txt"


: > "$out/deleted.txt"
: > "$out/moved.txt"
renames=$(mktemp)
if [ -n "$base" ]; then
  git diff -M --name-status "$base" "$head" -- 'aws/**/terragrunt.hcl' \
    | awk '$1 ~ /^R/ {sub("/terragrunt.hcl$", "", $2); sub("/terragrunt.hcl$", "", $3); print $2, $3}' > "$renames"
  info "files changed by the ${mode}: $(git diff --name-only "$base" "$head" | wc -l | tr -d ' ') ($(git diff --name-only "$base" "$head" -- aws | wc -l | tr -d ' ') under aws/)"
fi
if [ -n "$base" ]; then
  git diff --name-only --diff-filter=D "$base" "$head" -- 'aws/**/terragrunt.hcl' \
    | sed 's#/terragrunt.hcl$##' | sort -u > "$out/deleted.txt"
fi

# A path without terragrunt.hcl at the head: an explicit unit that does not
# exist is an error; a unit the Git filter found but the head deleted is moved
# to deleted.txt.
kept=$(mktemp)
while read -r u; do
  [ -n "$u" ] || continue
  if [ -f "$u/terragrunt.hcl" ]; then
    echo "$u" >> "$kept"
  elif [ "$mode" = explicit ]; then
    echo "ERROR: $u is not a unit" >&2
    exit 1
  elif new=$(awk -v u="$u" '$1 == u {print $2}' "$renames") && [ -n "$new" ]; then
    echo "$u -> $new" >> "$out/moved.txt"
  else
    echo "$u" >> "$out/deleted.txt"
  fi
done < "$out/affected.txt"
mv "$kept" "$out/affected.txt"
# a renamed unit is moved, not deleted. awk, not `grep -vxF -f`: busybox grep
# (alpine images) prints nothing for an empty pattern file, which would empty
# deleted.txt in every MR that renames nothing.
awk -v r="$renames" 'FILENAME == r {mv[$1] = 1; next} !($0 in mv)' "$renames" "$out/deleted.txt" > "$out/deleted.tmp"
mv "$out/deleted.tmp" "$out/deleted.txt"
sort -u -o "$out/deleted.txt" "$out/deleted.txt"
sort -u -o "$out/moved.txt" "$out/moved.txt"
rm -f "$renames"

n=$(grep -c . "$out/affected.txt" || true)
d=$(grep -c . "$out/deleted.txt" || true)
m=$(grep -c . "$out/moved.txt" || true)
{
  echo "DETECT_MODE=$mode"
  echo "DETECT_BASE=$base"
  echo "AFFECTED_COUNT=$n"
  echo "DELETED_COUNT=$d"
  echo "MOVED_COUNT=$m"
} > "$out/detect.env"

info "mode=$mode base=${base:-n/a} head=$head affected=$n deleted=$d moved=$m"
if [ "$n" -gt 0 ]; then
  info "affected units (validate / plan / lock work on these):"
  sed 's/^/  /' "$out/affected.txt"
else
  info "no affected unit: validate, lock, plan and apply have nothing to do"
fi
if [ "$m" -gt 0 ]; then
  warn "moved units (state key changes with the path: move the state - docs/ci.md):"
  sed 's/^/  /' "$out/moved.txt"
fi
if [ "$d" -gt 0 ]; then
  warn "deleted units (planned as DESTROY in a worktree of the base; destroyed by the manual apply job - docs/ci.md):"
  sed 's/^/  /' "$out/deleted.txt"
fi
info "written: $out/affected.txt, moved.txt, deleted.txt, detect.env (artifacts of this job)"
