#!/usr/bin/env bash
# Prepare a RHEL 9 controller: git, make, vim and Python from dnf, ansible-core and boto3 in a
# venv, the Session Manager plugin, the Ansible collections and an unprivileged
# ansible user to run them. Run as root, before the repo is cloned.
set -euo pipefail
# STIG gives root umask 0077, which hides the venv and collections from the ansible user.
umask 022

# Tested together. The patch below fits only this amazon.aws, and a newer one can fail the run.
ANSIBLE_CORE_VERSION='2.21.7'  # the last series that runs on Python 3.12
BOTO3_VERSION='1.45.11'
AMAZON_AWS_VERSION='12.2.0'
ANSIBLE_WINDOWS_VERSION='3.10.0'

# --- fapolicyd (STIG) ---
# Its trust filter excludes /usr/share, so git's Perl sample hooks are untrusted and
# git clone fails copying them. Let only git read its own templates.
# pip-installed Python and collections are not RPM-trusted either, so allow those two
# trees; numbered below 41-shared-obj so their compiled libraries load too.
# Before the venv: pip itself runs from it.
if [[ -d /etc/fapolicyd/rules.d ]]; then
  cat > /etc/fapolicyd/rules.d/65-git-templates.rules <<'RULES'
allow perm=open exe=/usr/bin/git : dir=/usr/share/git-core/templates/
RULES
  cat > /etc/fapolicyd/rules.d/35-ansible.rules <<'RULES'
allow perm=any all : dir=/opt/ansible/
allow perm=any all : dir=/usr/share/ansible/collections/
RULES
  systemctl restart fapolicyd
fi

# --- Ansible ---
# RHEL 9's ansible-core (2.14) is too old for amazon.aws 12 and ships no boto3,
# so run current ansible-core from a venv instead.
dnf install -y git make python3.12 vim  # git also applies the amazon.aws patch
python3.12 -m venv /opt/ansible
/opt/ansible/bin/pip install "ansible-core==${ANSIBLE_CORE_VERSION}" "boto3==${BOTO3_VERSION}"
# Not /usr/local/bin: sudo's secure_path leaves it off PATH for `sudo -iu ansible`.
echo 'PATH=/opt/ansible/bin:$PATH' > /etc/profile.d/ansible.sh
# amazon.aws: the Windows transfer path (presigned URLs, no S3 rights on instances)
# was checked on 12.2.0. ansible.windows: fetch uses its win_stat and slurp.
# System path (on Ansible's default search path), so every user sees them. Search
# only it: galaxy skips collections found anywhere, such as root's ~/.ansible.
ANSIBLE_COLLECTIONS_PATH=/usr/share/ansible/collections \
  /opt/ansible/bin/ansible-galaxy collection install -p /usr/share/ansible/collections \
  "amazon.aws:${AMAZON_AWS_VERSION}" \
  "ansible.windows:${ANSIBLE_WINDOWS_VERSION}"

# amazon.aws 12.2.0 uploads each Windows command script to S3 without the bucket's
# SSE setting, so an SCP that requires AES256 denies every Windows command. Patch it
# until upstream fixes it. Skip when already applied (rerun); fail if it no longer fits.
amazon_aws_dir=/usr/share/ansible/collections/ansible_collections/amazon/aws
windows_sse_patch="$(cat <<'PATCH'
diff --git a/plugins/connection/aws_ssm.py b/plugins/connection/aws_ssm.py
index d657552..2f26e4b 100644
--- a/plugins/connection/aws_ssm.py
+++ b/plugins/connection/aws_ssm.py
@@ -386,6 +386,7 @@ from ansible_collections.amazon.aws.plugins.module_utils.s3 import get_bucket_re
 from ansible_collections.amazon.aws.plugins.plugin_utils.connection import AWSConnectionBase
 from ansible_collections.amazon.aws.plugins.plugin_utils.retries import AWSConnectionRetry
 from ansible_collections.amazon.aws.plugins.plugin_utils.s3 import escape_path
+from ansible_collections.amazon.aws.plugins.plugin_utils.s3 import generate_encryption_settings
 from ansible_collections.amazon.aws.plugins.plugin_utils.ssm.common import CommandResult
 from ansible_collections.amazon.aws.plugins.plugin_utils.ssm.common import generate_mark
 from ansible_collections.amazon.aws.plugins.plugin_utils.ssm.filetransfermanager import FileTransferManager
@@ -503,6 +504,9 @@ class Connection(AWSConnectionBase):
                 instance_id=self.instance_id,
                 bucket_name=self.get_option("bucket_name"),
                 verbosity_display=self.verbosity_display,
+                put_args=generate_encryption_settings(
+                    self.get_option("bucket_sse_mode"), self.get_option("bucket_sse_kms_key_id")
+                )[0],
             )
         return self._windows_executor
 
diff --git a/plugins/plugin_utils/ssm/windows_executor.py b/plugins/plugin_utils/ssm/windows_executor.py
index 5cc2caf..11f7c77 100644
--- a/plugins/plugin_utils/ssm/windows_executor.py
+++ b/plugins/plugin_utils/ssm/windows_executor.py
@@ -54,6 +54,7 @@ class WindowsCommandExecutor:
         instance_id: str,
         bucket_name: str,
         verbosity_display: Callable[[int, str], None],
