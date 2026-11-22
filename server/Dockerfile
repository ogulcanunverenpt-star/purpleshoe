FROM node:26-trixie-slim AS builder

WORKDIR /app
RUN apt-get update \
    && apt-get install -y --no-install-recommends python3 make g++ \
    && rm -rf /var/lib/apt/lists/*
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

FROM node:26-trixie-slim

WORKDIR /app
COPY --from=builder --chown=node:node /app/node_modules ./node_modules
RUN node -e "require('sqlite3'); require('bcrypt')"
COPY --chown=node:node package.json cluster.js server.js game_server_launch.js game_web_proxy.js matrix_handoff_store.js ./
COPY --chown=node:node public ./public
COPY --chown=node:node views ./views
COPY --chown=node:node web-client ./web-client
COPY --chown=node:node purpleshoelinux/voip-3d.pck ./purpleshoelinux/voip-3d.pck
COPY --chown=node:node --chmod=755 purpleshoelinux/voip-3d.x86_64 ./purpleshoelinux/voip-3d.x86_64
COPY --chown=node:node purpleshoelinux/*.so ./purpleshoelinux/
RUN mkdir -p /app/uploads && chown node:node /app/uploads

USER node
ENV NODE_ENV=production
CMD ["node", "cluster.js"]
