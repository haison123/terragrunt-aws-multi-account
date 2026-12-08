#!/bin/sh
# Log helpers for the CI shell scripts (POSIX sh, sourced): one prefix per
# level so a job log can be searched for [INFO] / [WARN] / [ERROR].
info()  { printf '[INFO] %s\n' "$*"; }
warn()  { printf '[WARN] %s\n' "$*"; }
error() { printf '[ERROR] %s\n' "$*" >&2; }
