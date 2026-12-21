#!/usr/bin/env bash
# Pull the private config repo and copy its files into this checkout on the controller.
set -euo pipefail

CONFIG_REPO_URL="https://gitlab.example.com/CHANGE-ME/ansible-ssm-config.git"
CONFIG_DIR=~/ansible-ssm-config
REPO_DIR=~/centralized-ssm-ansible

if [ -d "$CONFIG_DIR" ]; then
  git -C "$CONFIG_DIR" pull --ff-only
else
  git clone "$CONFIG_REPO_URL" "$CONFIG_DIR"
fi

cp "$CONFIG_DIR/inventory.yml" "$REPO_DIR/"
cp "$CONFIG_DIR/.env" "$REPO_DIR/"
cp "$CONFIG_DIR/aws.config" "$REPO_DIR/"
