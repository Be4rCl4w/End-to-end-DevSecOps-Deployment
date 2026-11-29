# ---- Stage 1: install production dependencies ----
FROM node:24.22.1-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN npm install --omit=dev && npm cache clean --force

# ---- Stage 2: minimal runtime image ----
FROM node:24.22.1-alpine
ENV NODE_ENV=production
WORKDIR /app

# Patch OS packages, then remove npm/yarn (not needed at runtime, and a
# common source of Trivy findings in the bundled node_modules)
RUN apk upgrade --no-cache \
 && rm -rf /usr/local/lib/node_modules/npm \
           /usr/local/bin/npm /usr/local/bin/npx \
           /opt/yarn-* /usr/local/bin/yarn /usr/local/bin/yarnpkg

COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node package*.json server.js ./
COPY --chown=node:node ./public ./public

USER node
EXPOSE 3000

# Used by local Docker only; ACI ignores HEALTHCHECK
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD node -e "fetch('http://localhost:3000/api/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

CMD ["node", "server.js"]