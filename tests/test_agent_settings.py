"""Native agent settings and Rex integrations, without real user state.

The Nix agent-settings check supplies the actual Home Manager source files and
pinned executables. Plain unittest discovery skips these integration tests.
"""
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import tomllib
import unittest


@unittest.skipUnless(os.environ.get("AGENT_SETTINGS_FIXTURE"), "run the Nix agent-settings check")
class NativeAgentSettingsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(Path(os.environ["AGENT_SETTINGS_FIXTURE"]).read_text())

    def populate_home(self, root, files_map, home_dir_placeholder):
        home = root / "home"
        home.mkdir()
        store = root / "read-only-sources"
        store.mkdir()
        sources = []
        # Change only the home embedded in generated registrations. A read-only
        # directory models store targets without ever touching a real home.
        for index, (target, source) in enumerate(files_map.items()):
            source = Path(source)
            destination = store / str(index)
            destination.write_text(source.read_text().replace(
                home_dir_placeholder, str(home)))
            destination.chmod(0o555 if os.access(source, os.X_OK) else 0o444)
            path = home / target
            path.parent.mkdir(parents=True, exist_ok=True)
            path.symlink_to(destination)
            sources.append(destination)
        store.chmod(0o555)
        self.addCleanup(store.chmod, 0o755)
        env = {
            "HOME": str(home),
            "XDG_CONFIG_HOME": str(home / ".config"),
            "XDG_CACHE_HOME": str(home / ".cache"),
            "CLAUDE_CONFIG_DIR": str(home / ".claude"),
            "CODEX_HOME": str(home / ".codex"),
            "COPILOT_HOME": str(home / ".copilot"),
            "PI_CODING_AGENT_DIR": str(home / ".pi/agent"),
            "PATH": os.environ["PATH"],
            "TMPDIR": str(root),
            "TERM": "dumb",
            "NO_COLOR": "1",
            "CI": "1",
            "COPILOT_AUTO_UPDATE": "false",
            "PI_SKIP_VERSION_CHECK": "1",
            "PI_TELEMETRY": "0",
            "PI_OFFLINE": "1",
        }
        subprocess.run([*self.launcher, "--activate"], env=env, check=True)
        return home, sources, env

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        root = Path(self.temporary.name)
        self.launcher = [sys.executable, self.fixture["runner"]]
        self.home, self.sources, self.env = self.populate_home(
            root, self.fixture["files"], self.fixture["homeDirectory"])
        self.defaults = self.home / ".config/nix-config/agent-defaults"

    def run_agent(self, agent, *args, input=None):
        result = subprocess.run(
            [*([*self.launcher, agent] if agent != "rex" else []),
             self.fixture["binaries"][agent], *args], cwd=self.home,
            env=self.env, input=input, capture_output=True, text=True, timeout=40)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def read_json(self, target):
        return json.loads((self.home / target).read_text())

    def test_settings_are_read_only_and_state_is_unmanaged(self):
        for target in self.fixture["files"]:
            path = self.home / target
            self.assertTrue(path.is_symlink(), target)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode) & 0o222, 0, target)
        for target in [".codex/auth.json", ".copilot/config.json", ".pi/agent/auth.json"]:
            self.assertNotIn(target, self.fixture["managedTargets"])
        for paths in json.loads((self.defaults / "files.json").read_text()).values():
            for path in paths:
                live = self.home / path
                self.assertFalse(live.is_symlink())
                self.assertEqual(stat.S_IMODE(live.stat().st_mode), 0o600)
                self.assertEqual(live.read_bytes(), (self.defaults / path).read_bytes())
        settings = self.read_json(".pi/agent/settings.json")
        self.assertNotIn("defaultProvider", settings)

    def test_codex_loads_native_settings_and_hooks(self):
        settings = tomllib.loads((self.home / ".codex/config.toml").read_text())
        desired = json.loads(json.dumps(self.fixture["codexSettings"]).replace(
            self.fixture["homeDirectory"], str(self.home)))
        self.assertEqual({k: v for k, v in settings.items() if k != "hooks"}, desired)
        self.assertNotIn("model", settings)
        result = self.run_agent("codex", "features", "list")
        self.assertRegex(result.stdout, r"(?m)^hooks\s+.*true")
        self.assertNotIn("Error loading configuration", result.stderr)

    def test_codex_reset_discards_unreviewed_hook_slots(self):
        path = self.home / ".codex/config.toml"
        with path.open("a") as out:
            out.write('\n[hooks.state."unreviewed"]\ntrusted_hash = "discard"\n')
        self.run_agent("codex", "features", "list")
        state = tomllib.loads(path.read_text()).get("hooks", {}).get("state", {})
        self.assertNotIn("unreviewed", state)
        prefix = str(self.home / ".codex/hooks.json") + ":"
        for key, entry in state.items():
            self.assertTrue(key.startswith(prefix), key)
            self.assertRegex(entry["trusted_hash"], r"^sha256:[0-9a-f]{64}$")

    def test_copilot_reads_current_settings_not_authentication_state(self):
        settings = self.read_json(".copilot/settings.json")
        for key, value in self.fixture["copilotSettings"].items():
            self.assertEqual(settings[key], value)
            result = self.run_agent("copilot", "config", key)
            self.assertEqual(result.stdout.strip(), str(value).lower() if isinstance(value, bool) else value)
        self.assertNotIn("firstLaunchAt", settings)

    def test_temporary_preferences_are_reset_on_exit_and_after_an_interruption(self):
        for agent, paths in json.loads((self.defaults / "files.json").read_text()).items():
            for path in paths:
                live = self.home / path
                expected = (self.defaults / path).read_bytes()
                live.write_text("stale after a crash")
                result = subprocess.run(
                    [*self.launcher, agent, sys.executable, "-c",
                     "import pathlib,sys; p=pathlib.Path(sys.argv[1]); "
                     "assert p.read_bytes()==pathlib.Path(sys.argv[2]).read_bytes(); "
                     "p.write_text('session'); assert p.read_text()=='session'; sys.exit(7)",
                     live, self.defaults / path], env=self.env)
                self.assertEqual(result.returncode, 7)
                self.assertEqual(live.read_bytes(), expected)
                self.assertEqual((self.defaults / path).read_bytes(), expected)

    def test_codex_can_save_settings_without_changing_the_default(self):
        self.run_agent("codex", "features", "disable", "hooks")
        settings = tomllib.loads((self.home / ".codex/config.toml").read_text())
        self.assertTrue(settings["features"]["hooks"])

    def test_mixed_preferences_keep_app_state(self):
        for agent, name, preferences, state in [
            ("agy", ".gemini/antigravity-cli/settings.json",
             {"model": "temporary", "colorScheme": "test"},
             {"trustedWorkspaces": ["/work"], "gcp": {"project": "test"}}),
            ("opencode", ".local/state/opencode/model.json",
             {"recent": ["temporary"], "variant": {}}, {"favorite": ["keep"]}),
        ]:
            path = self.home / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps({**state, **preferences}))
            subprocess.run([*self.launcher, agent, sys.executable, "-c", "pass"],
                           env=self.env, check=True)
            self.assertEqual(self.read_json(name), state)

    def test_rex_reports_all_integrations_current_and_setup_is_noop(self):
        before = {path: path.read_bytes() for path in self.sources}
        status = self.run_agent("rex", "skill", "status")
        for label in ("Claude Code (found)", "Codex (found)", "OpenCode (found)", "Pi (found)"):
            self.assertIn(label, status.stdout)
        self.assertNotIn("missing", status.stdout)
        self.assertNotIn("outdated", status.stdout)
        setup = self.run_agent("rex", "skill", "setup")
        self.assertNotIn("failed", setup.stdout)
        self.assertEqual(before, {path: path.read_bytes() for path in self.sources})

    def test_rex_is_enabled_with_the_declared_preferences(self):
        self.assertTrue(self.fixture["hostRexEnabled"])
        prefs = self.fixture["macbookRexPrefs"]
        self.assertIs(prefs["Workspace.terminalImproveTextContrast"], False)
        self.assertIs(prefs["Workspace.terminalUseThemePalette"], False)

    def test_pi_starts_rpc_with_session_settings_without_a_model_request(self):
        before = {path: path.read_bytes() for path in self.sources}
        result = self.run_agent(
            "pi", "--mode", "rpc", "--no-session", "--no-extensions", "--no-skills",
            "--no-prompt-templates", "--no-themes",
            input='{"id":"native-settings-test","type":"get_state"}\n')
        responses = []
        for line in result.stdout.splitlines():
            try:
                responses.append(json.loads(line))
            except ValueError:
                continue
        state = next((item for item in responses if item.get("id") == "native-settings-test"), None)
        self.assertIsNotNone(state, result.stdout + result.stderr)
        self.assertTrue(state["success"], state)
        self.assertNotIn("EACCES", result.stderr)
        self.assertNotIn("Error loading", result.stderr)
        self.assertEqual(before, {path: path.read_bytes() for path in self.sources})

    def test_native_reads_preserve_authentication_and_local_state(self):
        local = {
            ".codex/auth.json": '{"OPENAI_API_KEY":"offline-test-token"}',
            ".copilot/config.json": '{"trustedFolders":["/example"],"local":"keep"}',
            ".pi/agent/auth.json": '{"example":{"type":"api_key","key":"offline-test-token"}}',
        }
        for target, contents in local.items():
            (self.home / target).write_text(contents)
        self.run_agent("codex", "features", "list")
        self.run_agent("copilot", "config", "banner")
        for target, contents in local.items():
            self.assertEqual((self.home / target).read_text(), contents)


if __name__ == "__main__":
    unittest.main()
