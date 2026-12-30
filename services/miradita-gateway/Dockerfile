# Build from the repository root:
#   docker build -f services/miradita-gateway/Dockerfile -t miradita-gateway .
FROM node:22-alpine
WORKDIR /app
COPY services/miradita-gateway/package.json services/miradita-gateway/
COPY services/miradita-gateway/src services/miradita-gateway/src
COPY targets/web-kiosk/index.html targets/web-kiosk/styles.css targets/web-kiosk/
COPY targets/web-kiosk/src targets/web-kiosk/src
ENV MIRADITA_GATEWAY_HOST=0.0.0.0 MIRADITA_GATEWAY_PORT=8788
USER node
EXPOSE 8788
HEALTHCHECK --interval=30s --timeout=3s CMD ["node", "-e", "fetch(`http://127.0.0.1:${process.env.MIRADITA_GATEWAY_PORT}/healthz`).then(r => process.exit(r.ok ? 0 : 1), () => process.exit(1))"]
CMD ["node", "services/miradita-gateway/src/main.mjs"]
