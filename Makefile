# agent-sandbox — isolated containers for running AI agents in dangerous mode.
# Usage: make claude-shell   /   make codex-shell

.DEFAULT_GOAL := help

include make/01-variables.mk
include make/02-agents.mk
include make/03-common.mk
include make/99-help.mk
