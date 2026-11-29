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

# Every version below is pinned to what's actually running (checked against
# the host machine at the time these were added), not "latest" — floating
# installs meant two rebuilds on two different days could silently pull in
# different versions, so a routine rebuild could start behaving differently
# with no corresponding Dockerfile change. Bump these deliberately.
ARG GO_VERSION=1.26.5
ARG OPENSPEC_VERSION=1.6.0
ARG PNPM_VERSION=10.15.1
ARG CLAUDE_CODE_VERSION=2.1.332
ARG CODEX_VERSION=0.172.0
ARG GOLANGCI_LINT_VERSION=v2.3.1
ARG GOSEC_VERSION=v2.22.8
ARG SWAG_VERSION=v1.16.4
ARG KUBECTL_VERSION=v1.36.2
ARG HELM_VERSION=v4.2.3
ARG TERRAFORM_VERSION=1.15.8-1
# Azure's apt repo suffixes packages per distro codename (~bookworm here,
# not the ~noble you'd see checking this on an Ubuntu host) — same version,
# different packaging revision for this container's actual distro.
ARG AZURE_CLI_VERSION=2.88.0-1~bookworm
ARG AWS_CLI_VERSION=2.33.16
ARG PIP_REQUESTS_VERSION=2.31.0
ARG PIP_PYYAML_VERSION=6.0.1
ARG PIP_PYTEST_VERSION=9.1.1
# PDF text/image extraction + generation toolkit
ARG PIP_PYMUPDF_VERSION=1.28.2
ARG PIP_PYPDF_VERSION=6.19.0
ARG PIP_REPORTLAB_VERSION=5.0.1
ARG PIP_PILLOW_VERSION=12.3.0
# PDF digital-signature validation/signing (PKCS#7 / PAdES) — e.g. verifying
# UIDAI-signed Aadhaar PDFs. Pulls in cryptography + pyhanko-certvalidator.
ARG PIP_PYHANKO_VERSION=0.38.2
# Background removal for images. The [cpu] extra is required — onnxruntime
# is an optional extra of rembg, not a base dependency, so a plain
# `pip install rembg` silently skips it and background removal fails.
ARG PIP_REMBG_VERSION=2.0.88
# Audio/video transcription. faster-whisper over openai-whisper — same
# model family, but a CTranslate2 backend instead of PyTorch, which would
# otherwise add several hundred MB to 1-2GB on its own.
ARG PIP_FASTER_WHISPER_VERSION=1.2.1
ARG WHISPER_MODEL_SIZE=small
# Different Atlas CLI versions can write incompatible atlas.sum formats,
# so this should track whatever version the project you're migrating
# actually uses, not just whatever's newest.
ARG ATLAS_VERSION=v0.31.0

