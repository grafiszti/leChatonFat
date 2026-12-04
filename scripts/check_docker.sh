#!/usr/bin/env bash
# Verify that Docker and Docker Compose are installed.
set -uo pipefail

ok=1
if command -v docker > /dev/null 2>&1; then
    echo "✓ Docker is installed"
else
    echo "✗ Docker is NOT installed"
    ok=0
fi

if docker compose version > /dev/null 2>&1; then
    echo "✓ Docker Compose is installed"
else
    echo "✗ Docker Compose is NOT installed"
    ok=0
fi

exit $((1-ok))
