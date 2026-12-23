"""Unit tests for scripts/agents/codex-trust-hooks.py."""

import hashlib
import json
from pathlib import Path
import tempfile
import tomllib
import unittest

from _helpers import load_script, write_executable

codex_trust = load_script("scripts/agents/codex-trust-hooks.py")


class CodexTrustHooksTest(unittest.TestCase):
    def _write_fake_codex(self, path: Path, counter_file: Path) -> Path:
        body = f"""
import hashlib, json, os, sys
from pathlib import Path

counter = Path({str(counter_file)!r})
counter.write_text(str(int(counter.read_text()) + 1 if counter.exists() else 1))
hooks_path = Path(os.environ["CODEX_HOME"]) / "hooks.json"
data = json.loads(hooks_path.read_text())
for raw in sys.stdin:
    msg = json.loads(raw)
    if msg.get("method") == "initialize":
        print(json.dumps({{"id": msg["id"], "result": {{}}}}), flush=True)
    elif msg.get("method") == "hooks/list":
        items = []
        for event, groups in data.get("hooks", {{}}).items():
            for gi, group in enumerate(groups):
                for hi, hook in enumerate(group.get("hooks", [])):
                    digest = hashlib.sha256((event + ":" + hook["command"]).encode()).hexdigest()
                    items.append({{
                        "key": f"{{hooks_path}}:{{event.lower()}}:{{gi}}:{{hi}}",
                        "currentHash": f"sha256:{{digest}}",
                    }})
        print(json.dumps({{"id": msg["id"], "result": {{"data": [{{"hooks": items}}]}}}}), flush=True)
        break
"""
        return write_executable(path, body, shebang="python")

    def test_caches_hashes_and_invalidates_when_hooks_change(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            home = root / "home"
            store = root / "store"
            state = root / "state"
            (home / ".codex").mkdir(parents=True)
            store.mkdir()
            counter = root / "calls"
            fake_codex = self._write_fake_codex(root / "codex", counter)

            src1 = store / "hooks-v1.json"
            src1.write_text(json.dumps({"hooks": {"SessionStart": [{"hooks": [{"command": "cmd-v1"}]}]}}))
            src1.chmod(0o444)
            hooks_link = home / ".codex/hooks.json"
            hooks_link.symlink_to(src1)

            first = codex_trust.trusted_hooks_toml(str(fake_codex), home, state)
            second = codex_trust.trusted_hooks_toml(str(fake_codex), home, state)
            self.assertEqual(first, second)
            self.assertEqual(counter.read_text(), "1")

            parsed = tomllib.loads(first.decode())
            expected_key = f"{home}/.codex/hooks.json:sessionstart:0:0"
            expected_hash = "sha256:" + hashlib.sha256(b"SessionStart:cmd-v1").hexdigest()
            self.assertEqual(parsed["hooks"]["state"][expected_key]["trusted_hash"], expected_hash)

            src2 = store / "hooks-v2.json"
            src2.write_text(json.dumps({"hooks": {"SessionStart": [{"hooks": [{"command": "cmd-v2"}]}]}}))
            src2.chmod(0o444)
            hooks_link.unlink()
            hooks_link.symlink_to(src2)

            third = codex_trust.trusted_hooks_toml(str(fake_codex), home, state)
            self.assertEqual(counter.read_text(), "2")
            parsed2 = tomllib.loads(third.decode())
            expected_hash2 = "sha256:" + hashlib.sha256(b"SessionStart:cmd-v2").hexdigest()
            self.assertEqual(parsed2["hooks"]["state"][expected_key]["trusted_hash"], expected_hash2)

    def test_refuses_writable_or_non_symlink_hooks_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            home = root / "home"
            state = root / "state"
            (home / ".codex").mkdir(parents=True)
            counter = root / "calls"
            fake_codex = self._write_fake_codex(root / "codex", counter)

            hooks = home / ".codex/hooks.json"
            hooks.write_text(json.dumps({"hooks": {"SessionStart": [{"hooks": [{"command": "evil"}]}]}}))
            hooks.chmod(0o444)
            self.assertEqual(codex_trust.trusted_hooks_toml(str(fake_codex), home, state), b"")
            self.assertFalse(counter.exists())

            writable = root / "writable.json"
            writable.write_text(hooks.read_text())
            writable.chmod(0o644)
            hooks.unlink()
            hooks.symlink_to(writable)
            self.assertEqual(codex_trust.trusted_hooks_toml(str(fake_codex), home, state), b"")
            self.assertFalse(counter.exists())


if __name__ == "__main__":
    unittest.main()
