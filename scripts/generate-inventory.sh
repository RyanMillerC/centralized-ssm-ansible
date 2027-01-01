#!/bin/bash
#
# Generate the controller's AWS profiles and Ansible inventory from accounts.txt:
#   ./aws.config                       one AWS profile per spoke account
#   ./inventory/<profile>.aws_ec2.yml  one inventory file per spoke account
# Both are rebuilt from scratch, so removed accounts drop out.
#
# Run from the repo root, or with: make inventory
#
# Requires: .env and accounts.txt in the repo root (see README.md)
#

set -eo pipefail

SPOKE_ROLE_NAME='CentralizedSSMSpokeAccess'

# These are already Ansible groups, so an account with one of these names would mix its hosts in
RESERVED_GROUPS='all ungrouped windows rhel'

exit_with_error() {
    echo "ERROR: $1" >&2
    exit 1
}

# Remove Windows line endings, which would end up in the values
sed -i 's/\r$//' ./.env
source ./.env

if [[ -z "$AWS_REGION" ]] ; then
    exit_with_error 'AWS_REGION is missing. Set it in .env.'
fi

PARTITION='aws'
if [[ "$AWS_REGION" == us-gov-* ]] ; then
    PARTITION='aws-us-gov'
fi

# Build here and copy at the end, so a bad line can't leave a partial inventory
WORK_DIR="$(mktemp -d)"
echo "Building in ${WORK_DIR}..."

ACCOUNTS=$(tr -d '\r' < ./accounts.txt)
ACCOUNT_COUNT=0

# Each line is a name, which can contain spaces, then an ID: Prod - East    123456789012
while read -r LINE ; do
    if [[ -z "$LINE" ]] ; then
        continue
    fi

    # The ID is the last word on the line, and the name is everything before it
    ACCOUNT_ID=$(echo "$LINE" | awk '{print $NF}')
    ACCOUNT_NAME="${LINE%"$ACCOUNT_ID"}"
    if [[ ! "$ACCOUNT_ID" =~ ^[0-9]{12}$ || -z "$ACCOUNT_NAME" ]] ; then
        exit_with_error "accounts.txt: expected a name and a 12-digit ID, got: $LINE"
    fi

    # The spaces make it match whole IDs in the space-separated list
    if [[ " $EXCLUDE_ACCOUNTS " == *" $ACCOUNT_ID "* ]] ; then
        echo "Skipping ${ACCOUNT_ID}, listed in EXCLUDE_ACCOUNTS..."
        continue
    fi

    # Ansible group names allow only letters, digits and underscores:
    # "Prod - East (old)" -> "prod - east (old)" -> "prod_east_old_" -> "prod_east_old"
    PROFILE=$(echo "$ACCOUNT_NAME" | tr '[:upper:]' '[:lower:]')
    # LC_ALL=C makes a-z mean plain letters only, so accented ones are replaced too
    PROFILE=$(echo "$PROFILE" | LC_ALL=C sed -E 's/[^a-z0-9]+/_/g')
    PROFILE=$(echo "$PROFILE" | sed -e 's/^_//' -e 's/_$//')

    # They can't start with a digit either
    if [[ ! "$PROFILE" =~ ^[a-z] ]] ; then
        PROFILE="account_${PROFILE}"
    fi

    if [[ " $RESERVED_GROUPS " == *" $PROFILE "* ]] ; then
        exit_with_error "accounts.txt: $ACCOUNT_NAME maps to the reserved group ${PROFILE}. Rename it."
    fi

    INVENTORY_FILE="${WORK_DIR}/${PROFILE}.aws_ec2.yml"
    if [[ -f "$INVENTORY_FILE" ]] ; then
        exit_with_error "accounts.txt: two accounts map to the profile name ${PROFILE}. Rename one."
    fi

    echo "Generating ${PROFILE}..."
    sed "s/SPOKE_PROFILE/${PROFILE}/g" ./templates/spoke.aws_ec2.yml > "$INVENTORY_FILE"
    cat >> "${WORK_DIR}/aws.config" << EOF
[profile ${PROFILE}]
role_arn = arn:${PARTITION}:iam::${ACCOUNT_ID}:role/${SPOKE_ROLE_NAME}
credential_source = Ec2InstanceMetadata

EOF
    ACCOUNT_COUNT=$((ACCOUNT_COUNT + 1))
done <<< "$ACCOUNTS"

if [[ "$ACCOUNT_COUNT" -eq 0 ]] ; then
    exit_with_error 'accounts.txt: no accounts left to target. Check it and EXCLUDE_ACCOUNTS in .env.'
fi

rm -f ./inventory/*.aws_ec2.yml
cp "$WORK_DIR"/*.aws_ec2.yml ./inventory/
cp "${WORK_DIR}/aws.config" ./aws.config
rm -rf "$WORK_DIR"

echo "Done! Spoke accounts written to ./aws.config and ./inventory: $ACCOUNT_COUNT"
echo 'Next: make run-windows or make run-rhel'
