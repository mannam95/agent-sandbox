# agent-sandbox

Isolated Docker containers for running AI coding agents (Claude Code, Codex) in
**dangerous / YOLO mode** without babysitting them — the agent gets real freedom
inside the container, the host machine stays safe.

## What it guarantees — and what it doesn't

**Protected:** the host OS, dotfiles, credentials, and everything you did *not*
mount. The container has no `~/.ssh`, no `gh` config, no `docker.sock` — it
**physically cannot push to git or touch the host Docker daemon**. Pushes,
PRs, and final testing happen on the host, by you. Optional tokens (see below)
grant read-only GitHub access — fetch/pull/clone only, scoped so GitHub itself
rejects any push attempt with that credential.

**Not protected:** whatever you mount. The project folders you list in
`docker-compose.override.yml` are writable by design — the mounts ARE the blast
radius. Mount only what the task needs.

## How it works

- One multi-stage `Dockerfile`, shared `base` stage + thin `claude`/`codex`
  leaf stages (only the agent CLI differs) — git, make, python3/pip (requests,
  pyyaml, pytest, pymupdf, pypdf, reportlab, pillow, pyhanko for PDF
  signatures, rembg for background removal, faster-whisper + baked-in
  models for transcription and background removal), ffmpeg,
  Go + golangci-lint/gosec/swag, gcc, chromium, ripgrep, jq, openspec,
  AWS CLI, Azure CLI, kubectl, Helm, Terraform, Atlas all live once in
  `base`. Compose picks the stage via `target:`.
- The image creates a user matching your host UID/GID/username (injected by
  `make`, never committed), so file ownership is correct and the container home
  path **mirrors the host home**.
- Path mirroring matters: Claude keys sessions by absolute project path. Because
  mounts use identical paths inside and out, sessions started in the sandbox are
  visible on the host and vice versa — resume anywhere.
- Config mounts (base compose): `~/.claude/` (sessions/skills/settings),
  `~/.claude.json` (auth state — separate file!), `~/.codex/`, `~/.gitconfig`
  (read-only, commit identity only), `~/.config/openspec` (CLI settings) and
  `~/.local/share/openspec` (the actual store registry).
- Project mounts: your own `docker-compose.override.yml` (gitignored) — see the
  example file. Compose merges it automatically.
- Optional GitHub read access: set `GITHUB_TOKENS` (or `GITHUB_TOKEN` for a
  single account/org) in that same `docker-compose.override.yml` — see the
  commented example — to fine-grained PATs scoped to Contents: Read-only.
  `github-credential-helper.sh` rewrites `git@github.com:`/`ssh://` remotes
  to https and picks the right token per org/owner (a fine-grained PAT only
  covers one owner at a time); no token means no GitHub access at all, same
  as before this existed.

## Quickstart

```bash
cp docker-compose.override.example.yml docker-compose.override.yml
# edit it: list the project folders the agent may touch
# optionally: uncomment GITHUB_TOKENS and set fine-grained PATs (Contents: Read-only)

make claude-build     # or codex-build
make claude-shell     # starts the container and drops you into bash

# inside the container:
claude --dangerously-skip-permissions
```

`make help` lists all targets — a `claude-*` and a `codex-*` section
(`-build`, `-build-clean`, `-shell`, `-up`, `-down`) plus common `status`,
`down`, and `nuke` (project-scoped full cleanup).

## Notes

- Run app stacks (docker compose of the actual projects) on the **host** — the
  sandbox has no Docker on purpose. Sandbox = writing code; host = running it.
- `make claude-build-clean` / `codex-build-clean` picks up new agent CLI
  versions (they're baked into the image, not mounted).
- Codex auth lives in `~/.codex` (mounted); Claude login persists via
  `~/.claude.json` + `~/.claude` — you log in once, on either side.
