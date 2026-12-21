# Extra ansible-playbook options for make run, e.g. ARGS="-v --limit spoke_account_a"
ARGS ?=

.PHONY: help up down config run

help:
	@echo "=== COMMANDS ============================================================================"
	@echo
	@echo "make help             - Show this message"
	@echo "make up               - Deploy the hub stack and a spoke stack per account (deploy machine)"
	@echo "make down             - Empty the bucket and delete all stacks (deploy machine)"
	@echo "make config           - Pull the private config repo and copy its files in (controller)"
	@echo "make run              - Run the fetch playbook; extra options in ARGS (controller)"
	@echo
	@echo "========================================================================================="

up:
	scripts/deploy.sh up

down:
	scripts/deploy.sh down

config:
	scripts/setup-config.sh

run:
	scripts/run.sh ${ARGS}
