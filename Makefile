# Extra ansible-playbook options for make run-*, e.g. ARGS="-v --limit spoke_account_a"
ARGS ?=

.PHONY: help up down config inventory run-windows run-rhel

help:
	@echo "=== COMMANDS ============================================================================"
	@echo
	@echo "make help             - Show this message"
	@echo "make up               - Deploy or update the hub stack and a spoke stack per account (deploy machine)"
	@echo "make down             - Empty the bucket and delete all stacks (deploy machine)"
	@echo "make config           - Pull the private config repo, then make inventory (controller)"
	@echo "make inventory        - Generate AWS profiles and inventory from accounts.txt (controller)"
	@echo "make run-windows      - Run the Windows fetch playbook; extra options in ARGS (controller)"
	@echo "make run-rhel         - Run the RHEL fetch playbook; extra options in ARGS (controller)"
	@echo
	@echo "========================================================================================="

up:
	scripts/deploy.sh up

down:
	scripts/deploy.sh down

config:
	scripts/setup-config.sh

inventory:
	scripts/generate-inventory.sh

run-windows:
	scripts/run.sh windows ${ARGS}

run-rhel:
	scripts/run.sh rhel ${ARGS}
