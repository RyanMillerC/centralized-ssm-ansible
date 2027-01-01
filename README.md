# centralized-ssm-ansible

Generate a compliance checklist on Windows and RHEL EC2 instances and copy it back over `aws_ssm`,
through a central S3 bucket. The checklist step is a stub that writes a random string.

All environment values live in two gitignored files: `.env` (from `env.example`) and `accounts.txt`,
the list of AWS accounts. The controller's AWS profiles and inventory are generated from them.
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
3. In the management account (CloudShell works), list the organization's accounts:
   ```
   aws organizations list-accounts --query "Accounts[?State=='ACTIVE'].[Name,Id]" --output text > accounts.txt
   ```
   Save it in your private config repo next to `.env`. In `.env`, set `EXCLUDE_ACCOUNTS` to every
   account without the spoke role. Rerun this when accounts are added.
4. As `ansible`, set `CONFIG_REPO_URL` in `scripts/setup-config.sh`, then pull both files and generate
   the AWS profiles and inventory:
   ```
   make config
   ```
   Without a config repo, copy both files into this checkout and run `make inventory`.
   Running instances are found at run time and grouped into `windows` or `rhel`. RHEL is recognized
   only on AMIs billed through AWS; bring-your-own-subscription hosts are skipped for now.
   RHEL targets need Python 3.9+ and `curl`.
5. Run it as `ansible`. It writes `fetched/<instance-id>-checklist.txt`:
   ```
   make run-windows   # loads .env; extra args: make run-windows ARGS="-v --limit spoke_account_a"
   make run-rhel
   ```
   To see which hosts it would target, without connecting: `make run-rhel ARGS=--list-hosts`.
6. Tear down from the step 1 machine with `make down`. Run it after a failed `up` too.
