#!/bin/bash
# Generate opencode.json from opencode.json.template using variables in .env

set -euo pipefail

# Always operate from the repository root.
cd "$(dirname "$0")/.."

# ---------------------------------------------------------------------------
# Helper: extract an unquoted, unspaced value from .env
#   • skips comment lines (leading #)
#   • returns the LAST matching uncommented line
#   • strips surrounding double-quotes / single-quotes
#   • trims leading/trailing whitespace
# ---------------------------------------------------------------------------
env_var() {
    local key="$1"
    local val

    # grep only uncommented lines, take the last match, cut value after =
    val=$(grep -E "^[[:space:]]*${key}[[:space:]]*=" ".env" \
        | tail -n 1 \
        | sed 's/^[^=]*=[[:space:]]*//' \
        | sed 's/[[:space:]]*$//' || true)

    # strip surrounding quotes (both single and double)
    val="${val#\"}"
    val="${val%\"}"
    val="${val#\'}"
    val="${val%\'}"

    echo "$val"
}

# ---------------------------------------------------------------------------
# Validate .env exists
# ---------------------------------------------------------------------------
if [ ! -f .env ]; then
    echo "Error: .env file not found" >&2
    exit 1
fi

# ---------------------------------------------------------------------------
# Validate template exists
# ---------------------------------------------------------------------------
if [ ! -f templates/opencode.json.template ]; then
    echo "Error: templates/opencode.json.template not found" >&2
    exit 1
fi

# ---------------------------------------------------------------------------
# Extract and validate required variables
# ---------------------------------------------------------------------------
MODEL_NAME=$(env_var "MODEL_NAME")
MODEL_NAME_ALIAS=$(env_var "MODEL_NAME_ALIAS")
CTX_SIZE=$(env_var "CTX_SIZE")
MODEL_OUTPUT_TOKENS=$(env_var "MODEL_OUTPUT_TOKENS")
PORT=$(env_var "PORT_EXTERNAL")
SEARXNG_SECRET=$(env_var "SEARXNG_SECRET")
MCP_HOST=$(env_var "MCP_HOST")
MCP_FETCH_PORT=$(env_var "MCP_FETCH_PORT")
MCP_SEARXNG_PORT=$(env_var "MCP_SEARXNG_PORT")
MCP_BROWSER_PORT=$(env_var "MCP_BROWSER_PORT")
COMPACTION_AUTO=$(env_var "COMPACTION_AUTO")
COMPACTION_PRUNE=$(env_var "COMPACTION_PRUNE")
COMPACTION_RESERVED=$(env_var "COMPACTION_RESERVED")
COMPACTION_PRESERVE_RECENT_TOKENS=$(env_var "COMPACTION_PRESERVE_RECENT_TOKENS")
COMPACTION_TAIL_TURNS=$(env_var "COMPACTION_TAIL_TURNS")
TOOL_OUTPUT_MAX_LINES=$(env_var "TOOL_OUTPUT_MAX_LINES")
TOOL_OUTPUT_MAX_BYTES=$(env_var "TOOL_OUTPUT_MAX_BYTES")

if [ -z "$MODEL_NAME" ]; then
    echo "Error: MODEL_NAME not set in .env" >&2
    exit 1
fi

if [ -z "$MODEL_NAME_ALIAS" ]; then
    echo "Error: MODEL_NAME_ALIAS not set in .env" >&2
    exit 1
fi

if [ -z "$PORT" ]; then
    echo "Error: PORT_EXTERNAL not set in .env" >&2
    exit 1
fi

: "${CTX_SIZE:=98304}"
: "${MODEL_OUTPUT_TOKENS:=16384}"
: "${COMPACTION_AUTO:=true}"
: "${COMPACTION_PRUNE:=true}"
: "${COMPACTION_RESERVED:=16384}"
: "${COMPACTION_PRESERVE_RECENT_TOKENS:=16000}"
: "${COMPACTION_TAIL_TURNS:=15}"
: "${TOOL_OUTPUT_MAX_LINES:=200}"
: "${TOOL_OUTPUT_MAX_BYTES:=8192}"

if ! [[ "$CTX_SIZE" =~ ^[0-9]+$ ]]; then
    echo "Error: CTX_SIZE must be a positive integer (got '$CTX_SIZE')" >&2
    exit 1
