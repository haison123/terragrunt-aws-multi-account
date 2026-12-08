#!/bin/sh
# First lines of every job log: what the job does (JOB_DESCRIPTION, set per job
# in .gitlab-ci.yml) and the context needed to debug it. POSIX sh: runs on the
# terraform, alpine, python and checkov images. Sourced by ci/setup.sh, or run
# as the before_script of jobs that do not need the tools.
. ci/log.sh
info "job ${CI_JOB_NAME:-?} (stage ${CI_JOB_STAGE:-?}): ${JOB_DESCRIPTION:-no description}"
info "pipeline ${CI_PIPELINE_ID:-?} source=${CI_PIPELINE_SOURCE:-?} ref=${CI_COMMIT_REF_NAME:-?} commit=${CI_COMMIT_SHORT_SHA:-?} by ${GITLAB_USER_LOGIN:-?}"
if [ -n "${CI_MERGE_REQUEST_IID:-}" ]; then
  info "merge request !${CI_MERGE_REQUEST_IID} ${CI_MERGE_REQUEST_SOURCE_BRANCH_NAME:-?} -> ${CI_MERGE_REQUEST_TARGET_BRANCH_NAME:-?} labels=${CI_MERGE_REQUEST_LABELS:-none}"
fi
if [ -n "${SCHEDULE_TASK:-}" ]; then
  info "schedule task ${SCHEDULE_TASK}"
fi
info "runner ${CI_RUNNER_DESCRIPTION:-?} (id ${CI_RUNNER_ID:-?}, tags ${CI_RUNNER_TAGS:-?}), image ${CI_JOB_IMAGE:-?}"
