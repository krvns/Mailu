# syntax=docker/dockerfile:1.4

# Stage 1: Frontend Asset Compilation (Node 20 Alpine)
FROM node:20-alpine AS assets-builder
WORKDIR /work
COPY core/admin/assets/package.json ./
# Relax engine check to permit build on standard node versions
RUN sed -i 's/"26.10.0"/">=20.0.0"/' package.json && \
    npm install --no-audit --no-fund --engine-strict=false
COPY core/admin/assets/assets/ ./assets/
COPY core/admin/assets/webpack.config.js ./
RUN npx webpack-cli --color

# Stage 2: Production Python 3.12 Runtime
FROM python:3.12-alpine AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    VIRTUAL_ENV=/app/venv \
    PATH="/app/venv/bin:$PATH" \
    FLASK_APP=mailu \
    DISABLE_STATISTICS=True \
    BYPASS_DNS_CHECK=True

WORKDIR /app

# Create unprivileged mailu system user & group (UID/GID 1000)
RUN addgroup -g 1000 -S mailu && \
    adduser -u 1000 -S mailu -G mailu -h /app -s /sbin/nologin && \
    apk add --no-cache bash curl libressl mariadb-connector-c postgresql-libs

# Build virtual environment with dependencies
COPY core/base/libs/ /app/libs/
COPY core/base/requirements-prod.txt /app/
RUN apk add --no-cache --virtual .build-deps build-base gcc musl-dev libffi-dev && \
    python3 -m venv $VIRTUAL_ENV && \
    pip install --no-cache-dir -r requirements-prod.txt && \
    apk del .build-deps && \
    rm -rf /root/.cache

# Copy compiled frontend assets from Stage 1 and backend code
COPY --from=assets-builder /work/static/ /app/mailu/static/
COPY core/admin/ /app/
RUN pybabel compile -d /app/mailu/translations

# Initialize directory structures with mailu ownership
RUN mkdir -p /data /dkim && chown -R mailu:mailu /app

# Container starts as root to perform chown on bind-mounted volumes, then start.py drops to mailu
EXPOSE 8080
VOLUME ["/data", "/dkim"]

HEALTHCHECK --interval=20s --timeout=3s --start-period=15s --retries=3 \
  CMD curl -m3 -skfLo /dev/null http://localhost:8080/ping || exit 1

CMD ["/app/start.py"]
