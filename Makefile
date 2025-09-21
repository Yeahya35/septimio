.DEFAULT_GOAL := help

help: ## Show help
	@printf "\n\033[1mAvailable commands:\033[0m\n\n"
	@awk 'BEGIN {FS = ":.*##"} /^[a-zA-Z0-9_.-]+:.*##/ {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

up: ## Start docker services (Postgres+Redis)
	docker compose -f deployments/docker-compose.yml up -d

down: ## Stop docker services
	docker compose -f deployments/docker-compose.yml down

run: ## Run API locally
	go run ./cmd/api

migrate: ## Run AutoMigrate via cmd/migrate
	go run ./cmd/migrate
