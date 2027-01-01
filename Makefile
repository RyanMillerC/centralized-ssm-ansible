# Extra ansible-playbook options for make run-*, e.g. ARGS="-v --limit spoke_account_a"
ARGS ?=

.PHONY: help up down inventory run-windows run-rhel

help:
	@echo "=== COMMANDS ============================================================================"
	@echo
	@echo "make help             - Show this message"
	@echo "make up               - Deploy or update the hub stack and a spoke stack per account (deploy machine)"
	@echo "make down             - Empty the bucket and delete all stacks (deploy machine)"
	@echo "make inventory        - Generate AWS profiles and inventory from ~/.ansible/accounts.txt (controller)"
	@echo "make run-windows      - Run the Windows fetch playbook; extra options in ARGS (controller)"
	@echo "make run-rhel         - Run the RHEL fetch playbook; extra options in ARGS (controller)"
	@echo
	@echo "========================================================================================="

up:
	scripts/deploy.sh up

down:
	scripts/deploy.sh down

inventory:
	scripts/generate-inventory.sh

run-windows:
	ansible-playbook playbooks/fetch-windows.yml ${ARGS}

run-rhel:
	ansible-playbook playbooks/fetch-rhel.yml ${ARGS}
