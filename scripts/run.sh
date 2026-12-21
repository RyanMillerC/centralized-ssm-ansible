#!/usr/bin/env bash
# Load .env and run the fetch playbook. Extra arguments go to ansible-playbook (e.g. -v, --limit).
set -euo pipefail
cd "$(dirname "$0")/.."
env_file=$(tr -d '\r' < .env)  # strip CRLF from a Windows-edited .env; fails if .env is missing
set -a; eval "$env_file"; set +a
exec ansible-playbook playbooks/fetch.yml "$@"
