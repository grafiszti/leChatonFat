#!/usr/bin/env bash
# Check that the llama.cpp health endpoint responds successfully.
set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require_env_file

PORT=$(env_var PORT_EXTERNAL)
curl -fsS "http://localhost:${PORT:-8001}/health"
