#!/bin/bash
set -e

# Environment variables are provided by Docker Compose (env_file: .env).

# Validate model file exists. Split GGUFs are named
# "...-NNNNN-of-MMMMM.gguf"; passing the first shard to llama.cpp makes it load
# the remaining shards automatically from the same directory.
MODEL_PATH="/models/${MODEL_NAME}.gguf"
if [ ! -f "$MODEL_PATH" ]; then
    echo "Error: Model file not found at $MODEL_PATH" >&2
    echo "Available models in /models/:" >&2
    ls -1 /models/ 2>/dev/null || echo "No models found"
    exit 1
fi

SHARD_COUNT=1
if [[ "${MODEL_NAME}" =~ -([0-9]{5})-of-([0-9]{5})$ ]]; then
    FIRST_INDEX=$((10#${BASH_REMATCH[1]}))
    SHARD_COUNT=$((10#${BASH_REMATCH[2]}))
    SHARD_PREFIX="${MODEL_NAME%-${BASH_REMATCH[1]}-of-${BASH_REMATCH[2]}}"
    MISSING_SHARDS=()
    for ((i = FIRST_INDEX; i <= SHARD_COUNT; i++)); do
        printf -v SHARD_NAME '%s-%05d-of-%05d.gguf' "${SHARD_PREFIX}" "$i" "$SHARD_COUNT"
        if [ ! -f "/models/${SHARD_NAME}" ]; then
            MISSING_SHARDS+=("${SHARD_NAME}")
        fi
    done
    if [ ${#MISSING_SHARDS[@]} -gt 0 ]; then
        echo "Error: Split GGUF is incomplete; missing shard(s):" >&2
        printf '  %s\n' "${MISSING_SHARDS[@]}" >&2
        exit 1
    fi
fi

# Build server command from env vars
SERVER_CMD=(
    /app/llama-server
    -m "${MODEL_PATH}"
    --host "${HOST}"
    --port "${PORT_INTERNAL}"
    --ctx-size "${CTX_SIZE}"
    --flash-attn "${FLASH_ATTN}"
    --batch-size "${BATCH_SIZE}"
    --cache-type-k "${CACHE_TYPE_K}"
    --cache-type-v "${CACHE_TYPE_V}"
    --parallel "${PARALLEL}"
    --cache-ram "${CACHE_RAM}"
    --threads "${THREADS}"
)

# Expose the friendly alias via /v1/models and opencode.json.
if [[ -n "${MODEL_NAME_ALIAS}" ]]; then
    SERVER_CMD+=(--alias "${MODEL_NAME_ALIAS}")
fi

if [[ "${NO_MMAP}" == "true" ]]; then
    SERVER_CMD+=(--load-mode none)
fi

# Qwen4 runtime tuning: TENSOR_OVERRIDE is an optional -ot pattern=type list.
# Leave it empty for Qwen4: the Engram tensor is lazy-read automatically, and
# any override would disable the --fit pass below.
if [[ -n "${LAZY_MODE}" ]]; then
    SERVER_CMD+=(--lazy-mode "${LAZY_MODE}")
fi
if [[ -n "${TENSOR_OVERRIDE}" ]]; then
    SERVER_CMD+=(-ot "${TENSOR_OVERRIDE}")
fi

# GPU offload / multi-GPU split
GPU_LAYERS_EFFECTIVE="${GPU_LAYERS:-auto}"
if [[ "${FORCE_CPU}" == "on" ]]; then
    SERVER_CMD+=(--n-gpu-layers 0)
else
    SERVER_CMD+=(--n-gpu-layers "${GPU_LAYERS_EFFECTIVE}")
    if [[ -n "${SPLIT_MODE}" ]]; then
        SERVER_CMD+=(--split-mode "${SPLIT_MODE}")
    fi
    if [[ -n "${TENSOR_SPLIT}" ]]; then
        SERVER_CMD+=(--tensor-split "${TENSOR_SPLIT}")
    fi
    if [[ -n "${MAIN_GPU}" ]]; then
        SERVER_CMD+=(--main-gpu "${MAIN_GPU}")
    fi
fi

# Memory fit. With FIT=on, llama.cpp can only adjust arguments that were not
# set explicitly: leave GPU_LAYERS=auto and TENSOR_SPLIT empty to let --fit
# choose both the offload and the multi-GPU split from available device memory.
if [[ "${FORCE_CPU}" == "on" ]]; then
    FIT_EFFECTIVE=off
    SERVER_CMD+=(--fit off)
elif [[ -n "${TENSOR_OVERRIDE}" ]]; then
    # llama.cpp aborts the memory-fit pass when tensor buffer overrides are set,
    # so disable fit explicitly and let the user control GPU offload.
    FIT_EFFECTIVE=off
    SERVER_CMD+=(--fit off)
    echo "Warning: TENSOR_OVERRIDE is set, so --fit is disabled. Set FIT=off and tune GPU_LAYERS/TENSOR_SPLIT yourself." >&2
else
    case "${FIT:-on}" in
        off|false|0)
            FIT_EFFECTIVE=off
            SERVER_CMD+=(--fit off)
            ;;
        *)
            FIT_EFFECTIVE=on
            SERVER_CMD+=(--fit on)
            if [[ -n "${FIT_TARGET}" ]]; then
                SERVER_CMD+=(--fit-target "${FIT_TARGET}")
            fi
            if [[ -n "${FIT_CTX}" ]]; then
                SERVER_CMD+=(--fit-ctx "${FIT_CTX}")
            fi
            if [[ -n "${TENSOR_SPLIT}" ]]; then
                echo "Warning: TENSOR_SPLIT is set, so --fit will not adjust the multi-GPU split." >&2
            fi
            if [[ "${GPU_LAYERS_EFFECTIVE}" != "auto" ]]; then
                echo "Warning: GPU_LAYERS=${GPU_LAYERS_EFFECTIVE}, so --fit will not adjust GPU offload." >&2
            fi
            if [[ "${SPLIT_MODE}" == "row" ]]; then
                echo "Warning: SPLIT_MODE=row is deprecated and --fit cannot adjust its split." >&2
            fi
            if [[ "${SPLIT_MODE}" == "tensor" ]]; then
                echo "Warning: SPLIT_MODE=tensor is experimental, requires f16 KV cache and FIT=off." >&2
            fi
            ;;
    esac
fi

if [[ -n "${UBATCH_SIZE}" ]]; then
    SERVER_CMD+=(--ubatch-size "${UBATCH_SIZE}")
fi

if [[ -n "${CTX_CHECKPOINTS}" ]]; then
    SERVER_CMD+=(--ctx-checkpoints "${CTX_CHECKPOINTS}")
fi

if [[ -n "${POLL_BATCH}" ]]; then
    SERVER_CMD+=(--poll-batch "${POLL_BATCH}")
fi

# Sampling parameters
if [[ -n "${TEMP}" ]]; then
    SERVER_CMD+=(--temp "${TEMP}")
fi
if [[ -n "${TOP_P}" ]]; then
    SERVER_CMD+=(--top-p "${TOP_P}")
fi
if [[ -n "${TOP_K}" ]]; then
    SERVER_CMD+=(--top-k "${TOP_K}")
fi
if [[ -n "${MIN_P}" ]]; then
    SERVER_CMD+=(--min-p "${MIN_P}")
fi

# Penalties
if [[ -n "${PRESENCE_PENALTY}" ]]; then
    SERVER_CMD+=(--presence-penalty "${PRESENCE_PENALTY}")
fi
if [[ -n "${REPEAT_PENALTY}" ]]; then
    SERVER_CMD+=(--repeat-penalty "${REPEAT_PENALTY}")
fi

# Features
case "${REASONING}" in
    on|true|1)
        SERVER_CMD+=(--reasoning on)
        ;;
    off|false|0)
        SERVER_CMD+=(--reasoning off)
        ;;
esac

# Speculative decoding (Qwen4 has an embedded MTP head in Unsloth quants).
if [[ -n "${SPEC_TYPE}" ]]; then
    SERVER_CMD+=(--spec-type "${SPEC_TYPE}")
fi
if [[ -n "${SPEC_DRAFT_N_MAX}" ]]; then
    SERVER_CMD+=(--spec-draft-n-max "${SPEC_DRAFT_N_MAX}")
fi

# Jinja templating is required for Qwen4's built-in tool-calling template, so
# enable it independently of a custom chat template (default on).
JINJA_EFFECTIVE="${JINJA:-on}"
if [[ -n "${CHAT_TEMPLATE}" && -f "${CHAT_TEMPLATE}" ]]; then
    JINJA_EFFECTIVE=on
fi
case "${JINJA_EFFECTIVE}" in
    off|false|0) ;;
    *) SERVER_CMD+=(--jinja) ;;