fi
if ! [[ "$MODEL_OUTPUT_TOKENS" =~ ^[0-9]+$ ]]; then
    echo "Error: MODEL_OUTPUT_TOKENS must be a positive integer (got '$MODEL_OUTPUT_TOKENS')" >&2
    exit 1
fi
if [ "$MODEL_OUTPUT_TOKENS" -ge "$CTX_SIZE" ]; then
    echo "Error: MODEL_OUTPUT_TOKENS ($MODEL_OUTPUT_TOKENS) must be smaller than CTX_SIZE ($CTX_SIZE)" >&2
    exit 1
fi

for bool_name in COMPACTION_AUTO COMPACTION_PRUNE; do
    bool_val="${!bool_name}"
    case "$bool_val" in
        true|false) ;;
        *)
            echo "Error: ${bool_name} must be true or false (got '$bool_val')" >&2
            exit 1
            ;;
    esac
done

for int_name in COMPACTION_RESERVED COMPACTION_PRESERVE_RECENT_TOKENS COMPACTION_TAIL_TURNS TOOL_OUTPUT_MAX_LINES TOOL_OUTPUT_MAX_BYTES; do
    int_val="${!int_name}"
    if ! [[ "$int_val" =~ ^[0-9]+$ ]]; then
        echo "Error: ${int_name} must be a non-negative integer (got '$int_val')" >&2
        exit 1
    fi
done

if [ "$COMPACTION_RESERVED" -ge "$CTX_SIZE" ]; then
    echo "Error: COMPACTION_RESERVED ($COMPACTION_RESERVED) must be smaller than CTX_SIZE ($CTX_SIZE)" >&2
    exit 1
fi
if [ "$COMPACTION_PRESERVE_RECENT_TOKENS" -ge "$CTX_SIZE" ]; then
    echo "Error: COMPACTION_PRESERVE_RECENT_TOKENS ($COMPACTION_PRESERVE_RECENT_TOKENS) must be smaller than CTX_SIZE ($CTX_SIZE)" >&2
    exit 1
fi
if [ $((COMPACTION_RESERVED + COMPACTION_PRESERVE_RECENT_TOKENS)) -ge "$CTX_SIZE" ]; then
    echo "Error: COMPACTION_RESERVED + COMPACTION_PRESERVE_RECENT_TOKENS must be smaller than CTX_SIZE ($CTX_SIZE)" >&2
    exit 1
fi

: "${MCP_HOST:=localhost}"
: "${MCP_FETCH_PORT:=8083}"
: "${MCP_SEARXNG_PORT:=8082}"
: "${MCP_BROWSER_PORT:=8084}"

# ---------------------------------------------------------------------------
# Escape for sed (handle /, \, & in values)
# ---------------------------------------------------------------------------
sed_escape() {
    local val="$1"
    # escape \, /, and & for sed
    val="${val//\\/\\\\}"
    val="${val//\//\\/}"
    val="${val//&/\\&}"
    echo "$val"
}

MODEL_NAME_ESC=$(sed_escape "$MODEL_NAME")
MODEL_NAME_ALIAS_ESC=$(sed_escape "$MODEL_NAME_ALIAS")
CTX_SIZE_ESC=$(sed_escape "$CTX_SIZE")
MODEL_OUTPUT_TOKENS_ESC=$(sed_escape "$MODEL_OUTPUT_TOKENS")
PORT_ESC=$(sed_escape "$PORT")
SEARXNG_SECRET_ESC=$(sed_escape "$SEARXNG_SECRET")
MCP_HOST_ESC=$(sed_escape "$MCP_HOST")
MCP_FETCH_PORT_ESC=$(sed_escape "$MCP_FETCH_PORT")
MCP_SEARXNG_PORT_ESC=$(sed_escape "$MCP_SEARXNG_PORT")
MCP_BROWSER_PORT_ESC=$(sed_escape "$MCP_BROWSER_PORT")
COMPACTION_AUTO_ESC=$(sed_escape "$COMPACTION_AUTO")
COMPACTION_PRUNE_ESC=$(sed_escape "$COMPACTION_PRUNE")
COMPACTION_RESERVED_ESC=$(sed_escape "$COMPACTION_RESERVED")
COMPACTION_PRESERVE_RECENT_TOKENS_ESC=$(sed_escape "$COMPACTION_PRESERVE_RECENT_TOKENS")
COMPACTION_TAIL_TURNS_ESC=$(sed_escape "$COMPACTION_TAIL_TURNS")
TOOL_OUTPUT_MAX_LINES_ESC=$(sed_escape "$TOOL_OUTPUT_MAX_LINES")
TOOL_OUTPUT_MAX_BYTES_ESC=$(sed_escape "$TOOL_OUTPUT_MAX_BYTES")

