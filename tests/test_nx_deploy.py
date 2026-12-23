"""Exercise `nx deploy` (scripts/nx.sh) against a fake ssh."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from _helpers import ROOT, write_executable

# Logs the remote command, then behaves like a login shell or, with
# RESTRICTED=1, like a key with a forced command (it ignores what was asked).
FAKE_SSH = r"""
while [ "$#" -gt 0 ]; do
  case "$1" in -o) shift 2 ;; -t) shift ;; *) break ;; esac
done
target=$1; shift
echo "$target: $*" >> "$LOG"
if [ "${RESTRICTED:-0}" = 1 ]; then echo "confirmed"; exit 0; fi
case "$*" in
  "echo nx-shell") echo nx-shell ;;
  "test -e /run/nixos-deploy-pending") [ -z "${SSH_ERROR:-}" ] || exit 255; [ "${PENDING:-0}" = 1 ] ;;
esac
"""


class NxDeployTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.log = self.root / "log"
        self.log.touch()
        write_executable(self.bin / "ssh", FAKE_SSH)
        prelude = ("host=vps\nkind=nixos\ntargets='homeserver vps'\n"
                   f"remote=git+ssh://example/repo\nrepo={self.root}\n")
        write_executable(self.bin / "nx", prelude + (ROOT / "scripts/nx.sh").read_text())

    def deploy(self, *args, **env):
        environment = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", LOG=str(self.log), **env)
        result = subprocess.run([str(self.bin / "nx"), "deploy", *args], env=environment,
                                text=True, capture_output=True)
        return result, self.log.read_text().splitlines()

    def test_restricted_key_fails_without_deploying_another_ref(self):
        # The forced command used to run instead of nixos-deploy, and nx still
        # reported success.
        result, calls = self.deploy("homeserver", "main", RESTRICTED="1")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("restricted SSH key", result.stderr)
        self.assertEqual(calls, ["homeserver: echo nx-shell"])

    def test_restricted_peer_key_starts_the_upgrade_to_validated(self):
        # The other server's key only offers the `deploy` verb of nixos-deploy-peer.
        result, calls = self.deploy("homeserver", RESTRICTED="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls, ["homeserver: echo nx-shell", "homeserver: deploy"])

    def test_deploys_validated_and_confirms_from_a_new_connection(self):
        result, calls = self.deploy("homeserver", PENDING="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls, [
            "homeserver: echo nx-shell",
            "homeserver: sudo nixos-deploy 'git+ssh://example/repo?ref=validated#homeserver'",
            "homeserver: test -e /run/nixos-deploy-pending",
            "homeserver: sudo nixos-deploy-confirm",
        ])

    def test_no_confirmation_when_nothing_is_pending(self):
        result, calls = self.deploy("homeserver", "main")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("homeserver: sudo nixos-deploy 'git+ssh://example/repo?ref=main#homeserver'", calls)
        self.assertNotIn("homeserver: sudo nixos-deploy-confirm", calls)

    def test_failed_connection_cannot_report_success(self):
        result, calls = self.deploy("homeserver", SSH_ERROR="1")
        self.assertEqual(result.returncode, 255)
        self.assertIn("could not verify deployment", result.stderr)
        self.assertNotIn("homeserver: sudo nixos-deploy-confirm", calls)

    def test_unknown_host_is_refused(self):
        result, calls = self.deploy("macbook")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(calls, [])


if __name__ == "__main__":
    unittest.main()
