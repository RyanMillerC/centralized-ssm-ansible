#!/usr/bin/env bash
# Stand up or tear down the POC stacks: scripts/deploy.sh up|down (or make up / make down)
# Settings come from .env (see env.example), and AWS_REGION from the environment.
set -euo pipefail
cd "$(dirname "$0")/.."
# set -a exports the values, so aws still sees AWS_REGION if it is set in .env
# tr -d '\r' throughout: a Windows-edited .env and Windows aws.exe output end lines with CRLF
if [ -f .env ]; then set -a; eval "$(tr -d '\r' < .env)"; set +a; fi

for name in AWS_REGION ORG_ID TRANSFER_BUCKET_NAME SPOKE_PROFILES CONTROLLER_AMI_ID CONTROLLER_SUBNET_ID CONTROLLER_SG_ID CONTROLLER_KEY_NAME \
  CONTROLLER_INSTANCE_TYPE CONTROLLER_NAME TAGS; do
  : "${!name:?set $name (see README.md step 1)}"
done
HUB_STACK=centralized-ssm-hub
SPOKE_STACK=centralized-ssm-spoke
# Both are comma-separated, so values may hold spaces but not commas
IFS=, read -ra spoke_profiles <<< "$SPOKE_PROFILES"
IFS=, read -ra stack_tags <<< "$TAGS"

# aws_as <profile or empty> <aws args...>
aws_as() { local profile=$1; shift; aws ${profile:+--profile "$profile"} "$@"; }
hub() { aws_as "${HUB_PROFILE:-}" "$@"; }

up() {
  echo "Deploying hub stack $HUB_STACK (${HUB_PROFILE:-default profile})"
  hub cloudformation deploy \
    --stack-name "$HUB_STACK" \
    --template-file cloudformation/ssm-hub.yml \
    --capabilities CAPABILITY_NAMED_IAM \
    --no-fail-on-empty-changeset \
    --parameter-overrides \
      OrgId="$ORG_ID" \
      TransferBucketName="$TRANSFER_BUCKET_NAME" \
      ControllerAmiId="$CONTROLLER_AMI_ID" \
      ControllerSubnetId="$CONTROLLER_SUBNET_ID" \
      ControllerSecurityGroupId="$CONTROLLER_SG_ID" \
      ControllerKeyName="$CONTROLLER_KEY_NAME" \
      ControllerInstanceType="$CONTROLLER_INSTANCE_TYPE" \
      ControllerName="$CONTROLLER_NAME" \
    --tags "${stack_tags[@]}"

  local controller_arn
  controller_arn=$(hub cloudformation describe-stacks \
    --stack-name "$HUB_STACK" \
    --query "Stacks[0].Outputs[?OutputKey=='ControllerRoleArn'].OutputValue" \
    --output text | tr -d '\r')

  for profile in "${spoke_profiles[@]}"; do
    echo "Deploying spoke stack $SPOKE_STACK ($profile)"
    aws_as "$profile" cloudformation deploy \
      --stack-name "$SPOKE_STACK" \
      --template-file cloudformation/ssm-spoke.yml \
      --capabilities CAPABILITY_NAMED_IAM \
      --no-fail-on-empty-changeset \
      --parameter-overrides \
        ControllerPrincipalArn="$controller_arn" \
        TransferBucketName="$TRANSFER_BUCKET_NAME" \
      --tags "${stack_tags[@]}"
  done

  local controller_id
  controller_id=$(hub cloudformation describe-stacks \
    --stack-name "$HUB_STACK" \
    --query "Stacks[0].Outputs[?OutputKey=='ControllerInstanceId'].OutputValue" \
    --output text | tr -d '\r')
  cat << EOF
Done: hub and spoke stacks deployed
Next: bootstrap the controller, $controller_id (README step 2).
Its ~/.ansible/inventory/group_vars/all.yml (README step 4):

ansible_aws_ssm_region: $AWS_REGION
ansible_aws_ssm_bucket_name: $TRANSFER_BUCKET_NAME
EOF
}

down() {
  for profile in "${spoke_profiles[@]}"; do
    echo "Deleting spoke stack $SPOKE_STACK ($profile)"
    aws_as "$profile" cloudformation delete-stack --stack-name "$SPOKE_STACK"
    aws_as "$profile" cloudformation wait stack-delete-complete --stack-name "$SPOKE_STACK"
  done

  # a non-empty bucket blocks stack deletion, and the plugin can leave objects behind.
  # Only empty it when this stack created it: after a failed up caused by a name clash,
  # the bucket belongs to someone else (and the failed stack still exists).
  bucket_status=$(hub cloudformation describe-stack-resource --stack-name "$HUB_STACK" \
    --logical-resource-id TransferBucket --query StackResourceDetail.ResourceStatus --output text 2>/dev/null | tr -d '\r' || true)
  if [[ $bucket_status == CREATE_COMPLETE || $bucket_status == UPDATE_COMPLETE ]]; then
    echo "Emptying transfer bucket $TRANSFER_BUCKET_NAME"
    hub s3 rm "s3://$TRANSFER_BUCKET_NAME" --recursive
  fi

  echo "Deleting hub stack $HUB_STACK (${HUB_PROFILE:-default profile})"
  hub cloudformation delete-stack --stack-name "$HUB_STACK"
  hub cloudformation wait stack-delete-complete --stack-name "$HUB_STACK"
  echo "Done: all stacks deleted"
}

case ${1:-} in
  up) up ;;
  down) down ;;
  *) echo "usage: $0 up|down" >&2; exit 2 ;;
esac
