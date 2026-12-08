#!/bin/sh
# Sourced by every CI job running on CI_IMAGE (before_script): job banner,
# tools pinned by version + sha256, then the AWS identity the job will use.
# CI_IMAGE (ci/image/) already holds every tool: each install below only runs
# when a tool is missing or at another version (e.g. a job on the plain
# terraform image).
set -eu

. ci/banner.sh

missing=""
for c in bash jq curl git python3 unzip; do command -v $c >/dev/null 2>&1 || missing="$missing $c"; done
python3 -c "import boto3" >/dev/null 2>&1 || missing="$missing py3-boto3"
if [ -n "$missing" ]; then
  info "installing packages:$missing (not in the image)"
  apk add --no-cache -q $missing >/dev/null
fi

install_bin() { # $1 url, $2 sha256, $3 destination
  curl -fsSL -o /tmp/dl "$1"
  echo "$2  /tmp/dl" | sha256sum -c - >/dev/null
  mv /tmp/dl "$3"
  chmod +x "$3"
}

if ! command -v terragrunt >/dev/null 2>&1 || ! terragrunt --version 2>/dev/null | grep -q "v${TG_VERSION}"; then
  info "downloading terragrunt v${TG_VERSION} (sha256 checked)"
  install_bin "https://github.com/gruntwork-io/terragrunt/releases/download/v${TG_VERSION}/terragrunt_linux_amd64" \
    "${TG_SHA256}" /usr/local/bin/terragrunt
fi

if [ "${TFLINT_PASS:-false}" = "true" ] && ! tflint --version 2>/dev/null | grep -q "${TFLINT_VERSION}"; then
  info "downloading tflint v${TFLINT_VERSION} (sha256 checked)"
  curl -fsSL -o /tmp/tflint.zip "https://github.com/terraform-linters/tflint/releases/download/v${TFLINT_VERSION}/tflint_linux_amd64.zip"
  echo "${TFLINT_SHA256}  /tmp/tflint.zip" | sha256sum -c - >/dev/null
  unzip -o -q /tmp/tflint.zip -d /usr/local/bin
fi

info "$(terraform version | head -1)"
info "$(terragrunt --version)"
if [ "${TFLINT_PASS:-false}" = "true" ]; then info "$(tflint --version | head -1)"; fi

# AWS access: no long-lived keys and no runner instance role. A job that
# touches AWS declares `id_tokens: GITLAB_OIDC_TOKEN` (.gitlab-ci.yml); the
# token goes to a file, and Terragrunt's auth provider (ci/aws_auth.py) turns
# it into credentials of each unit's own account: plan role, or apply role
# with TG_IAC_ROLE=apply. The role trust policies decide which jobs may assume
# what (docs/ci.md, "Credentials").
export AWS_EC2_METADATA_DISABLED=true
unset AWS_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN 2>/dev/null || true
if [ -n "${GITLAB_OIDC_TOKEN:-}" ]; then
  GITLAB_OIDC_TOKEN_FILE="${CI_BUILDS_DIR:-/tmp}/.gitlab-oidc-token-${CI_JOB_ID:-local}"
  (umask 077 && printf '%s' "$GITLAB_OIDC_TOKEN" > "$GITLAB_OIDC_TOKEN_FILE")
  export GITLAB_OIDC_TOKEN_FILE
  export TG_AUTH_PROVIDER_CMD="${CI_PROJECT_DIR:-$PWD}/ci/aws_auth.py"
  export TG_IAC_ROLE="${TG_IAC_ROLE:-plan}"
  info "AWS: GitLab OIDC -> role '${TG_IAC_ROLE}' of each unit's own account (auth provider ci/aws_auth.py)"
  # Where the states are and which role reads them: the first things to check
  # on an AccessDenied or a "no state" plan.
  python3 - <<'PY'
import sys
sys.path.insert(0, "ci")
import state_backend as sb
created, skeleton = sb.accounts()
for b in created:
    print(f"[INFO]   {b['account_dir']}: state s3://{b['bucket']} ({b['region']}), role {sb.role_arn(b)}")
if skeleton:
    print(f"[INFO]   not created yet (no account_id): {', '.join(b['account_name'] for b in skeleton)}")
PY
else
  info "AWS: no ID token in this job (no AWS access)"
fi
info "parallelism ${TG_PARALLELISM:-4}, provider cache ${TG_PROVIDER_CACHE_DIR:-none}"
