#!/usr/bin/env bash
# Toolchain of this project's sandbox. Runs on every container start, so a
# rebuilt container (or a new Codespace) gets the same tools back.
#
# Claude appends to this file whenever it installs something. Every line must
# be idempotent (safe to run again):
#   apt_install cmake ninja-build          # apt packages, skipped if present
#   has_cmd uv || curl -LsSf https://astral.sh/uv/install.sh | sh
set -euo pipefail
source /usr/local/lib/sandbox/helpers.sh

# --- toolchain (added by Claude) ---
