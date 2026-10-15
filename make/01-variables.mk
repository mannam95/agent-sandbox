# ==============================================================================
# VARIABLES
# ==============================================================================

CYAN    := \033[36m
GREEN   := \033[32m
YELLOW  := \033[33m
BOLD    := \033[1m
DIM     := \033[2m
RESET   := \033[0m

COMPOSE = SANDBOX_USER=$$(id -un) SANDBOX_UID=$$(id -u) SANDBOX_GID=$$(id -g) docker compose

.PHONY: ensure-mounts

ensure-mounts: ## Create host-side mount sources so docker doesn't create root-owned dirs
	@mkdir -p "$$HOME/.claude" "$$HOME/.codex" "$$HOME/.config/openspec" "$$HOME/.local/share/openspec"
	@touch "$$HOME/.claude.json" "$$HOME/.gitconfig"
	@[ -f docker-compose.override.yml ] || printf "$(YELLOW)note:$(RESET) no docker-compose.override.yml — no project folders are mounted.\n      cp docker-compose.override.example.yml docker-compose.override.yml\n"
