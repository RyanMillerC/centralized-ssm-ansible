#!/bin/bash
#
# Generate the controller's AWS profiles and Ansible inventory from ~/.ansible/accounts.txt:
#   ~/.aws/config                 one AWS profile per spoke account, in a marked block
#   ~/.ansible/inventory/spokes/  one inventory file per spoke account
# The block and the folder are rebuilt from scratch, so removed accounts drop out.
# Everything else in ~/.aws/config and ~/.ansible/inventory is left alone.
#
# Run from the repo root, or with: make inventory
#
# Requires: accounts.txt and inventory/group_vars/all.yml in ~/.ansible (see README.md)
#

set -eo pipefail

ACCOUNTS_FILE="${HOME}/.ansible/accounts.txt"
VARS_FILE="${HOME}/.ansible/inventory/group_vars/all.yml"
SPOKES_DIR="${HOME}/.ansible/inventory/spokes"
AWS_CONFIG="${HOME}/.aws/config"

# The generated profiles go between these lines in AWS_CONFIG
BLOCK_START='# BEGIN centralized-ssm-ansible'
BLOCK_END='# END centralized-ssm-ansible'

SPOKE_ROLE_NAME='CentralizedSSMSpokeAccess'

# These are already Ansible groups, so an account with one of these names would mix its hosts in
RESERVED_GROUPS='all ungrouped windows rhel'

exit_with_error() {
    echo "ERROR: $1" >&2
    exit 1
}

# The line looks like: ansible_aws_ssm_region: us-east-1
AWS_REGION=$(awk '$1 == "ansible_aws_ssm_region:" {print $2}' "$VARS_FILE")
# Remove quotes and Windows line endings, which would end up in the value
AWS_REGION=$(echo "$AWS_REGION" | tr -d "\"'\r")
if [[ -z "$AWS_REGION" ]] ; then
    exit_with_error "ansible_aws_ssm_region is missing. Set it in ${VARS_FILE}."
fi

mkdir -p "${HOME}/.aws"
touch "$AWS_CONFIG"

# Without the end line, removing the old block would delete the rest of the file.
# grep fails when nothing matches, which is fine here
START_COUNT=$(grep -cxF "$BLOCK_START" "$AWS_CONFIG" || true)
END_COUNT=$(grep -cxF "$BLOCK_END" "$AWS_CONFIG" || true)
if [[ "$START_COUNT" != "$END_COUNT" ]] ; then
    exit_with_error "$AWS_CONFIG needs both '$BLOCK_START' and '$BLOCK_END', or neither. Fix it by hand."
fi

PARTITION='aws'
if [[ "$AWS_REGION" == us-gov-* ]] ; then
    PARTITION='aws-us-gov'
fi

# Build here and copy at the end, so a bad line can't leave a partial inventory
WORK_DIR="$(mktemp -d)"
echo "Building in ${WORK_DIR}..."

# Start from the current AWS config, without the block from the last run
sed "/^${BLOCK_START}$/,/^${BLOCK_END}$/d" "$AWS_CONFIG" > "${WORK_DIR}/aws.config"
# If the file doesn't end with a newline, the start line would join the user's last line
if [[ -n "$(tail -c 1 "${WORK_DIR}/aws.config")" ]] ; then
    echo >> "${WORK_DIR}/aws.config"
fi
echo "$BLOCK_START" >> "${WORK_DIR}/aws.config"

ACCOUNTS=$(tr -d '\r' < "$ACCOUNTS_FILE")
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
    sed -e "s/SPOKE_PROFILE/${PROFILE}/g" -e "s/SPOKE_REGION/${AWS_REGION}/g" \
        ./templates/spoke.aws_ec2.yml > "$INVENTORY_FILE"
    cat >> "${WORK_DIR}/aws.config" << EOF
[profile ${PROFILE}]
role_arn = arn:${PARTITION}:iam::${ACCOUNT_ID}:role/${SPOKE_ROLE_NAME}
credential_source = Ec2InstanceMetadata

EOF
    ACCOUNT_COUNT=$((ACCOUNT_COUNT + 1))
done <<< "$ACCOUNTS"

if [[ "$ACCOUNT_COUNT" -eq 0 ]] ; then
    exit_with_error 'accounts.txt: no accounts to target.'
fi

echo "$BLOCK_END" >> "${WORK_DIR}/aws.config"

mkdir -p "$SPOKES_DIR"
rm -f "$SPOKES_DIR"/*.aws_ec2.yml
cp "$WORK_DIR"/*.aws_ec2.yml "$SPOKES_DIR"
cp "${WORK_DIR}/aws.config" "$AWS_CONFIG"
rm -rf "$WORK_DIR"

echo "Done! Spoke accounts written to $AWS_CONFIG and ${SPOKES_DIR}: $ACCOUNT_COUNT"
echo 'Next: ansible-playbook playbooks/fetch-windows.yml or playbooks/fetch-rhel.yml'