# ---------------------------------------------------------------------------
# Generate opencode.json
# ---------------------------------------------------------------------------
sed -e "s/{{MODEL_NAME}}/${MODEL_NAME_ESC}/g" \
    -e "s/{{MODEL_NAME_ALIAS}}/${MODEL_NAME_ALIAS_ESC}/g" \
    -e "s/{{CTX_SIZE}}/${CTX_SIZE_ESC}/g" \
    -e "s/{{MODEL_OUTPUT_TOKENS}}/${MODEL_OUTPUT_TOKENS_ESC}/g" \
    -e "s/{{PORT_EXTERNAL}}/${PORT_ESC}/g" \
    -e "s/{{SEARXNG_SECRET}}/${SEARXNG_SECRET_ESC}/g" \
    -e "s/{{MCP_HOST}}/${MCP_HOST_ESC}/g" \
    -e "s/{{MCP_FETCH_PORT}}/${MCP_FETCH_PORT_ESC}/g" \
    -e "s/{{MCP_SEARXNG_PORT}}/${MCP_SEARXNG_PORT_ESC}/g" \
    -e "s/{{MCP_BROWSER_PORT}}/${MCP_BROWSER_PORT_ESC}/g" \
    -e "s/{{COMPACTION_AUTO}}/${COMPACTION_AUTO_ESC}/g" \
    -e "s/{{COMPACTION_PRUNE}}/${COMPACTION_PRUNE_ESC}/g" \
    -e "s/{{COMPACTION_RESERVED}}/${COMPACTION_RESERVED_ESC}/g" \
    -e "s/{{COMPACTION_PRESERVE_RECENT_TOKENS}}/${COMPACTION_PRESERVE_RECENT_TOKENS_ESC}/g" \
    -e "s/{{COMPACTION_TAIL_TURNS}}/${COMPACTION_TAIL_TURNS_ESC}/g" \
    -e "s/{{TOOL_OUTPUT_MAX_LINES}}/${TOOL_OUTPUT_MAX_LINES_ESC}/g" \
    -e "s/{{TOOL_OUTPUT_MAX_BYTES}}/${TOOL_OUTPUT_MAX_BYTES_ESC}/g" \
    templates/opencode.json.template > opencode.json

if command -v python3 >/dev/null 2>&1; then
    python3 -m json.tool opencode.json >/dev/null
fi

echo "Successfully generated opencode.json with:"
echo "  MODEL_NAME:       $MODEL_NAME"
echo "  MODEL_NAME_ALIAS: $MODEL_NAME_ALIAS"
echo "  CTX_SIZE:         $CTX_SIZE"
echo "  OUTPUT_TOKENS:    $MODEL_OUTPUT_TOKENS"
echo "  PORT:             $PORT"
echo "  MCP_HOST:         $MCP_HOST"
echo "  MCP ports:        fetch=$MCP_FETCH_PORT searxng=$MCP_SEARXNG_PORT browser=$MCP_BROWSER_PORT"
echo "  Compaction:       auto=$COMPACTION_AUTO prune=$COMPACTION_PRUNE reserved=$COMPACTION_RESERVED keep_recent=$COMPACTION_PRESERVE_RECENT_TOKENS tail_turns=$COMPACTION_TAIL_TURNS"
echo "  Tool output:      max_lines=$TOOL_OUTPUT_MAX_LINES max_bytes=$TOOL_OUTPUT_MAX_BYTES"
if [ -n "$SEARXNG_SECRET" ]; then
    echo "  SEARXNG_SECRET:   set"
else
    echo "  SEARXNG_SECRET:   empty"
fi
