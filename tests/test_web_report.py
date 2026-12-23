"""The nightly report: deployed, or superseded by a later manual deployment."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from _helpers import ROOT, write_executable


class WebReportTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        (self.root / "state").mkdir()
        self.message = self.root / "message"
        credentials = self.root / "telegram.env"
        credentials.write_text("TELEGRAM_BOT_TOKEN=test\nTELEGRAM_CHAT_ID=test\n")
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}",
                        TELEGRAM_ENV_FILE=str(credentials), MESSAGE=str(self.message))
        self.executable("systemctl", "echo nightly")
        self.executable("journalctl", "echo 'Activating /nix/store/nightly (previous: /nix/store/previous)'")
        self.executable("hostname", "echo vps")
        self.executable("readlink", 'if [ "$1" = -f ]; then echo "$CURRENT"; else echo system-42-link; fi')
        self.executable("curl", 'cat >/dev/null\nprintf "%s\\n" "$@" > "$MESSAGE"')
        self.executable("nix", "exit 0")
        script = (ROOT / "scripts/web-stack/report.sh").read_text()
        script = script.replace("/var/lib/web-stack-report", str(self.root / "state"))
        self.executable("report", script)

    def executable(self, name, text):
        write_executable(self.bin / name, text)

    def report(self, current):
        result = subprocess.run([str(self.bin / "report")],
                                env=dict(self.env, CURRENT=current), text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        return self.message.read_text()

    def test_later_configuration_is_reported_as_superseded(self):
        message = self.report("/nix/store/manual")
        self.assertIn("superseded by a later configuration", message)
        self.assertIn("passed smoke tests", message)
        self.assertNotIn("rolled back", message)

    def test_nightly_generation_is_reported_as_deployed(self):
        self.assertIn("nightly update deployed", self.report("/nix/store/nightly"))

    def test_package_updates_omit_the_opencode_symlink_when_upstream_is_reported(self):
        self.executable("nix", """cat <<'EOF'
claude-code: 2.1.340, 2.1.340-fish → 2.1.341, 2.1.341-fish
opencode: 2.5.0, 2.5.0-fish → 2.5.1, 2.5.1-fish
opencode2: 2.5.0 → 2.5.1, +704.0 KiB
EOF""")
        message = self.report("/nix/store/nightly")
        self.assertIn("Nix packages changed: 2", message)
        self.assertIn("• claude-code: 2.1.340, 2.1.340-fish → 2.1.341, 2.1.341-fish", message)
        self.assertIn("• opencode2: 2.5.0 → 2.5.1\n", message)
        self.assertNotIn("• opencode:", message)

    def test_package_updates_keep_opencode_when_upstream_is_not_reported(self):
        self.executable("nix", "echo 'opencode: 2.5.0 → 2.5.1'")
        message = self.report("/nix/store/nightly")
        self.assertIn("Nix packages changed: 1", message)
        self.assertIn("• opencode: 2.5.0 → 2.5.1", message)


if __name__ == "__main__":
    unittest.main()
