# centralized-ssm-ansible

Generate a compliance checklist on Windows and RHEL EC2 instances and copy it back over `aws_ssm`,
through a central S3 transfer bucket. The checklist step is a stub that writes a random string.

The repo holds no environment values. The deploy machine reads `.env` (from `env.example`), and the
controller reads these files, however you choose to manage them:

| File | Holds |
|---|---|
| `~/.ansible/inventory/group_vars/all.yml` | region and transfer bucket, written by you |
| `~/.ansible/accounts.txt` | AWS accounts to target, written by you |
| `~/.aws/config` | an AWS profile per account, generated |
| `~/.ansible/inventory/spokes/` | an EC2 inventory file per account, generated |

Setup commands run through `make`, so install it first (Git Bash on Windows doesn't include it).

## Before you start
- **Controller:** a RHEL 9 AMI, and a subnet and security group that allow SSH in and HTTPS out to
  AWS, GitHub, PyPI, Ansible Galaxy and the RHEL repos.
- **Targets:** each instance must already be managed by SSM (agent running, and permissions such as
  `AmazonSSMManagedInstanceCore`) and reach S3 over HTTPS. The spoke stack doesn't set this up.

## Steps
1. On a machine with `make`, the AWS CLI and admin profiles for the hub and each spoke account,
   deploy the hub stack (transfer bucket, controller role and instance) and one spoke role per account:
   ```
   git clone https://github.com/RyanMillerC/centralized-ssm-ansible.git && cd centralized-ssm-ansible
   cp env.example .env   # fill it in
   export AWS_REGION=us-east-1   # where to deploy; every make up and make down needs it
   make up
   ```
   To update existing stacks, run `make up` again; no `make down` needed. Changing the controller's
   AMI, subnet or key pair in `.env` replaces the instance and everything on it. Keep a copy of the
   two files you write, then redo steps 2 to 4.
2. Log in to the controller (`make up` prints its instance ID) and bootstrap it as root.
   This installs git, ansible-core, boto3, the Session Manager plugin and the collections,
   and creates the `ansible` user (no sudo):
   ```
   curl -fsSLo /root/bootstrap-controller.sh https://raw.githubusercontent.com/RyanMillerC/centralized-ssm-ansible/main/scripts/bootstrap-controller.sh && bash /root/bootstrap-controller.sh
   ```
   Switch to that user, clone the repo and make the config folders:
   ```
   sudo su -l ansible
   git clone https://github.com/RyanMillerC/centralized-ssm-ansible.git && cd centralized-ssm-ansible
   mkdir -p ~/.ansible/inventory/group_vars
   ```
3. In the management account (CloudShell works), list the organization's accounts:
   ```
   aws organizations list-accounts --query "Accounts[?State=='ACTIVE'].[Name,Id]" --output text > accounts.txt
   ```
   Delete every account without the spoke role (management, hub...), or its failed login stops the
   run. Save the file on the controller as `~ansible/.ansible/accounts.txt`.
4. As `ansible`, create `~/.ansible/inventory/group_vars/all.yml` with the lines `make up` printed:
   ```
   ansible_aws_ssm_region: us-east-1
   ansible_aws_ssm_bucket_name: change-me-transfer-bucket
   ```
   Then generate the AWS profiles and inventory. Rerun this when either file changes:
   ```
   make inventory
   ```
   Only a marked block in `~/.aws/config` is replaced; your other profiles stay.
   Running instances are found at run time and grouped into `windows` or `rhel`. RHEL is recognized
   only on AMIs billed through AWS; bring-your-own-subscription hosts are skipped for now.
   RHEL targets need Python 3.9+ and `curl`.
5. As `ansible`, run the playbooks from the repo root, where `ansible.cfg` sets the inventory.
   They write `fetched/<instance-id>-checklist.txt`:
   ```
   ansible-playbook playbooks/fetch-windows.yml
   ansible-playbook playbooks/fetch-rhel.yml
   ```
   Add `--list-hosts` to see which hosts a playbook would target, without connecting, or
   `--limit spoke_account_a` to run on one account.
6. Tear down from the step 1 machine with `make down`. Run it after a failed `up` too.
