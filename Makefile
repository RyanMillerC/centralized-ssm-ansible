.PHONY: help up down inventory

help:
	@echo "=== COMMANDS ============================================================================"
	@echo
	@echo "make help             - Show this message"
	@echo "make up               - Deploy or update the hub stack and a spoke stack per account (deploy machine)"
	@echo "make down             - Empty the transfer bucket and delete all stacks (deploy machine)"
	@echo "make inventory        - Generate AWS profiles and inventory from ~/.ansible/accounts.txt (controller)"
	@echo
	@echo "========================================================================================="

up:
	scripts/deploy.sh up

down:
	scripts/deploy.sh down

inventory:
	scripts/generate-inventory.sh
