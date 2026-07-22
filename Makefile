# agent-sandbox — isolated containers for running AI agents in dangerous mode.
# Usage: make claude-shell   /   make codex-shell

CYAN    := \033[36m
GREEN   := \033[32m
YELLOW  := \033[33m
BOLD    := \033[1m
DIM     := \033[2m
RESET   := \033[0m

COMPOSE = SANDBOX_USER=$$(id -un) SANDBOX_UID=$$(id -u) SANDBOX_GID=$$(id -g) docker compose

.DEFAULT_GOAL := help

.PHONY: help ensure-mounts status down nuke \
        claude-build claude-build-clean claude-up claude-shell claude-down \
        codex-build codex-build-clean codex-up codex-shell codex-down

help: ## Show available commands
	@echo ""
	@printf "$(BOLD)$(CYAN)agent-sandbox$(RESET)\n"
	@echo ""
	@printf "$(BOLD)$(GREEN)Claude$(RESET)\n"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-build" "Build the Claude sandbox image"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-build-clean" "Rebuild without cache (picks up new CLI version)"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-shell" "Start the sandbox and open a shell in it"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-up" "Start the sandbox in the background"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-down" "Stop and remove the Claude container"
	@echo ""
	@printf "$(BOLD)$(GREEN)Codex$(RESET)\n"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-build" "Build the Codex sandbox image"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-build-clean" "Rebuild without cache (picks up new CLI version)"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-shell" "Start the sandbox and open a shell in it"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-up" "Start the sandbox in the background"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-down" "Stop and remove the Codex container"
	@echo ""
	@printf "$(BOLD)$(GREEN)Common$(RESET)\n"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "status" "Show sandbox containers"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "down" "Stop and remove all sandbox containers"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "nuke" "Remove this project's containers, images, volumes, network + build cache"
	@echo ""
	@printf "  $(YELLOW)First time:$(RESET) $(DIM)cp docker-compose.override.example.yml docker-compose.override.yml$(RESET)\n"
	@printf "  $(DIM)then edit it to mount the project folders the agent may touch.$(RESET)\n"
	@echo ""

ensure-mounts: ## Create host-side mount sources so docker doesn't create root-owned dirs
	@mkdir -p "$$HOME/.claude" "$$HOME/.codex" "$$HOME/.config/openspec"
	@touch "$$HOME/.claude.json" "$$HOME/.gitconfig"
	@[ -f docker-compose.override.yml ] || printf "$(YELLOW)note:$(RESET) no docker-compose.override.yml — no project folders are mounted.\n      cp docker-compose.override.example.yml docker-compose.override.yml\n"

# ---- per-agent targets (static pattern rules: stem $* = service name) ----

claude-build codex-build: %-build: ensure-mounts
	@$(COMPOSE) build $*

claude-build-clean codex-build-clean: %-build-clean: ensure-mounts
	@$(COMPOSE) build --no-cache $*

claude-up codex-up: %-up: ensure-mounts
	@$(COMPOSE) up -d $*

claude-shell codex-shell: %-shell: %-up
	@printf "$(DIM)dangerous mode inside:$(RESET) $(CYAN)claude --dangerously-skip-permissions$(RESET) $(DIM)·$(RESET) $(CYAN)codex --dangerously-bypass-approvals-and-sandbox$(RESET)\n"
	@$(COMPOSE) exec $* bash

claude-down codex-down: %-down:
	@$(COMPOSE) rm -sf $*

# ---- common ----

status: ## Show sandbox containers
	@$(COMPOSE) ps -a

down: ## Stop and remove all sandbox containers
	@$(COMPOSE) down --remove-orphans

nuke: ## Remove this project's containers, images, volumes, network + build cache
	@$(COMPOSE) down --rmi all -v --remove-orphans
	@docker builder prune -f
	@printf "$(GREEN)sandbox nuked$(RESET) $(DIM)(project-scoped — other projects' docker state untouched)$(RESET)\n"