+        put_args: Optional[dict] = None,
     ) -> None:
         """
         Initialise the WindowsCommandExecutor.
@@ -65,6 +66,7 @@ class WindowsCommandExecutor:
         :param instance_id: EC2 instance ID (used for S3 key prefixes)
         :param bucket_name: S3 bucket name for temporary command storage
         :param verbosity_display: Function for logging at different verbosity levels
+        :param put_args: Extra put_object arguments, such as server-side encryption settings
         """
         self._s3_client = s3_client
         self._s3_manager = s3_manager
@@ -73,6 +75,7 @@ class WindowsCommandExecutor:
         self._instance_id = instance_id
         self._bucket_name = bucket_name
         self._verbosity_display = verbosity_display
+        self._put_args = put_args or {}
 
     def execute(self, cmd: str, in_data: Optional[bytes], mark_begin: str, mark_end: str) -> tuple[int, str, str]:
         """
@@ -194,6 +197,7 @@ class WindowsCommandExecutor:
             Key=s3_key,
             Body=script_bytes,
             ContentType="text/plain; charset=utf-8",
+            **self._put_args,
         )
         self._verbosity_display(4, f"EXEC_VIA_S3: Uploaded {len(script_bytes)} bytes to S3")
 
@@ -226,6 +230,7 @@ class WindowsCommandExecutor:
             Key=stdin_key,
             Body=in_data,
             ContentType="text/plain; charset=utf-8",
+            **self._put_args,
         )
 
         stdin_url = self._s3_manager.get_url("get_object", self._bucket_name, stdin_key, "GET")
PATCH
)"
if git -C "$amazon_aws_dir" apply --reverse --check <<<"$windows_sse_patch" 2>/dev/null; then
  echo "amazon.aws Windows SSE patch already applied"
else
  git -C "$amazon_aws_dir" apply <<<"$windows_sse_patch"
fi

# --- Ansible user (no sudo) ---
id ansible &>/dev/null || useradd --create-home ansible

# --- Session Manager plugin ---
# The RPM has no embedded signature, only a detached .sig, so hardened hosts
# (localpkg_gpgcheck=1) reject it. Verify the .sig with gpg, then skip dnf's check.
plugin_url="https://s3.amazonaws.com/session-manager-downloads/plugin/latest/linux_64bit/session-manager-plugin.rpm"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
export GNUPGHOME="$work_dir/gnupg"
mkdir -m 700 "$GNUPGHOME"

# https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-linux-verify-signature.html
# Fingerprint: 7959 6371 24CE 093A D501 D47A 2C4D 4AFF 6F67 57EE
gpg --batch --quiet --import <<'EOF'
-----BEGIN PGP PUBLIC KEY BLOCK-----

mFIEZ5ERQxMIKoZIzj0DAQcCAwQjuZy+IjFoYg57sLTGhF3aZLBaGpzB+gY6j7Ix
P7NqbpXyjVj8a+dy79gSd64OEaMxUb7vw/jug+CfRXwVGRMNtIBBV1MgU1NNIFNl
c3Npb24gTWFuYWdlciA8c2Vzc2lvbi1tYW5hZ2VyLXBsdWdpbi1zaWduZXJAYW1h
em9uLmNvbT4gKEFXUyBTeXN0ZW1zIE1hbmFnZXIgU2Vzc2lvbiBNYW5hZ2VyIFBs
dWdpbiBMaW51eCBTaWduZXIgS2V5KYkBAAQQEwgAqAUCZ5ERQ4EcQVdTIFNTTSBT
ZXNzaW9uIE1hbmFnZXIgPHNlc3Npb24tbWFuYWdlci1wbHVnaW4tc2lnbmVyQGFt
YXpvbi5jb20+IChBV1MgU3lzdGVtcyBNYW5hZ2VyIFNlc3Npb24gTWFuYWdlciBQ
bHVnaW4gTGludXggU2lnbmVyIEtleSkWIQR5WWNxJM4JOtUB1HosTUr/b2dX7gIe
AwIbAwIVCAAKCRAsTUr/b2dX7rO1AQCa1kig3lQ78W/QHGU76uHx3XAyv0tfpE9U
oQBCIwFLSgEA3PDHt3lZ+s6m9JLGJsy+Cp5ZFzpiF6RgluR/2gA861M=
=2DQm
-----END PGP PUBLIC KEY BLOCK-----
EOF

curl -fsSL -o "$work_dir/plugin.rpm" "$plugin_url"
curl -fsSL -o "$work_dir/plugin.rpm.sig" "$plugin_url.sig"
gpg --batch --verify "$work_dir/plugin.rpm.sig" "$work_dir/plugin.rpm"
dnf install -y --nogpgcheck "$work_dir/plugin.rpm"

# --- Check ---
/opt/ansible/bin/ansible --version | head -1
/usr/local/bin/session-manager-plugin --version
