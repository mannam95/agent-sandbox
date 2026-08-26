# ==============================================================================
# HELP
# ==============================================================================

.PHONY: help

help: ## Show available commands
	@echo ""
	@printf "$(BOLD)$(CYAN)agent-sandbox$(RESET)\n"
	@echo ""
	@printf "$(BOLD)$(GREEN)Claude$(RESET)\n"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-build" "Build the Claude sandbox image"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-build-clean" "Rebuild without cache (picks up new CLI version)"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-shell" "Start the sandbox and open a shell in it"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-up" "Start the sandbox in the background"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-active" "Check for anything still attached before stopping"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "claude-down" "Stop and remove the Claude container"
	@echo ""
	@printf "$(BOLD)$(GREEN)Codex$(RESET)\n"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-build" "Build the Codex sandbox image"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-build-clean" "Rebuild without cache (picks up new CLI version)"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-shell" "Start the sandbox and open a shell in it"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-up" "Start the sandbox in the background"
	@printf "  %-24s $(DIM)%s$(RESET)\n" "codex-active" "Check for anything still attached before stopping"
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
