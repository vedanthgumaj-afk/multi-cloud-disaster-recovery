# Multi-Cloud Disaster Recovery System Makefile

.PHONY: help install-deps deploy-aws deploy-azure deploy-all backup restore failover health-check dr-drill clean

# Default target
.DEFAULT_GOAL := help

# Variables
PYTHON := python3
PIP := pip3
TERRAFORM := terraform
KUBECTL := kubectl
VELERO := velero

help: ## Show this help message
	@echo "Multi-Cloud Disaster Recovery System"
	@echo ""
	@echo "Available targets:"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'

install-deps: ## Install Python dependencies
	@echo "Installing Python dependencies..."
	cd python && $(PIP) install -r requirements.txt
	@echo "✓ Dependencies installed"

setup-aws: ## Initialize AWS Terraform infrastructure
	@echo "Setting up AWS infrastructure..."
	cd terraform/aws && \
		$(TERRAFORM) init && \
		$(TERRAFORM) plan
	@echo "✓ AWS setup complete"

setup-azure: ## Initialize Azure Terraform infrastructure
	@echo "Setting up Azure infrastructure..."
	cd terraform/azure && \
		$(TERRAFORM) init && \
		$(TERRAFORM) plan
	@echo "✓ Azure setup complete"

deploy-aws: ## Deploy AWS infrastructure
	@echo "Deploying AWS infrastructure..."
	cd terraform/aws && $(TERRAFORM) apply -auto-approve
	@echo "✓ AWS infrastructure deployed"

deploy-azure: ## Deploy Azure infrastructure
	@echo "Deploying Azure infrastructure..."
	cd terraform/azure && $(TERRAFORM) apply -auto-approve
	@echo "✓ Azure infrastructure deployed"

deploy-all: deploy-aws deploy-azure ## Deploy all infrastructure
	@echo "✓ All infrastructure deployed"

install-velero: ## Install and configure Velero
	@echo "Installing Velero..."
	cd scripts && bash install-velero.sh
	@echo "✓ Velero installed"

backup: ## Create a manual backup
	@echo "Creating backup..."
	cd python && $(PYTHON) backup/backup_manager.py backup . --full-backup
	@echo "✓ Backup created"

list-backups: ## List all backups
	@echo "Listing backups..."
	cd python && $(PYTHON) backup/backup_manager.py list-backups

verify-replication: ## Verify backup replication status
	@echo "Verifying replication..."
	cd python && $(PYTHON) backup/backup_manager.py verify

health-check: ## Run health checks
	@echo "Running health checks..."
	cd python && $(PYTHON) restore/failover_manager.py health

monitor: ## Start continuous health monitoring
	@echo "Starting health monitoring..."
	cd python && $(PYTHON) monitoring/health_check.py

failover-to-azure: ## Execute failover to Azure
	@echo "Executing failover to Azure..."
	cd python && $(PYTHON) restore/failover_manager.py failover --target azure --mode manual

failover-to-aws: ## Execute failover to AWS
	@echo "Executing failover to AWS..."
	cd python && $(PYTHON) restore/failover_manager.py failover --target aws --mode manual

start-monitor: ## Start automatic failover monitoring
	@echo "Starting automatic failover monitoring..."
	cd python && $(PYTHON) restore/failover_manager.py monitor

dr-drill: ## Run complete DR drill
	@echo "Running DR drill..."
	cd scripts && bash dr-drill.sh

velero-backup: ## Create Velero backup
	@echo "Creating Velero backup..."
	$(VELERO) backup create manual-backup-$$(date +%Y%m%d-%H%M%S) --wait

velero-restore: ## Restore from latest Velero backup
	@echo "Restoring from Velero backup..."
	$(VELERO) restore create --from-backup $$($(VELERO) backup get -o json | jq -r '.items[0].metadata.name')

test: ## Run tests
	@echo "Running tests..."
	cd python && pytest tests/ -v --cov

lint: ## Run linters
	@echo "Running linters..."
	cd python && \
		flake8 . --max-line-length=120 --exclude=venv && \
		mypy . --ignore-missing-imports

format: ## Format code
	@echo "Formatting code..."
	cd python && \
		black . && \
		isort .

clean: ## Clean up temporary files
	@echo "Cleaning up..."
	find . -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
	find . -type f -name "*.pyc" -delete
	find . -type f -name "*.log" -delete
	rm -rf python/.pytest_cache
	rm -rf python/.mypy_cache
	rm -rf scripts/dr-drill-results
	@echo "✓ Cleanup complete"

destroy-aws: ## Destroy AWS infrastructure
	@echo "⚠️  Destroying AWS infrastructure..."
	@read -p "Are you sure? [y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		cd terraform/aws && $(TERRAFORM) destroy -auto-approve; \
		echo "✓ AWS infrastructure destroyed"; \
	fi

destroy-azure: ## Destroy Azure infrastructure
	@echo "⚠️  Destroying Azure infrastructure..."
	@read -p "Are you sure? [y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		cd terraform/azure && $(TERRAFORM) destroy -auto-approve; \
		echo "✓ Azure infrastructure destroyed"; \
	fi

destroy-all: destroy-aws destroy-azure ## Destroy all infrastructure
	@echo "⚠️  All infrastructure destroyed"

status: ## Show system status
	@echo "Multi-Cloud DR System Status"
	@echo "=============================="
	@echo ""
	@echo "AWS Infrastructure:"
	@cd terraform/aws && $(TERRAFORM) output 2>/dev/null || echo "  Not deployed"
	@echo ""
	@echo "Azure Infrastructure:"
	@cd terraform/azure && $(TERRAFORM) output 2>/dev/null || echo "  Not deployed"
	@echo ""
	@echo "Velero Status:"
	@$(VELERO) version 2>/dev/null || echo "  Not installed"
	@echo ""
	@echo "Recent Backups:"
	@$(VELERO) backup get 2>/dev/null | head -5 || echo "  No backups found"