RUN apt-get update && apt-get install -y --no-install-recommends \
    git make curl ca-certificates gnupg unzip ripgrep jq less procps nano \
    python3 python3-pip python3-venv ffmpeg \
    build-essential chromium \
    && rm -rf /var/lib/apt/lists/*

RUN npm install -g @fission-ai/openspec@${OPENSPEC_VERSION} pnpm@${PNPM_VERSION}

RUN pip3 install --break-system-packages --no-cache-dir \
    requests==${PIP_REQUESTS_VERSION} pyyaml==${PIP_PYYAML_VERSION} pytest==${PIP_PYTEST_VERSION} \
    pymupdf==${PIP_PYMUPDF_VERSION} pypdf==${PIP_PYPDF_VERSION} reportlab==${PIP_REPORTLAB_VERSION} pillow==${PIP_PILLOW_VERSION} \
    pyhanko==${PIP_PYHANKO_VERSION} \
    "rembg[cpu]==${PIP_REMBG_VERSION}" \
    faster-whisper==${PIP_FASTER_WHISPER_VERSION}

# Bake the model weights into the image instead of lazy-downloading at
# first use: reproducible like everything else here, and no network
# dependency the first time a sandbox user transcribes something. HF_HOME
# is a fixed, non-home path (independent of the sandbox user, who doesn't
# exist yet at this point in the build) made world-readable afterwards —
# read-only access is all any user needs, so no chown-to-sandbox-user dance.
ENV HF_HOME=/opt/hf-cache
RUN mkdir -p ${HF_HOME} \
    && python3 -c "from faster_whisper import WhisperModel; WhisperModel('${WHISPER_MODEL_SIZE}')" \
    && chmod -R a+rX ${HF_HOME}

# Same reasoning as HF_HOME above: bake rembg's model into a fixed,
# world-readable path instead of lazy-downloading into whichever sandbox
# user's $REMBG_HOME at first use.
ENV REMBG_HOME=/opt/rembg-cache
RUN mkdir -p ${REMBG_HOME} \
    && python3 -c "from rembg import new_session; new_session('isnet-general-use')" \
    && chmod -R a+rX ${REMBG_HOME}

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
#
# Each install verifies its module against sum.golang.org, an external
# service that's occasionally flaky mid-handshake (TLS timeouts, reset
# connections) independent of anything in this Dockerfile. Split into
# separate layers with their own backoff: a transient failure only costs a
# retry of that one tool — Docker's build cache keeps whichever tools
# already succeeded, so a plain re-run of `make claude-build` resumes
# exactly where it left off, on top of the in-layer retries below.
#
# Download-then-run rather than `curl | sh`: /bin/sh here is dash, which
# has no pipefail, so a curl failure mid-pipe (e.g. connection reset) sends
# `sh` an empty script that trivially "succeeds" — masking the real
# failure and breaking the retry loop after one dead attempt.
RUN ok=0; for delay in 0 5 15; do \
      sleep $delay; \
      if curl -sSfL https://raw.githubusercontent.com/golangci/golangci-lint/master/install.sh -o /tmp/install-golangci-lint.sh \
         && sh /tmp/install-golangci-lint.sh -b /go/bin ${GOLANGCI_LINT_VERSION}; then \
        ok=1; break; \
      fi; \
      echo "golangci-lint install failed, retrying..."; \
    done; \
    rm -f /tmp/install-golangci-lint.sh; \
    [ "$ok" = 1 ] && test -x /go/bin/golangci-lint

RUN ok=0; for delay in 0 5 15; do \
      sleep $delay; \
      go install github.com/securego/gosec/v2/cmd/gosec@${GOSEC_VERSION} \
        && { ok=1; break; }; \
      echo "gosec install failed, retrying..."; \
    done; [ "$ok" = 1 ] && test -x /go/bin/gosec

RUN ok=0; for delay in 0 5 15; do \
      sleep $delay; \
      go install github.com/swaggo/swag/cmd/swag@${SWAG_VERSION} \
        && { ok=1; break; }; \
      echo "swag install failed, retrying..."; \
    done; [ "$ok" = 1 ] && test -x /go/bin/swag

RUN chown -R ${SANDBOX_UID}:${SANDBOX_GID} /go

# AWS CLI v2. Its release tarball uses x86_64/aarch64, not Docker's
# amd64/arm64 — translate TARGETARCH rather than hardcoding one arch.
# Download + extracted installer are removed in this same layer: deleting
# them in a later RUN wouldn't shrink the image, since layers are immutable.
RUN case ${TARGETARCH} in \
      amd64) AWS_ARCH=x86_64 ;; \
      arm64) AWS_ARCH=aarch64 ;; \
    esac \
    && curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-${AWS_ARCH}-${AWS_CLI_VERSION}.zip" -o /tmp/awscliv2.zip \
    && unzip -q /tmp/awscliv2.zip -d /tmp \
    && /tmp/aws/install \
    && rm -rf /tmp/awscliv2.zip /tmp/aws

# kubectl — single static binary, no package manager needed.
RUN curl --http1.1 --retry 5 --retry-delay 5 --retry-all-errors \
    -fsSL -o /tmp/kubectl \
    "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl" \
    && install -o root -g root -m 0755 /tmp/kubectl /usr/local/bin/kubectl \
    && rm /tmp/kubectl

# Atlas CLI (database migrations) — single static binary from Ariga's own
# release server, no package manager or go install involved.
RUN curl -fsSL -o /tmp/atlas "https://release.ariga.io/atlas/atlas-linux-${TARGETARCH}-${ATLAS_VERSION}" \
    && install -o root -g root -m 0755 /tmp/atlas /usr/local/bin/atlas \
    && rm /tmp/atlas

# Helm's official installer script already cleans up its own temp files.
# DESIRED_VERSION is the script's own documented pin mechanism. Downloaded
# to a file first rather than `curl | bash` — same reasoning as the
# golangci-lint install above (a masked curl failure would otherwise look
# like success), plus a retry loop and an explicit post-install check.
RUN ok=0; for delay in 0 5 15; do \
      sleep $delay; \
      if curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 -o /tmp/get-helm-3.sh \
         && DESIRED_VERSION=${HELM_VERSION} bash /tmp/get-helm-3.sh; then \
        ok=1; break; \
      fi; \
      echo "helm install failed, retrying..."; \
    done; \
    rm -f /tmp/get-helm-3.sh; \
    [ "$ok" = 1 ] && test -x /usr/local/bin/helm

# Azure CLI + Terraform both distribute via apt repos that have to be
# registered before their packages are visible, so both repo keys go in
# first, then ONE apt-get update/install covers both — avoids paying for a
# second full package-index re-download just to add the other tool.
RUN mkdir -p /etc/apt/keyrings \
    && curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor -o /etc/apt/keyrings/microsoft.gpg \
    && echo "deb [arch=${TARGETARCH} signed-by=/etc/apt/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/azure-cli/ $(grep -oP '(?<=VERSION_CODENAME=).*' /etc/os-release) main" > /etc/apt/sources.list.d/azure-cli.list \
    && curl -fsSL https://apt.releases.hashicorp.com/gpg | gpg --dearmor -o /etc/apt/keyrings/hashicorp.gpg \
    && echo "deb [arch=${TARGETARCH} signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com $(grep -oP '(?<=VERSION_CODENAME=).*' /etc/os-release) main" > /etc/apt/sources.list.d/hashicorp.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
       azure-cli=${AZURE_CLI_VERSION} terraform=${TERRAFORM_VERSION} \
    && rm -rf /var/lib/apt/lists/*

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
# npm install runs as root, so node_modules ends up root-owned. Hand it to
# the sandbox user afterwards — otherwise `claude update` (run later, as
# the sandbox user, inside a running container) can't write its own
# install directory and fails with permission denied. Note this only
# affects the already-running container it's done in: a container
# recreated from the image still starts at whatever version is pinned
# above, so this isn't a substitute for bumping CLAUDE_CODE_VERSION when
# you want a fresh build to ship a newer default.
#
# node_modules isn't the whole story: the `claude` launcher is a symlink
# living in /usr/local/bin, and npm has to unlink/relink it too — chowning
# node_modules alone still leaves the update failing on that directory.
RUN npm install -g @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION} \
    && chown -R ${SANDBOX_UID}:${SANDBOX_GID} /usr/local/lib/node_modules /usr/local/bin
USER ${SANDBOX_USER}
CMD ["sleep", "infinity"]

FROM base AS codex
# Same reasoning as the claude stage above — hand node_modules and the
# /usr/local/bin launcher symlink to the sandbox user so `codex update`
# can write its own install directory.
RUN npm install -g @openai/codex@${CODEX_VERSION} \
    && chown -R ${SANDBOX_UID}:${SANDBOX_GID} /usr/local/lib/node_modules /usr/local/bin
USER ${SANDBOX_USER}
CMD ["sleep", "infinity"]
