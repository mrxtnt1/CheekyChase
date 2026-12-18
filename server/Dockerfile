# Cheeky Chase - one container that serves the browser game and runs the room server.
#   docker build -f server/Dockerfile -t cheeky-chase .      (run from the repository root, after tools/build_all.ps1)
#   docker run -p 8080:8080 cheeky-chase                     -> http://localhost:8080
# Behind any HTTPS host (Fly.io, Render, Railway, a VPS with Caddy...) the page is https:// and the
# game connects to wss://<same host>/ws automatically. Rooms live in memory: run ONE instance.
FROM node:22-bookworm-slim

WORKDIR /app
COPY server/gateway.js ./gateway.js
COPY builds/web/ ./web/
COPY builds/server/cheeky_server.x86_64 builds/server/cheeky_server.pck ./

RUN chmod +x /app/cheeky_server.x86_64 \
    && useradd --system --uid 10001 cheeky \
    && mkdir -p /tmp/cheeky-cache && chown cheeky /tmp/cheeky-cache

USER cheeky
ENV PORT=8080 \
    WEB_ROOT=/app/web \
    BACKEND=127.0.0.1:7350 \
    CACHE_DIR=/tmp/cheeky-cache \
    TRUST_PROXY=1 \
    SPAWN="/app/cheeky_server.x86_64 --headless -- --server --port=7350"

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s \
  CMD node -e "require('http').get('http://127.0.0.1:'+process.env.PORT+'/healthz',r=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"

CMD ["node", "gateway.js"]
