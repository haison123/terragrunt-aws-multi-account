# CI image of the pipeline (docs/ci.md, "Pinned tools"): Terraform, Terragrunt,
# TFLint with the AWS ruleset of .tflint.hcl, and what ci/*.sh|py need.
# Built and pushed by ci/image/build.sh; every version comes from .gitlab-ci.yml.
ARG TF_VERSION=1.15.6
FROM hashicorp/terraform:${TF_VERSION}

ARG TG_VERSION
ARG TG_SHA256
ARG TFLINT_VERSION
ARG TFLINT_SHA256

RUN apk add --no-cache bash jq curl git python3 py3-boto3 unzip \
 && curl -fsSL -o /usr/local/bin/terragrunt \
      "https://github.com/gruntwork-io/terragrunt/releases/download/v${TG_VERSION}/terragrunt_linux_amd64" \
 && echo "${TG_SHA256}  /usr/local/bin/terragrunt" | sha256sum -c - \
 && chmod +x /usr/local/bin/terragrunt \
 && curl -fsSL -o /tmp/tflint.zip \
      "https://github.com/terraform-linters/tflint/releases/download/v${TFLINT_VERSION}/tflint_linux_amd64.zip" \
 && echo "${TFLINT_SHA256}  /tmp/tflint.zip" | sha256sum -c - \
 && unzip -o -q /tmp/tflint.zip -d /usr/local/bin \
 && rm /tmp/tflint.zip

# TFLint plugins of .tflint.hcl, so the tflint hook does not download them per unit.
COPY .tflint.hcl /tmp/tflint/.tflint.hcl
RUN cd /tmp/tflint && tflint --init --config .tflint.hcl && rm -rf /tmp/tflint

RUN terraform version && terragrunt --version && tflint --version

ENTRYPOINT [""]
