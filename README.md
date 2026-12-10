# OpenClaw runtime

Supported, independently versioned Docker image for running [OpenClaw](https://github.com/openclaw/openclaw) with an extensible Node.js and Python tool runtime.

This image is based on the official upstream OpenClaw **browser** image with an explicitly pinned version. OpenClaw is not built from source.

## Purpose

- Provide a stable runtime image for OpenClaw-based assistants.
- Keep OpenClaw upstream behavior intact (entrypoint, command, healthcheck, user, working directory, bundled browser).
- Add common system tools and a reproducible mechanism for extra Node.js/Python dependencies.

## What the image adds

- Missing system packages for tool-execution parity with `opencode-runtime`: `direnv`, `jq`, `make`, `python-is-python3`, `python3-venv`, `ripgrep` (installed via `apt`). The upstream OpenClaw browser image already provides `bash`, `ca-certificates`, `curl`, `git`, `python3`, and other runtime packages.
- `uv` and `uvx` from the official Astral image (`ghcr.io/astral-sh/uv`), installed to `/usr/local/bin`.
- Build-time npm dependencies from `package.json`/`package-lock.json` installed into `/opt/runtime/node_modules`.
- Build-time Python dependencies from `pyproject.toml`/`uv.lock` installed into `/opt/runtime/venv` using the system Python (`uv sync --locked --no-dev --no-install-project --python /usr/bin/python3`).
- `PATH` includes `/home/node/bin`, `/home/node/.local/bin`, `/opt/runtime/venv/bin`, and `/opt/runtime/node_modules/.bin`.
- `NPM_CONFIG_PREFIX=/home/node/.local` for user-level npm installs.

The image does not include assistant-specific OpenClaw configuration.

## Upstream compatibility

The image preserves upstream OpenClaw runtime contract:

- User: `node`
- Working directory: `/app`
- Entrypoint: `tini -s -- node /app/docker-entrypoint.mjs`
- Default command: `node openclaw.mjs gateway`
- Healthcheck: `node dist/docker-healthcheck.js`

Do not override these defaults unless you fully understand the upstream OpenClaw runtime.

## Extending dependencies

### npm dependencies

1. Add packages to `package.json` (`dependencies`).
2. Regenerate `package-lock.json` with npm (lockfile must stay consistent).
3. Rebuild the image.

Dependencies are installed during image build with:

```sh
npm ci --omit=dev
```

### Python dependencies

1. Add packages to `pyproject.toml` (`[project].dependencies`).
2. Regenerate `uv.lock` with `uv lock` (lockfile must stay consistent).
3. Rebuild the image.

Dependencies are installed during image build with:

```sh
UV_PROJECT_ENVIRONMENT=/opt/runtime/venv uv sync --locked --no-dev --no-install-project --python /usr/bin/python3
```

The dependency lists are intentionally empty by default; the lockfile/build mechanism is ready for future additions.

## Writable directories

The container runs as non-privileged user `node` (UID/GID 1000). The image is designed to work with a read-only root filesystem when required writable paths are mounted.

Paths that must be writable at runtime (depending on your deployment):

- `/home/node/.openclaw` - OpenClaw state, config, workspaces, and cache (typical main state volume).
- `/home/node/.config/openclaw` - OpenClaw auth/config data when mounted by the deployment.
- `/home/node/.openclaw.update-captures` - update capture data when used by the deployment.
- `/home/node/.Trash` - trash directory when used by the deployment.
- `/tmp` - temporary files (for example, mount as tmpfs).
- `/home/node/.cache` / `/home/node/.local` / `/home/node/bin` - user caches and user-installed tools (`uv`/`npm` caches, local binaries). If your deployment mounts a read-only or separate home layout, ensure these locations are writable when on-demand installs or caches are used.

`/opt/runtime` contains image-baked dependencies and does not need to be writable.

The built-in browser assets shipped by the upstream browser image must remain available at their upstream path (`/home/node/.cache/ms-playwright`). Do not mask this path with an empty mount.

## Build

The Docker build requires BuildKit (used for cache mounts and bind-mounted manifests).

```sh
docker build -t openclaw-runtime .
```

## Release and automation

- GitHub Actions builds and publishes multi-arch images (`linux/amd64`, `linux/arm64`) to GHCR and signs image digests with cosign.
- Semantic-release validates PRs and publishes version tags from `main`/`rc` using the shared semantic-release workflow.
- Dependabot updates GitHub Actions, Docker base images, npm dependencies, and uv dependencies.
