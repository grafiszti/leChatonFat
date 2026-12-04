# shellcheck shell=bash
# Shared helpers for the Makefile scripts. Source this file, do not execute it.

# Always operate from the repository root.
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Read the first uncommented value for KEY from .env, stripping surrounding
# quotes and trailing whitespace.
env_var() {
    local key="$1" val
    val=$(grep -E "^[[:space:]]*${key}[[:space:]]*=" .env \
        | head -n 1 \
        | sed 's/^[^=]*=[[:space:]]*//' \
        | sed 's/[[:space:]]*$//' \
        || true)
    val="${val#\"}"
    val="${val%\"}"
    val="${val#\'}"
    val="${val%\'}"
    printf '%s\n' "$val"
}

require_env_file() {
    if [ ! -f .env ]; then
        echo "Error: .env not found. Run 'make copy_env' first." >&2
        exit 1
    fi
}
