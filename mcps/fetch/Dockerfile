FROM python:3.12-slim

RUN pip install --no-cache-dir "mcp-proxy==0.15.2" "mcp-server-fetch==2026.10.10"

ENV MCP_ALLOWED_HOST=localhost

EXPOSE 8083

CMD ["sh", "-c", "exec mcp-proxy --host 0.0.0.0 --port 8083 --stateless --allowed-host 'localhost:*' --allowed-host \"${MCP_ALLOWED_HOST:-localhost}:*\" -- mcp-server-fetch"]