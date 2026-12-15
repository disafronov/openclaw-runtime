# syntax=docker/dockerfile:1

FROM ghcr.io/astral-sh/uv:0.13.15 AS uv

FROM ghcr.io/openclaw/openclaw:2026.12.11-browser

ARG DEBIAN_FRONTEND=noninteractive

USER root

# Install missing system packages for functional parity with opencode-runtime.
# Verified against upstream openclaw/openclaw:v2026.12.7 Dockerfile:
# already present in the browser base image: bash, ca-certificates, curl, git, python3, tini.
# Missing parity packages added here: direnv, jq, make, python-is-python3, python3-venv, ripgrep.
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        direnv \
        jq \
        make \
        python-is-python3 \
        python3-venv \
        ripgrep && \
    rm -rf /var/lib/apt/lists/*

# Place uv/uvx in a standard system location.
COPY --from=uv /uv /uvx /usr/local/bin/

ENV PATH="/home/node/bin:/home/node/.local/bin:/opt/runtime/venv/bin:/opt/runtime/node_modules/.bin:${PATH}"
ENV NPM_CONFIG_PREFIX=/home/node/.local

WORKDIR /opt/runtime

# Install additional npm dependencies from manifests/lockfile (initially empty).
RUN --mount=type=bind,source=package.json,target=package.json \
    --mount=type=bind,source=package-lock.json,target=package-lock.json \
    --mount=type=cache,target=/root/.npm \
    npm ci --omit=dev

# Install additional Python dependencies from manifests/lockfile into /opt/runtime/venv.
# Uses the system Python; works even when the dependency list is empty.
RUN --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=cache,target=/root/.cache/uv \
    UV_LINK_MODE=copy \
    UV_PROJECT_ENVIRONMENT=/opt/runtime/venv \
    uv sync --locked --no-dev --no-install-project --python /usr/bin/python3

# Ensure writable user directories exist for runtime state, caches, and tools.
# Keep caches separate from OpenClaw state and do not touch /home/node/.cache/ms-playwright.
RUN mkdir -p /home/node/.openclaw /home/node/.npm /home/node/.cache/uv /home/node/bin /home/node/.local/bin && \
    chown -R node:node /home/node/.openclaw /home/node/.npm /home/node/.cache/uv /home/node/.local /home/node/bin

VOLUME ["/home/node/.openclaw", "/home/node/.npm", "/home/node/.cache/uv", "/home/node/.local"]

USER node
WORKDIR /app

# Build-time smoke check as the non-privileged runtime user.
RUN command -v node npm npx python python3 uv uvx openclaw direnv jq make rg && \
    openclaw --help >/dev/null && \
    python3 --version && python --version && uv --version && uvx --version && \
    python3 -m venv /tmp/smoke-venv && /tmp/smoke-venv/bin/python --version && rm -rf /tmp/smoke-venv && \
    test -n "${PLAYWRIGHT_BROWSERS_PATH:-}" && \
    chromium_bin="$(find "${PLAYWRIGHT_BROWSERS_PATH}" -type f \( -name chrome -o -name chromium -o -name headless_shell \) | head -n 1)" && \
    test -n "${chromium_bin}" && test -x "${chromium_bin}" && \
    "${chromium_bin}" --version

# Preserve upstream ENTRYPOINT, CMD, and HEALTHCHECK.
