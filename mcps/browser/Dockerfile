FROM node:22-bookworm-slim

RUN npm install -g @playwright/mcp@0.0.86 && \
    npx playwright install --with-deps chromium

ENTRYPOINT ["npx", "@playwright/mcp", "--browser", "chromium", "--headless"]