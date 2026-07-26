# Multi-stage: everything shared between agents lives in `base`. The two
# agent CLIs are the only real difference, so they're split into thin
# `claude`/`codex` leaf stages built from it — docker-compose picks the stage
# via `target:`. New sandbox-wide tooling only ever needs to be added once,
# here in `base`, and both images pick it up.

FROM node:22-bookworm-slim AS base

ARG SANDBOX_USER
ARG SANDBOX_UID
ARG SANDBOX_GID
ARG TARGETARCH
ARG GO_VERSION=1.26.5

RUN apt-get update && apt-get install -y --no-install-recommends \
    git make curl ca-certificates ripgrep jq less procps nano \
    python3 python3-pip python3-venv \
    build-essential chromium \
    && rm -rf /var/lib/apt/lists/*

RUN npm install -g @fission-ai/openspec

RUN pip3 install --break-system-packages --no-cache-dir requests pyyaml pytest

# Go toolchain + the tools built on top of it (golangci-lint, gosec, swag),
# installed system-wide under /usr/local/go and /go so every sandbox user can
# run them with no per-user setup. Latest stable rather than pinning to a
# project's exact go.mod version — Go's own toolchain directive
# (`toolchain go1.x.y` in go.mod) auto-fetches an older/newer exact version
# on demand if a project needs one, as long as the container has network.
RUN curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${TARGETARCH}.tar.gz" -o /tmp/go.tar.gz \
    && tar -C /usr/local -xzf /tmp/go.tar.gz \
    && rm /tmp/go.tar.gz
ENV GOPATH=/go
ENV PATH="/usr/local/go/bin:/go/bin:${PATH}"
# These installs run as root, so /go ends up root-owned. Hand it to the
# sandbox user afterwards — otherwise `go build`/`go test`/`go mod download`
# for the user's own projects can read the tools here but can't write their
# own module cache under $GOPATH/pkg/mod, and fail with permission denied.
RUN curl -sSfL https://raw.githubusercontent.com/golangci/golangci-lint/master/install.sh | sh -s -- -b /go/bin v2.3.1 \
    && go install github.com/securego/gosec/v2/cmd/gosec@latest \
    && go install github.com/swaggo/swag/cmd/swag@latest \
    && chown -R ${SANDBOX_UID}:${SANDBOX_GID} /go

# Replace the base image's uid-1000 "node" user with one matching the host
# user, so files created in mounted folders keep host ownership and the
# container home path mirrors the host home (Claude keys sessions by path).
RUN userdel -r node 2>/dev/null || true \
    && groupdel node 2>/dev/null || true \
    && groupadd -g ${SANDBOX_GID} ${SANDBOX_USER} 2>/dev/null || true \
    && useradd -m -u ${SANDBOX_UID} -g ${SANDBOX_GID} -s /bin/bash ${SANDBOX_USER}

# The mounted host ~/.claude can carry agent plugins whose hooks call
# ~/.local/share/GitKrakenCLI/gk after tool use. That binary only exists on
# the host — stub it so the hooks are silent no-ops in the sandbox.
RUN mkdir -p /home/${SANDBOX_USER}/.local/share/GitKrakenCLI \
    && printf '#!/bin/sh\nexit 0\n' > /home/${SANDBOX_USER}/.local/share/GitKrakenCLI/gk \
    && chmod +x /home/${SANDBOX_USER}/.local/share/GitKrakenCLI/gk \
    && chown -R ${SANDBOX_UID}:${SANDBOX_GID} /home/${SANDBOX_USER}/.local

# Pre-create ~/.config owned by the sandbox user. Compose bind-mounts
# ~/.config/openspec — if ~/.config didn't already exist, Docker would
# auto-create it root-owned, and Chromium (chromedp) can't create its own
# ~/.config/chromium user-data-dir under a root-owned parent. That silently
# breaks its crashpad handler ("--database is required") and it dies with
# SIGTRAP instead of a clean error.
RUN mkdir -p /home/${SANDBOX_USER}/.config \
    && chown ${SANDBOX_UID}:${SANDBOX_GID} /home/${SANDBOX_USER}/.config

# Optional read-only GitHub access: rewrites ssh/git remotes to https so git
# goes through github-credential-helper.sh instead of ssh. No ~/.ssh is
# mounted, so this is the only path the container has to GitHub at all, and
# it can never push — GitHub itself rejects writes from a read-only token.
# The helper picks a token per org/owner out of $GITHUB_TOKENS (fine-grained
# PATs are scoped to one owner at a time) — see docker-compose.override.example.yml.
COPY github-credential-helper.sh /usr/local/bin/github-credential-helper
RUN chmod +x /usr/local/bin/github-credential-helper \
    && cat <<'EOF' >> /etc/gitconfig
[credential "https://github.com"]
	helper =
	helper = /usr/local/bin/github-credential-helper
	useHttpPath = true
[url "https://github.com/"]
	insteadOf = git@github.com:
	insteadOf = ssh://git@github.com/
EOF

WORKDIR /home/${SANDBOX_USER}

# ---- agent-specific leaf stages: only the CLI itself differs ----

FROM base AS claude
RUN npm install -g @anthropic-ai/claude-code
USER ${SANDBOX_USER}
CMD ["sleep", "infinity"]

FROM base AS codex
RUN npm install -g @openai/codex
USER ${SANDBOX_USER}
CMD ["sleep", "infinity"]
