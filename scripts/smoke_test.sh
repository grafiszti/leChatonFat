#!/usr/bin/env bash
# Send a sample chat completion request to the running llama.cpp server.
set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require_env_file

MODEL=$(env_var MODEL_NAME_ALIAS)
if [ -z "$MODEL" ]; then
    MODEL=$(env_var MODEL_NAME)
fi
PORT=$(env_var PORT_EXTERNAL)
PORT=${PORT:-8001}

echo "Using model: $MODEL on port $PORT"
curl -fsS "http://localhost:$PORT/v1/chat/completions" \
    -H "Content-Type: application/json" \
    -d '{"model":"'"$MODEL"'", "messages":[{"role":"user","content":"Write hello world in Python"}]}'
