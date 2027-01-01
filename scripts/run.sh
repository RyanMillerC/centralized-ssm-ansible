#!/bin/bash
#
# Run the fetch playbook for one OS, with the settings from .env.
#
# USAGE: ./scripts/run.sh windows|rhel [ansible-playbook options, such as -v or --limit]
#
# Run from the repo root, or with: make run-windows, make run-rhel
#
# Requires: ansible-playbook, .env, and aws.config from make inventory
#

set -eo pipefail

OS="$1"

exit_with_error() {
    echo "ERROR: $1" >&2
    exit 1
}

# Pre-flight checks
if [[ "$OS" != 'windows' && "$OS" != 'rhel' ]] ; then
    exit_with_error 'OS must be windows or rhel. USAGE: ./scripts/run.sh windows|rhel [options]'
fi

if [[ ! -f ./aws.config ]] ; then
    exit_with_error 'aws.config not found. Run make inventory first.'
fi

# Remove Windows line endings, which would end up in the values
sed -i 's/\r$//' ./.env
source ./.env

# The inventory reads the first two from the environment, and the AWS SDK reads the third
export AWS_REGION
export BUCKET_NAME
export AWS_CONFIG_FILE="${PWD}/aws.config"

# Drop the OS, so "$@" holds only the ansible-playbook options
shift

echo "Running the $OS playbook..."
ansible-playbook "./playbooks/fetch-${OS}.yml" "$@"

echo 'Done! Fetched checklists are in ./fetched'
