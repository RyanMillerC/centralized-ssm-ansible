# centralized-ssm-ansible

Generate a compliance checklist on Windows and RHEL EC2 instances and copy it back over `aws_ssm`,
through a central S3 bucket. The checklist step is a stub that writes a random string.

All environment values live in gitignored files: `.env` (from `env.example`), `inventory.yml`
(from `inventory.example.yml`) and, on the controller, the AWS profiles. Nothing else needs editing.
Commands run through `make`, so install it first (Git Bash on Windows doesn't include it).

## Steps
1. On a machine with `make`, the AWS CLI and admin profiles for the hub and each spoke account,
   deploy the hub stack (bucket, controller role and instance) and one spoke role per account:
   ```
   git clone https://github.com/RyanMillerC/centralized-ssm-ansible.git && cd centralized-ssm-ansible
   cp env.example .env   # fill it in
   make up
   ```
   To update existing stacks, run `make up` again; no `make down` needed. Changing the controller's
   AMI, subnet or key pair in `.env` replaces the instance, so bootstrap it again (step 2).
2. Log in to the controller (stack output `ControllerInstanceId`) and bootstrap it as root.
   This installs git, ansible-core, boto3, the Session Manager plugin and the collections,
   and creates the `ansible` user (no sudo):
   ```
   curl -fsSLo /root/bootstrap-controller.sh https://raw.githubusercontent.com/RyanMillerC/centralized-ssm-ansible/main/scripts/bootstrap-controller.sh && bash /root/bootstrap-controller.sh
   ```
   Switch to that user and clone the repo:
   ```
   sudo su -l ansible
   git clone https://github.com/RyanMillerC/centralized-ssm-ansible.git && cd centralized-ssm-ansible
   ```
   Pull `.env`, `inventory.yml` and `aws.config` from your private config repo
   (set `CONFIG_REPO_URL` in `scripts/setup-config.sh` first):
   ```
   make config
   ```
   Without one, copy `.env` over and `cp inventory.example.yml inventory.yml`, then replace
   the stub values: one group per spoke, with its profile and instance IDs, then list each
   instance under `windows` or `rhel` too. RHEL targets need Python 3.9+ and `curl`.
3. As `ansible`, put a profile per spoke in `~/.aws/config`, or in the repo's `aws.config`
   with `AWS_CONFIG_FILE` set in `.env` (see `env.example`):
   ```
   [profile spoke_account_a]
   # GovCloud
   role_arn = arn:aws-us-gov:iam::<account-id>:role/CentralizedSSMSpokeAccess
   # Commercial
   # role_arn = arn:aws:iam::<account-id>:role/CentralizedSSMSpokeAccess
   credential_source = Ec2InstanceMetadata
   ```
4. Run it as `ansible`. It writes `fetched/<instance-id>-checklist.txt`:
   ```
   make run-windows   # loads .env; extra args: make run-windows ARGS="-v --limit spoke_account_a"
   make run-rhel
   ```
5. Tear down from the step 1 machine with `make down`. Run it after a failed `up` too.
