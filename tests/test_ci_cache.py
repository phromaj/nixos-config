"""Cache policy and independent input retention, without network access."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from _helpers import ROOT, write_executable


class CachePolicyTest(unittest.TestCase):
    def test_macbook_propagates_evaluation_failure(self):
        script = """
allowed=macbook
as_root=(fake_nix)
fake_nix() { echo result.drv; return "$STATUS"; }
""" + (ROOT / "scripts/ci/builder.sh").read_text()
        for status in (0, 42):
            env = dict(os.environ, SSH_ORIGINAL_COMMAND="macbook " + "a" * 40, STATUS=str(status))
            result = subprocess.run(["bash", "-euc", script], env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, status, result.stderr)
            self.assertEqual("evaluated: result.drv" in result.stdout, status == 0)

    def test_declared_caches_keep_options_separate(self):
        script = (ROOT / "scripts/ci/nix-uncached.sh").read_text() + r"""
nix=(fake_nix)
fake_nix() { printf 'a b\nc d'; }
use_declared_caches . vps
[[ ${nix[3]} == 'a b' && ${nix[6]} == 'c d' ]]
fake_nix() { return 1; }
! use_declared_caches . vps
"""
        subprocess.run(["bash", "-euc", script], check=True)

    def test_repacking_and_own_sources_are_narrow(self):
        script = f"""
source '{ROOT}/scripts/ci/nix-uncached.sh'
glue rex-1.2.3
glue nix-update-1.15.1
! glue rex-other-1.2.3
! glue caddy-2.11.9
! glue some-unlisted-source-1.0
"""
        self.assertEqual(subprocess.run(["bash", "-euc", script]).returncode, 0)

    def test_missing_identity_contains_derivation_not_only_version(self):
        script = f"""
source '{ROOT}/scripts/ci/nix-uncached.sh'
nix=()
missing=()
fake_nix() {{
  case "$1" in
    build) echo 'these derivations will be built:' >&2
           echo '  /nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-example-1.drv' >&2 ;;
    derivation) echo '{{"/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-example-1.drv":{{"name":"example-1","env":{{"src":"/nix/store/source"}},"outputs":{{"out":{{}}}}}}}}' ;;
  esac
}}
nix=(fake_nix)
uncached example
printf '%s\\n' "${{missing[@]}}"
"""
        result = subprocess.run(["bash", "-euc", script], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("example-1 (/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-example-1.drv)", result.stdout)

    def test_source_builds_are_seen_wherever_nix_keeps_src(self):
        source = "/nix/store/source"
        for attributes, seen in [
            ({"env": {"src": source}}, True),
            ({"env": {}, "structuredAttrs": {"src": source}}, True),
            ({"env": {"__json": json.dumps({"src": source})}}, True),
            ({"env": {}, "structuredAttrs": {"text": "configuration"}}, False),
        ]:
            with self.subTest(attributes=attributes):
                shown = json.dumps({"/nix/store/x-app-1.drv": {"name": "app-1", "outputs": {"out": {}}, **attributes}})
                script = (ROOT / "scripts/ci/nix-uncached.sh").read_text() + r"""
