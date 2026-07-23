# ==============================================================================
# COMMON
# ==============================================================================

.PHONY: status down nuke

status: ## Show sandbox containers
	@$(COMPOSE) ps -a

down: ## Stop and remove all sandbox containers
	@$(COMPOSE) down --remove-orphans

nuke: ## Remove this project's containers, images, volumes, network + build cache
	@$(COMPOSE) down --rmi all -v --remove-orphans
	@docker builder prune -f
	@printf "$(GREEN)sandbox nuked$(RESET) $(DIM)(project-scoped — other projects' docker state untouched)$(RESET)\n"
