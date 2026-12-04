#!/usr/bin/env bash
# Create .env from the template, generating a SearXNG secret if needed.
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

if [ -f .env ]; then
    echo ".env already exists — leaving it untouched."
else
    cp templates/.env.template .env
    SECRET=$(openssl rand -hex 32 2>/dev/null || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
    sed -i.bak "s|^SEARXNG_SECRET=.*|SEARXNG_SECRET=$SECRET|" .env
    rm -f .env.bak
    echo "Created .env with a generated SEARXNG_SECRET."
fi
