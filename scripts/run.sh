#!/usr/bin/env bash
# Usage: run.sh windows|rhel [ansible-playbook options, e.g. -v, --limit]
# Load .env and run that OS's fetch playbook.
set -euo pipefail
os="${1:?usage: run.sh windows|rhel [ansible-playbook options]}"; shift
cd "$(dirname "$0")/.."
env_file=$(tr -d '\r' < .env)  # strip CRLF from a Windows-edited .env; fails if .env is missing
set -a; eval "$env_file"; set +a
exec ansible-playbook "playbooks/fetch-$os.yml" "$@"