esac

# Optional custom chat template override.
if [[ -n "${CHAT_TEMPLATE}" && -f "${CHAT_TEMPLATE}" ]]; then
    SERVER_CMD+=(--chat-template "$(cat "${CHAT_TEMPLATE}")")
fi

# Optional extra flags for tuning experiments (space-separated).
# Example: LLAMA_EXTRA_ARGS="--n-cpu-moe 20 --threads-batch 8"
# Quoted regexes are not preserved here; use TENSOR_OVERRIDE for -ot patterns.
if [[ -n "${LLAMA_EXTRA_ARGS:-}" ]]; then
    read -r -a EXTRA_ARGS <<< "${LLAMA_EXTRA_ARGS}"
    SERVER_CMD+=("${EXTRA_ARGS[@]}")
fi

# Print startup configuration
echo "Starting llama.cpp server..."
echo "  Model:      ${MODEL_NAME}"
echo "  Alias:      ${MODEL_NAME_ALIAS:-<none>}"
echo "  Model path: ${MODEL_PATH}"
echo "  Host:       ${HOST}"
echo "  Port (internal):  ${PORT_INTERNAL}"
echo "  Port (external):  ${PORT_EXTERNAL}"
echo "  Context:    ${CTX_SIZE}"
echo "  Flash Attn: ${FLASH_ATTN}"
echo "  Threads:    ${THREADS}"
echo "  Shards:     ${SHARD_COUNT}"
echo "  Jinja:      ${JINJA_EFFECTIVE}"
if [[ -n "${LLAMA_EXTRA_ARGS:-}" ]]; then
    echo "  Extra args: ${LLAMA_EXTRA_ARGS}"
