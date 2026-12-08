#!/usr/bin/env bash
# Build the CI image for linux/amd64 and push it to this project's registry.
#
#   docker login registry.gitlab.com                    # a token with write_registry
#   CI_REGISTRY_IMAGE=registry.gitlab.com/<group>/<project> bash ci/image/build.sh
#   ... bash ci/image/build.sh --no-push                # build only (loaded locally)
#
# Versions and the image tag come from .gitlab-ci.yml (TF_VERSION, TG_VERSION,
# TG_SHA256, TFLINT_VERSION, TFLINT_SHA256, CI_IMAGE): bump them there, bump the
# -rN suffix of CI_IMAGE for a rebuild with the same versions, then run this.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
var() { sed -n "s/^  $1: *\"\([^\"]*\)\".*/\1/p" .gitlab-ci.yml | head -1; }
for v in TF_VERSION TG_VERSION TG_SHA256 TFLINT_VERSION TFLINT_SHA256 CI_IMAGE; do
  declare "$v=$(var $v)"
  [ -n "${!v}" ] || { echo "$v not found in .gitlab-ci.yml" >&2; exit 1; }
done
: "${CI_REGISTRY_IMAGE:?set CI_REGISTRY_IMAGE to the registry path of the project, e.g. registry.gitlab.com/<group>/<project>}"
CI_IMAGE=${CI_IMAGE//\$CI_REGISTRY_IMAGE/$CI_REGISTRY_IMAGE}
mode=--push; [ "${1:-}" = "--no-push" ] && mode=--load
echo "building $CI_IMAGE (terraform $TF_VERSION, terragrunt $TG_VERSION, tflint $TFLINT_VERSION) $mode"
docker buildx build --platform linux/amd64 $mode \
  --build-arg TF_VERSION="$TF_VERSION" \
  --build-arg TG_VERSION="$TG_VERSION" --build-arg TG_SHA256="$TG_SHA256" \
  --build-arg TFLINT_VERSION="$TFLINT_VERSION" --build-arg TFLINT_SHA256="$TFLINT_SHA256" \
  --label "org.opencontainers.image.revision=$(git rev-parse --short HEAD)" \
  -f ci/image/Dockerfile -t "$CI_IMAGE" .
