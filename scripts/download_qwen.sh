#!/usr/bin/env bash
# Download the configured gguf model (split or single-file) into ./models.
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require_env_file

MODEL=$(env_var MODEL_NAME)
REPO=$(env_var HF_REPO)
SUBDIR=$(env_var HF_SUBDIR)

if [ -z "$MODEL" ] || [ -z "$REPO" ]; then
    echo "Error: MODEL_NAME and HF_REPO must be set in .env" >&2
    exit 1
fi

fetch_file() {
    local shard="$1"
    local remote="hf://$REPO"
    if [ -n "$SUBDIR" ]; then
        remote="$remote/$SUBDIR"
    fi
    echo "  fetching $shard"
    hf download "$remote/$shard" --local-dir models
    # --local-dir replicates the repo layout, but run.sh expects all shards
    # directly in ./models, so flatten anything downloaded from HF_SUBDIR.
    if [ -n "$SUBDIR" ] && [ -f "models/$SUBDIR/$shard" ]; then
        mv "models/$SUBDIR/$shard" "models/$shard"
    fi
}

echo "Downloading $MODEL from $REPO..."
mkdir -p models

COUNT=$(echo "$MODEL" | sed -n 's/.*-[0-9]\{5\}-of-\([0-9]\{5\}\)$/\1/p')
if [ -n "$COUNT" ]; then
    COUNT_NUM=$(echo "$COUNT" | sed 's/^0*//')
    [ -n "$COUNT_NUM" ] || COUNT_NUM=0
    PREFIX=$(echo "$MODEL" | sed 's/-[0-9]\{5\}-of-[0-9]\{5\}$//')
    FIRST=$(printf '%s-00001-of-%s.gguf' "$PREFIX" "$COUNT")
    PRESENT=$(ls models/${PREFIX}-*-of-${COUNT}.gguf 2>/dev/null | wc -l || true)
    if [ -f "models/$FIRST" ] && [ "$PRESENT" -eq "$COUNT_NUM" ]; then
        echo "Model already exists at models/$FIRST (all $COUNT_NUM shards present)"
    else
        for i in $(seq 1 "$COUNT_NUM"); do
            SHARD=$(printf '%s-%05d-of-%05d.gguf' "$PREFIX" "$i" "$COUNT_NUM")
            fetch_file "$SHARD"
        done
        if [ -n "$SUBDIR" ]; then rmdir "models/$SUBDIR" 2>/dev/null || true; fi
        echo "Download complete: models/$FIRST (and remaining shards)"
    fi
else
    if [ -f "models/$MODEL.gguf" ]; then
        echo "Model already exists at models/$MODEL.gguf"
    else
        fetch_file "$MODEL.gguf"
        if [ -n "$SUBDIR" ]; then rmdir "models/$SUBDIR" 2>/dev/null || true; fi
        echo "Download complete: models/$MODEL.gguf"
    fi
fi
