"""Where a unit's state lives and how the CI scripts reach it, read from the HCL
files (single source of truth), by the same rules as aws/root.hcl:

    bucket  <state_bucket_prefix>-<account_name>     in the unit's own account
    region  account.hcl state_region, else common.hcl default_region
    key     <unit path below aws/>/terraform.tfstate
    role    arn:aws:iam::<account_id>:role/<common.hcl iac_roles[plan|apply]>

    import state_backend as sb
    b = sb.backend_of("aws/aws-app-dev-01/ap-southeast-1/vpc/vpc")
    sb.state_key(unit)              # aws-app-dev-01/ap-southeast-1/vpc/vpc/terraform.tfstate
    sb.role_arn(b, "plan")
    sb.s3_client(b)                 # boto3 S3 client in that account, as the job's role
    sb.accounts()                   # every account folder that has an account_id

Credentials: in CI the job's GitLab ID token (GITLAB_OIDC_TOKEN_FILE, written
by ci/setup.sh) -> AssumeRoleWithWebIdentity into the account's role, the role
being TG_IAC_ROLE (plan unless the job says apply). Elsewhere: AssumeRole from
the caller's own session.
"""
import glob
import os
import re

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COMMON = os.path.join(REPO, "aws", "common.hcl")


def hcl_string(text, name):
    """A string attribute `name = "value"` of an HCL file (comments ignored), None if unset."""
    m = re.search(rf'^\s*{name}\s*=\s*"([^"]*)"', text, re.M)
    return m.group(1) if m else None


def hcl_map(text, name):
    """A flat map of strings `name = { k = "v" ... }`, {} if unset."""
    m = re.search(rf'^\s*{name}\s*=\s*\{{(.*?)^\s*\}}', text, re.M | re.S)
    return dict(re.findall(r'^\s*(\w+)\s*=\s*"([^"]+)"', m.group(1), re.M)) if m else {}


def _required(value, name, where):
    if not value:
        raise SystemExit(f"{name} not found in {where}")
    return value


_common = open(COMMON).read()
PREFIX = _required(hcl_string(_common, "state_bucket_prefix"), "state_bucket_prefix", COMMON)
DEFAULT_REGION = _required(hcl_string(_common, "default_region"), "default_region", COMMON)
ROLES = _required(hcl_map(_common, "iac_roles"), "iac_roles", COMMON)


def backend_of(unit, repo=REPO):
    """{"account_dir", "account_name", "account_id", "bucket", "region"} of a unit path (aws/...)."""
    import unit_path  # ci/: the account folder of a unit
    owner = unit_path.owner_dir(unit)
    path = os.path.join(repo, owner, "account.hcl")
    if not os.path.exists(path):
        raise SystemExit(f"{path} not found: {unit} is not below an account folder")
    text = open(path).read()
    name = hcl_string(text, "account_name") or os.path.basename(owner)
    return {
        "account_dir": owner,
        "account_name": name,
        "account_id": hcl_string(text, "account_id") or "",
        "bucket": f"{PREFIX}-{name}",
        "region": hcl_string(text, "state_region") or DEFAULT_REGION,
    }


def state_key(unit):
    return f"{unit.strip('/')[len('aws/'):]}/terraform.tfstate"


def accounts(repo=REPO):
    """backend_of() of every account folder, split into (created, skeleton): skeleton = no account_id yet."""
    created, skeleton = [], []
    for f in sorted(glob.glob(os.path.join(repo, "aws", "*", "account.hcl"))):
        b = backend_of(os.path.relpath(os.path.dirname(f), repo) + "/x", repo)
        (created if b["account_id"] else skeleton).append(b)
    return created, skeleton


def mode(env=os.environ):
    m = env.get("TG_IAC_ROLE", "plan")
    if m not in ROLES:
        raise SystemExit(f"TG_IAC_ROLE={m}: must be one of {', '.join(ROLES)} (common.hcl iac_roles)")
    return m


def role_arn(backend, role=None):
    if not backend["account_id"]:
        raise SystemExit(f"account {backend['account_name']} has no account_id yet ({backend['account_dir']}/account.hcl)")
    return f"arn:aws:iam::{backend['account_id']}:role/{ROLES[role or mode()]}"


_sessions = {}


def session(backend, role=None):
    """boto3 Session in the backend's account, as its plan / apply role (cached per role ARN)."""
    import boto3
    arn = role_arn(backend, role)
    if arn not in _sessions:
        sts = boto3.client("sts", region_name=backend["region"])
        name = f"gitlab-{os.environ['CI_JOB_ID']}" if os.environ.get("CI_JOB_ID") else "terragrunt-ci-local"
        token_file = os.environ.get("GITLAB_OIDC_TOKEN_FILE")
        if token_file:
            c = sts.assume_role_with_web_identity(RoleArn=arn, RoleSessionName=name,
                                                  WebIdentityToken=open(token_file).read().strip())["Credentials"]
        else:
            c = sts.assume_role(RoleArn=arn, RoleSessionName=name)["Credentials"]
        _sessions[arn] = boto3.Session(aws_access_key_id=c["AccessKeyId"],
                                       aws_secret_access_key=c["SecretAccessKey"],
                                       aws_session_token=c["SessionToken"])
    return _sessions[arn]


def s3_client(backend, role=None):
    return session(backend, role).client("s3", region_name=backend["region"])
