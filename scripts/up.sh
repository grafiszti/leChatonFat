#!/usr/bin/env bash
# Build and start the stack, auto-detecting GPU vs CPU runtime.
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

LLAMA_IMAGE_CPU="${LLAMA_IMAGE_CPU:-ghcr.io/ggml-org/llama.cpp:server-b12973}"
LLAMA_IMAGE_GPU="${LLAMA_IMAGE_GPU:-ghcr.io/ggml-org/llama.cpp:server-cuda-b12973}"

require_env_file

# Ensure SearXNG has a secret. Reuse an existing one, otherwise generate and
# write one into .env.
if ! grep -qE '^SEARXNG_SECRET=.+' .env; then
    SECRET=$(openssl rand -hex 32 2>/dev/null || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
    if grep -qE '^SEARXNG_SECRET=' .env; then
        sed -i.bak "s|^SEARXNG_SECRET=.*|SEARXNG_SECRET=$SECRET|" .env && rm -f .env.bak
    else
        printf '\nSEARXNG_SECRET=%s\n' "$SECRET" >> .env
    fi
    echo "Generated SEARXNG_SECRET in .env"
fi

MODEL=$(env_var MODEL_NAME)
if [ ! -f "models/$MODEL.gguf" ]; then
    echo "Warning: models/$MODEL.gguf not found — run 'make download_qwen' before starting." >&2
fi

FORCE_CPU=$(env_var FORCE_CPU)
if [ "$FORCE_CPU" = "on" ] || ! (command -v nvidia-smi > /dev/null 2>&1 && docker info 2>/dev/null | grep -q "nvidia"); then
    echo "CPU runtime"
    LLAMA_IMAGE="$LLAMA_IMAGE_CPU" docker compose -f docker-compose.yml build
    LLAMA_IMAGE="$LLAMA_IMAGE_CPU" docker compose -f docker-compose.yml up -d
else
    echo "GPU detected - using NVIDIA runtime"
    LLAMA_IMAGE="$LLAMA_IMAGE_GPU" docker compose -f docker-compose.yml -f docker-compose.override.yml build
    LLAMA_IMAGE="$LLAMA_IMAGE_GPU" docker compose -f docker-compose.yml -f docker-compose.override.yml up -d
fi
