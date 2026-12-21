#!/bin/bash
# Use the same manifest checks and rollback as installation. by codex on 2026.12.22
set -euo pipefail
source "$(dirname -- "$0")/install.sh"
deploy uninstall