fake_nix() {
  case "$1" in
    build) printf 'will be built:\n  /nix/store/x-app-1.drv\n' >&2 ;;
    derivation) printf '%s' "$SHOWN" ;;
  esac
}
nix=(fake_nix)
missing=()
uncached app
printf '%s' "${#missing[@]}"
"""
                result = subprocess.run(["bash", "-euc", script], env=os.environ | {"SHOWN": shown},
                                        capture_output=True, text=True)
                self.assertEqual((result.returncode, result.stdout), (0, str(int(seen))), result.stderr)


@unittest.skipUnless(shutil.which("git") and shutil.which("jq"), "git and jq required")
class InputRetentionTest(unittest.TestCase):
    def run_update(self, *, weekday="7", missing="", failed="", retry="", extra=()):
        """Returns the pushed input versions and the list of held inputs."""
        with tempfile.TemporaryDirectory() as temp:
            work = Path(temp)
            state = work / "state"
            state.mkdir()
            (state / "held-inputs").write_text(retry)
            repo = work / "repo"
            repo.mkdir()

            def git(*args):
                return subprocess.run(["git", "-C", str(repo), *args], check=True,
                                      capture_output=True, text=True).stdout

            git("init", "-b", "main")
            git("config", "user.name", "test")
            git("config", "user.email", "test@example.invalid")
            inputs = {name: 1 for name in ["nixpkgs", "llm-agents", "nixpkgs-unstable", *extra]}
            lock = {"nodes": {"root": {"inputs": {name: name for name in inputs}}}, "versions": inputs}
            (repo / "flake.lock").write_text(json.dumps(lock))
            git("add", ".")
            git("commit", "-m", "initial")
            bare = work / "remote.git"
            subprocess.run(["git", "clone", "--bare", str(repo), str(bare)], check=True,
                           capture_output=True)
            bin_dir = work / "bin"
            bin_dir.mkdir()
            for name, body in {
                "date": 'echo "$WEEKDAY"',
                "nix": '''
[ "$1" != --option ] || shift 3
[ "$1" = flake ] && [ "$2" = update ] || exit 2
shift 2
for input in "$@"; do
  jq --arg i "$input" '.versions[$i] = 2' flake.lock > next.lock
  mv next.lock flake.lock
done
''',
            }.items():
                write_executable(bin_dir / name, body)
            prefix = '''
use_declared_caches() { :; }
uncached() {
  if [ -n "$FAILED_INPUT" ] && [ "$(jq -r --arg i "$FAILED_INPUT" '.versions[$i]' flake.lock)" = 2 ]; then
    return 1
  fi
  if [ -n "$MISSING_INPUT" ] && [ "$(jq -r --arg i "$MISSING_INPUT" '.versions[$i]' flake.lock)" = 2 ]; then
    missing+=("same-version (new-derivation)")
  fi
}
'''
            script = prefix + (ROOT / "scripts/ci/update-locks.sh").read_text()
            env = os.environ | {"PATH": str(bin_dir) + os.pathsep + os.environ["PATH"],
                                "REMOTE": str(bare), "WEEKDAY": weekday, "STATE_DIRECTORY": str(state),
                                "MISSING_INPUT": missing, "FAILED_INPUT": failed}
            result = subprocess.run(["bash", "-euc", script], env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            content = subprocess.check_output(["git", "--git-dir", str(bare), "show", "main:flake.lock"])
            return json.loads(content)["versions"], (state / "held-inputs").read_text().splitlines()

    def test_weekly_unstable_missing_does_not_block_stable(self):
        self.assertEqual(self.run_update(missing="nixpkgs-unstable"),
                         ({"nixpkgs": 2, "llm-agents": 2, "nixpkgs-unstable": 1}, ["nixpkgs-unstable"]))

    def test_stable_missing_is_held_without_blocking_others(self):
        self.assertEqual(self.run_update(missing="nixpkgs"),
                         ({"nixpkgs": 1, "llm-agents": 2, "nixpkgs-unstable": 2}, ["nixpkgs"]))

    def test_held_stable_is_retried_on_weekdays(self):
        self.assertEqual(self.run_update(weekday="1", retry="nixpkgs\n"),
                         ({"nixpkgs": 2, "llm-agents": 2, "nixpkgs-unstable": 1}, []))

    def test_sops_failure_keeps_other_updates(self):
        versions, held = self.run_update(extra=("sops-nix", "home-manager"), missing="sops-nix")
        self.assertEqual(held, ["sops-nix"])
        self.assertEqual(versions.pop("sops-nix"), 1)
        self.assertEqual(set(versions.values()), {2})

    def test_weekday_retry_skips_removed_and_unrelated_inputs(self):
        self.assertEqual(self.run_update(weekday="2", retry="removed\nnixpkgs-unstable\n"),
                         ({"nixpkgs": 1, "llm-agents": 2, "nixpkgs-unstable": 2}, []))

    def test_evaluation_failure_holds_input(self):
        self.assertEqual(self.run_update(failed="nixpkgs-unstable")[0]["nixpkgs-unstable"], 1)

    def test_complete_cache_accepts_every_update(self):
        self.assertEqual(set(self.run_update()[0].values()), {2})

    def test_weekday_only_updates_agents(self):
        self.assertEqual(self.run_update(weekday="1"),
                         ({"nixpkgs": 1, "llm-agents": 2, "nixpkgs-unstable": 1}, []))


if __name__ == "__main__":
    unittest.main()
