FROM node:22-alpine

WORKDIR /app
COPY . ./
RUN npm ci --omit=dev

ENTRYPOINT ["node", "server.mjs"]
