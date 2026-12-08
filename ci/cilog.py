"""Log helpers for the CI Python scripts: same [INFO] / [WARN] / [ERROR]
prefixes as ci/log.sh, flushed at once so they interleave with Terraform."""
import sys


def info(msg):
    print(f"[INFO] {msg}", flush=True)


def warn(msg):
    print(f"[WARN] {msg}", flush=True)


def error(msg):
    print(f"[ERROR] {msg}", file=sys.stderr, flush=True)
