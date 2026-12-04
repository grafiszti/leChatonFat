#!/usr/bin/env bash
# Check that every MCP endpoint accepts an MCP initialize request on localhost.
set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require_env_file

FETCH=$(env_var MCP_FETCH_PORT)
SEARXNG=$(env_var MCP_SEARXNG_PORT)
BROWSER=$(env_var MCP_BROWSER_PORT)
FETCH=${FETCH:-8083}
SEARXNG=${SEARXNG:-8082}
BROWSER=${BROWSER:-8084}

FAILED=0
for entry in "fetch:$FETCH" "searxng-search:$SEARXNG" "browser:$BROWSER"; do
    name=${entry%%:*}
    port=${entry##*:}
    code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://localhost:$port/mcp" \
        -H 'Content-Type: application/json' \
        -H 'Accept: application/json, text/event-stream' \
        -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"validate","version":"1.0"}}}')
    if [ "$code" = "200" ]; then
        echo "✓ $name (port $port) responded"
    else
        echo "✗ $name (port $port) returned HTTP $code" >&2
        FAILED=1
    fi
done

exit $FAILED
