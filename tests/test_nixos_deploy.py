"""Exercise the actual shell scripts against isolated profiles and fake systemd."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from _helpers import ROOT, write_executable


class DeploymentTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        # macOS aliases /var to /private/var; compare canonical paths everywhere.
        self.root = Path(self.tmp.name).resolve()
        self.run = self.root / "run"
        self.nixvar = self.root / "nixvar"
        self.bin = self.root / "bin"
        for p in [self.run / "lock", self.nixvar / "nix/profiles", self.nixvar / "nix/gcroots", self.bin]:
            p.mkdir(parents=True)
        self.log = self.root / "log"
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", LOG=str(self.log))
        self.old = self.root / "old"
        self.new = self.root / "new"
        for p in [self.old, self.new]:
            (p / "bin").mkdir(parents=True)
            self.executable(p / "bin/switch-to-configuration", f'ln -sfn "{p}" "{self.run}/current-system"\necho activate-{p.name} >> "$LOG"')
        self.profile = self.nixvar / "nix/profiles/system"
        self.profile.symlink_to(self.old)
        (self.run / "current-system").symlink_to(self.old)
        self.executable(self.bin / "nix", f'echo build >> "$LOG"\nif [ "${{BUILD_FAIL:-0}}" = 1 ]; then exit 1; fi\necho "{self.new}"')
        self.executable(self.bin / "nix-env", 'echo profile >> "$LOG"\nln -sfn "$4" "$2"')
        self.executable(self.bin / "systemd-run", 'echo arm-timer >> "$LOG"\n[ "${TIMER_FAIL:-0}" != 1 ]')
        self.executable(self.bin / "systemctl", 'echo "systemctl $*" >> "$LOG"')
        self.executable(self.bin / "nixos-deploy-snapshot", 'echo snapshot >> "$LOG"\n[ "${SNAPSHOT_FAIL:-0}" != 1 ]')
        # The peer server opens a new connection back and confirms, unless unreachable.
        self.executable(self.bin / "nixos-deploy-witness", 'echo witness >> "$LOG"\n[ "${PEER_DOWN:-0}" != 1 ]\nnixos-deploy-confirm --auto')
        self.executable(self.bin / "sleep", 'exit 0')
        # Tests focus on deployment state transitions; Linux supplies real flock.
        if os.uname().sysname != "Linux":
            self.executable(self.bin / "flock", 'exit 0')
        script = (ROOT / "scripts/deploy/nixos-deploy.sh").read_text()
        script = script.replace("/nix/var/", "@NIXVAR@/").replace("/run/", "@RUN@/")
        script = script.replace("@NIXVAR@", str(self.nixvar)).replace("@RUN@", str(self.run))
        self.executable(self.bin / "nixos-deploy", script)
        for alias in ["nixos-deploy-confirm", "nixos-deploy-rollback"]:
            (self.bin / alias).symlink_to("nixos-deploy")

    def executable(self, path, content):
        write_executable(path, content)

    def call(self, name, *args, **env):
        return subprocess.run([str(self.bin / name), *args], env=dict(self.env, **env),
                              text=True, capture_output=True)

    def test_build_happens_before_timer_and_manual_needs_manual_confirmation(self):
        result = self.call("nixos-deploy")
        self.assertEqual(result.returncode, 0, result.stderr)
        log = self.log.read_text()
        self.assertLess(log.index("build"), log.index("snapshot"))
        self.assertLess(log.index("snapshot"), log.index("arm-timer"))
        self.assertTrue((self.run / "nixos-deploy-pending").exists())
        self.assertEqual(self.call("nixos-deploy-confirm", "--auto").returncode, 0)
        self.assertTrue((self.run / "nixos-deploy-pending").exists())
        self.assertEqual(self.call("nixos-deploy-confirm").returncode, 0)
        self.assertFalse((self.run / "nixos-deploy-pending").exists())

    def test_failed_build_never_arms_timer_or_changes_profile(self):
        result = self.call("nixos-deploy", BUILD_FAIL="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("arm-timer", self.log.read_text())
        self.assertEqual(self.profile.resolve(), self.old)

    def test_failed_snapshot_cancels_before_anything_changes(self):
        result = self.call("nixos-deploy", SNAPSHOT_FAIL="1")
        self.assertNotEqual(result.returncode, 0)
        log = self.log.read_text()
        self.assertNotIn("arm-timer", log)
        self.assertNotIn("profile", log)
        self.assertFalse((self.run / "nixos-deploy-pending").exists())
        self.assertEqual(self.profile.resolve(), self.old)

    def test_snapshots_keep_the_most_recent(self):
        data = self.root / "opt"
        dest = self.root / "snapshots"
        data.mkdir()
        # fake btrfs: snapshot = copy, delete = remove
        self.executable(self.bin / "btrfs", 'case "$2" in snapshot) cp -r "$4" "$5" ;; delete) rm -r "$3" ;; esac')
        (dest / "opt").mkdir(parents=True)
        for stamp in ["20260101-000000", "20260102-000000", "20260103-000000"]:
            (dest / "opt" / stamp).mkdir()
        script = (ROOT / "scripts/deploy/nixos-deploy-snapshot.sh").read_text()
        self.executable(self.bin / "snap", f'paths=("{data}") keep=2 dest="{dest}"\n' + script)
        result = self.call("snap")
        self.assertEqual(result.returncode, 0, result.stderr)
        kept = sorted(p.name for p in (dest / "opt").iterdir())
        self.assertEqual(len(kept), 2)
        self.assertEqual(kept[0], "20260103-000000")
        self.assertNotEqual(kept[1], "20260103-000000")

    def test_failed_activation_rolls_back_immediately(self):
        self.executable(self.new / "bin/switch-to-configuration", 'exit 1')
        result = self.call("nixos-deploy")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.profile.resolve(), self.old)
        self.assertIn("activate-old", self.log.read_text())

    def test_failed_timer_cancels_activation(self):
        result = self.call("nixos-deploy", TIMER_FAIL="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.profile.resolve(), self.old)
        self.assertNotIn("activate-new", self.log.read_text())
        self.assertFalse((self.run / "nixos-deploy-pending").exists())

    def test_automatic_deployment_is_confirmed_by_the_peer(self):
        result = self.call("nixos-deploy", "--auto")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("witness", self.log.read_text())
        self.assertFalse((self.run / "nixos-deploy-pending").exists())
        self.assertEqual(self.profile.resolve(), self.new)

    def test_unconfirmed_deployment_fails_and_rolls_back(self):
        self.assertNotEqual(self.call("nixos-deploy", "--auto", PEER_DOWN="1").returncode, 0)
        self.assertEqual(self.log.read_text().count("witness"), 5)
        self.assertEqual(self.profile.resolve(), self.new)
        self.assertNotEqual(self.call("nixos-deploy").returncode, 0, "overlapping deployment")
        self.assertEqual(self.call("nixos-deploy-rollback").returncode, 0)
        self.assertEqual(self.profile.resolve(), self.old)
        self.assertFalse((self.run / "nixos-deploy-pending").exists())

    def test_rollback_clears_the_state_even_when_its_switch_fails(self):
        self.assertNotEqual(self.call("nixos-deploy", "--auto", PEER_DOWN="1").returncode, 0)
        self.executable(self.old / "bin/switch-to-configuration", 'exit 1')
        self.assertNotEqual(self.call("nixos-deploy-rollback").returncode, 0)
        self.assertFalse((self.run / "nixos-deploy-pending").exists())


if __name__ == "__main__":
    unittest.main()