fi
if [[ -n "${LAZY_MODE}" ]]; then
    echo "  Lazy mode:  ${LAZY_MODE}"
fi
if [[ -n "${TENSOR_OVERRIDE}" ]]; then
    echo "  Tensor override: ${TENSOR_OVERRIDE}"
fi
if [[ -n "${SPEC_TYPE}" ]]; then
    echo "  Speculative: type=${SPEC_TYPE} n_max=${SPEC_DRAFT_N_MAX:-default}"
fi
if [[ "${FORCE_CPU}" == "on" ]]; then
    echo "  Offload:    CPU only"
else
    echo "  Offload:    GPU layers=${GPU_LAYERS_EFFECTIVE} split=${SPLIT_MODE:-layer} tensor-split=${TENSOR_SPLIT:-auto}"
fi
echo "  Fit:        ${FIT_EFFECTIVE}"
if [[ "${FIT_EFFECTIVE}" == "on" ]]; then
    echo "  Fit Target: ${FIT_TARGET:-default}"
    echo "  Fit Ctx:    ${FIT_CTX:-default}"
fi
echo "  Sampling:   temp=${TEMP:-1.0} top_p=${TOP_P:-1.0} top_k=${TOP_K:-0} min_p=${MIN_P:-0.0}"
echo "  Penalties:  presence=${PRESENCE_PENALTY:-0.0} repeat=${REPEAT_PENALTY:-1.0}"
echo ""

# Run the server in the background so we can pre-warm it before clients connect.
"${SERVER_CMD[@]}" &
SERVER_PID=$!

trap 'kill -TERM "$SERVER_PID" 2>/dev/null; wait "$SERVER_PID"; exit 0' TERM INT

# Wait for the HTTP server to come up.
for _ in $(seq 1 120); do
    if curl -sf "http://127.0.0.1:${PORT_INTERNAL}/health" >/dev/null 2>&1; then
        break
    fi
    sleep 2
done

# Pre-warm the GPU/CUDA kernels; otherwise the first client request pays a
# one-time multi-token prompt-processing cost (tens of seconds on a cold
# process). A single token is not enough, so use a short paragraph.
WARMUP_PROMPT='The quick brown fox jumps over the lazy dog. The quick brown fox jumps over the lazy dog. The quick brown fox jumps over the lazy dog. The quick brown fox jumps over the lazy dog.'
curl -sf "http://127.0.0.1:${PORT_INTERNAL}/completion" \
    -H 'Content-Type: application/json' \
    -d "{\"prompt\":\"${WARMUP_PROMPT}\",\"n_predict\":2,\"temperature\":0}" >/dev/null 2>&1 || true

wait "$SERVER_PID"