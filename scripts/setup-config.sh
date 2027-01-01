#!/bin/bash
#
# Pull the private config repo and copy its files into this checkout on the controller,
# then generate the AWS profiles and inventory from them.
#
# Run from the repo root, or with: make config
#
# Requires: git, with access to the private config repo
#

set -eo pipefail

CONFIG_REPO_URL='https://gitlab.example.com/CHANGE-ME/ansible-ssm-config.git'

# The private config repo is cloned here
CONFIG_DIR="${HOME}/ansible-ssm-config"

exit_with_error() {
    echo "ERROR: $1" >&2
    exit 1
}

# Pre-flight checks
if [[ ! -f ./scripts/generate-inventory.sh ]] ; then
    exit_with_error './scripts/generate-inventory.sh not found. Run this from the repo root.'
fi

if [[ -d "$CONFIG_DIR" ]] ; then
    echo "Updating ${CONFIG_DIR}..."
    git -C "$CONFIG_DIR" pull --ff-only
else
    echo "Cloning ${CONFIG_REPO_URL}..."
    git clone "$CONFIG_REPO_URL" "$CONFIG_DIR"
fi

echo 'Copying accounts.txt and .env...'
cp "${CONFIG_DIR}/accounts.txt" ./
cp "${CONFIG_DIR}/.env" ./

./scripts/generate-inventory.sh
