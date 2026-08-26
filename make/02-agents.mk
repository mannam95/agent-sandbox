# ==============================================================================
# CLAUDE + CODEX AGENT TARGETS
# ==============================================================================
# Static pattern rules keyed on stem $* = service name (claude|codex). Claude
# and codex share identical build/up/shell/down recipes, so both verbs are
# defined together here rather than split per agent, to avoid duplicating the
# recipe text.
# ==============================================================================

.PHONY: claude-build claude-build-clean claude-up claude-shell claude-active claude-down \
        codex-build codex-build-clean codex-up codex-shell codex-active codex-down

claude-build codex-build: %-build: ensure-mounts
	@$(COMPOSE) build $*

claude-build-clean codex-build-clean: %-build-clean: ensure-mounts
	@$(COMPOSE) build --no-cache $*

claude-up codex-up: %-up: ensure-mounts
	@$(COMPOSE) up -d $*

claude-shell codex-shell: %-shell: %-up
	@printf "$(DIM)dangerous mode inside:$(RESET) $(CYAN)claude --dangerously-skip-permissions$(RESET) $(DIM)·$(RESET) $(CYAN)codex --dangerously-bypass-approvals-and-sandbox$(RESET)\n"
	@$(COMPOSE) exec $* bash || true

claude-active codex-active: %-active: ## Check whether anything is still attached before stopping
	@if [ -z "$$($(COMPOSE) ps -q $*)" ]; then \
		printf "$(DIM)%s-sandbox is not running.$(RESET)\n" "$*"; \
	else \
		extra=$$($(COMPOSE) top $* 2>/dev/null | tail -n +2 | grep -vE 'docker-init|sleep infinity' | grep -c .); \
		if [ "$$extra" -gt 0 ]; then \
			printf "$(YELLOW)active:$(RESET) something is attached to %s-sandbox —\n" "$*"; \
			$(COMPOSE) top $*; \
		else \
			printf "$(GREEN)idle$(RESET) — nothing attached to %s-sandbox, safe to stop.\n" "$*"; \
		fi; \
	fi

claude-down codex-down: %-down:
	@$(COMPOSE) rm -sf $*
