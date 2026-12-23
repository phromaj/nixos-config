"""Repository invariants that span several files.

Per-file architecture rules are ast-grep rules (lint/rules/, run on every
commit and in CI); remote-access rules are Nix assertions
(modules/services/access-guard.nix). This file keeps what neither can express.
"""

import os
from pathlib import Path
import re
import unittest

from _helpers import ROOT

MODULES = ROOT / "modules"
MACHINES = {"homeserver", "macbook", "vps"}
SKIP_DIRS = {".git", "__pycache__", "result", ".direnv"}
ROOT_NIX_FILES = {"flake.nix"}


def inventory():
    for directory, dirs, names in os.walk(ROOT):
        dirs[:] = sorted(set(dirs) - SKIP_DIRS)
        for name in sorted(names):
            path = Path(directory) / name
            if path.is_file():
                yield path


FILES = tuple(inventory())


def files(base, suffix=""):
    return (p for p in FILES if p.name.endswith(suffix) and p.is_relative_to(base))


def rel(path):
    return str(path.relative_to(ROOT))


def names(body):
    return set(re.findall(r"[A-Za-z0-9_][\w.-]*", re.sub(r"#.*", "", body)))


def home_modules(path):
    """Home Manager modules a file lists."""
    return set().union(*map(names, re.findall(r"with homeManager;\s*\[(.*?)\]", path.read_text(), re.S)))


def home_packages(path):
    """Packages a file lists by name in `home.packages`: one per line, or `pkgs.<name>`."""
    found = set()
    for body in re.findall(r"home\.packages\s*=(.*?);\n(?=\s*(?:\}|#|\n|[a-z]))", path.read_text(), re.S):
        body = re.sub(r"#.*", "", body)
        found |= set(re.findall(r"^\s*(?:pkgs\.)?([A-Za-z_][\w.-]*)\s*$", body, re.M))
        found |= set(re.findall(r"[\[\s]pkgs\.([\w.-]+)(?=\s*\])", body))
    return found


class RepositoryTest(unittest.TestCase):
    def assertNoViolations(self, violations, rule):
        self.assertEqual(violations, [], f"{rule}:\n  " + "\n  ".join(violations))

    def test_nix_files_live_under_modules(self):
        """Only flake.nix may live outside modules/."""
        stray = [rel(p) for p in files(ROOT, ".nix")
                 if rel(p) not in ROOT_NIX_FILES and MODULES not in p.parents]
        self.assertNoViolations(stray, "move these under modules/ (prefix _ if not a module)")

    def test_modules_hold_only_nix(self):
        """Scripts and plugins live in scripts/, not beside the modules."""
        stray = [rel(p) for p in files(MODULES)
                 if p.suffix != ".nix" and p.name != "secrets.yaml"]
        self.assertNoViolations(stray, "move these to scripts/ (or inline them in their .nix)")

    def test_every_module_is_imported_by_a_machine(self):
        """A flake.modules.<class>.<name> that no machine lists is dead code."""
        defined, used = set(), set()
        for p in files(MODULES, ".nix"):
            text = p.read_text()
            defined |= set(re.findall(r"flake\.modules\.(nixos|darwin|homeManager)\.([A-Za-z0-9_-]+)", text))
            if p.name == "default.nix" and MODULES / "hosts" in p.parents:
                for cls, body in re.findall(r"with (nixos|darwin|homeManager);\s*\[(.*?)\]", text, re.S):
                    used |= {(cls, name) for name in re.findall(r"[A-Za-z0-9_-]+", re.sub(r"#.*", "", body))}
        self.assertNoViolations(sorted(f"{c}.{n}" for c, n in defined - used),
                                "no machine imports these modules: import them or delete them")
        self.assertNoViolations(sorted(f"{c}.{n}" for c, n in used - defined),
                                "machines import these undefined modules")

    def test_shared_home_modules_live_in_common(self):
        """What every machine uses is listed once, in homeManager.common."""
        common = home_modules(MODULES / "hosts/default.nix")
        machines = {p.parent.name: home_modules(p) for p in files(MODULES / "hosts", "default.nix")
                    if p.parent.name in MACHINES}
        self.assertEqual(set(machines), MACHINES, "a machine has no default.nix")
        self.assertNoViolations(sorted(m for m, names in machines.items() if "common" not in names),
                                "these machines do not import homeManager.common")
        self.assertNoViolations(sorted(f"{m}: {n}" for m, names in machines.items() for n in names & common),
                                "already in common (modules/hosts/default.nix): remove from the machine")
        self.assertNoViolations(sorted(set.intersection(*machines.values()) - {"base", "common"}),
                                "every machine lists these: move them to common (modules/hosts/default.nix)")

    def test_shared_home_packages_are_listed_once(self):
        """A package common already installs, or that every machine lists, is not repeated."""
        common = home_modules(MODULES / "hosts/default.nix") | {"base", "common"}
        shared, own = {}, {}
        for p in files(MODULES, ".nix"):
            slots = set(re.findall(r"flake\.modules\.homeManager\.([A-Za-z0-9_-]+)", p.read_text()))
            for package in home_packages(p):
                (shared if slots & common else own).setdefault(package, []).append(p)
        repeated = [f"{n}: {', '.join(map(rel, ps + own.get(n, [])))}" for n, ps in shared.items()
                    if len(ps) + len(own.get(n, [])) > 1]
        self.assertNoViolations(sorted(repeated), "common already installs these packages: list them once")
        everywhere = [n for n, ps in own.items() if MACHINES <= {p.parent.name for p in ps}]
        self.assertNoViolations(sorted(everywhere), "every machine lists these packages: move them to a common module")

    def test_host_files_define_only_own_slots(self):
        """A machine's folder only adds to that machine's own flake slots."""
        wrong = []
        for p in files(MODULES / "hosts", ".nix"):
            parts = p.relative_to(MODULES / "hosts").parts
            if len(parts) < 3 or parts[1] not in MACHINES:
                continue
            machine = parts[1]
            text = p.read_text()
            for slot in re.findall(r"flake\.(?:modules\.(?:nixos|darwin|homeManager)|(?:nixos|darwin)Configurations)\.([A-Za-z0-9_-]+)", text):
                if slot != machine:
                    wrong.append(f"{rel(p)}: defines slot for {slot!r} inside {machine}/")
        self.assertNoViolations(wrong, "each host folder may only add to its own machine's slots")

    def test_every_script_is_referenced(self):
        """Each file of scripts/ is used by a module, a test, CI or another script."""
        sources = [p for d in ("modules", "tests", "scripts", ".woodpecker") for p in files(ROOT / d)
                   if p.suffix != ".yaml" or d == ".woodpecker"]
        texts = {p: p.read_text(errors="replace") for p in sources}
        unused = []
        for script in files(ROOT / "scripts"):
            name = str(script.relative_to(ROOT / "scripts"))
            # Referenced by its path, or through its whole directory (a plugin folder).
            used = re.compile(re.escape(name) + "|scripts/" + re.escape(str(Path(name).parent)) + r"(?![\w./-])")
            if not any(used.search(t) for p, t in texts.items() if p != script):
                unused.append(rel(script))
        self.assertNoViolations(unused, "nothing references these scripts: reference them or delete them")

    def test_python_scripts_parse(self):
        """Nix copies them as they are: a syntax error would only show at run time."""
        broken = []
        for p in files(ROOT / "scripts", ".py"):
            try:
                compile(p.read_text(), rel(p), "exec")
            except SyntaxError as error:
                broken.append(f"{rel(p)}:{error.lineno}: {error.msg}")
        self.assertNoViolations(broken, "fix these scripts")

    def test_state_versions_are_preserved(self):
        """State versions never change: declared once per machine, applied in one place."""
        expected = {
            "modules/hosts/nixos/homeserver/default.nix": ['state.version = "26.05";'],
            "modules/hosts/nixos/vps/default.nix": ['state.version = "26.05";'],
            "modules/hosts/darwin/macbook/default.nix": ['version = "26.05";', "darwin = 6;"],
        }
        missing = [f"{f}: {v}" for f, vs in expected.items() for v in vs if v not in (ROOT / f).read_text()]
        self.assertNoViolations(missing, "state version changed or moved")
        applied = {rel(p) for p in files(MODULES, ".nix") if re.search(r"\bstateVersion\s*=", p.read_text())}
        self.assertEqual(applied, {"modules/general/state-version.nix"},
                         "stateVersion is set only from host.state, in modules/general/state-version.nix")

    def test_secrets_are_encrypted(self):
        """Secrets: modules/hosts/nixos/<machine>/secrets.yaml and modules/hosts/secrets.yaml
        only, sops-encrypted, each key in one file."""
        found, owner = [], {}
        rules = (ROOT / ".sops.yaml").read_text()
        allowed = {MODULES / "hosts/secrets.yaml"} | {MODULES / f"hosts/nixos/{m}/secrets.yaml" for m in MACHINES}
        for p in files(ROOT):
            if "secret" not in p.name or p.suffix != ".yaml":
                continue
            text = p.read_text(errors="replace")
            if p not in allowed:
                found.append(f"{rel(p)}: not a machine's secrets.yaml or modules/hosts/secrets.yaml")
            elif "ENC[" not in text or "\nsops:" not in text:
                found.append(f"{rel(p)}: not sops-encrypted")
            elif rel(p).replace(".", "\\.") + "$" not in rules:
                found.append(f"{rel(p)}: no .sops.yaml rule")
            metadata = False
            for number, line in enumerate(text.splitlines(), 1):
                if not line.strip() or line.lstrip().startswith("#"):
                    continue
                if line == "sops:":
                    metadata = True
                    continue
                if metadata and line.startswith(" "):
                    continue
                metadata = False
                entry = re.fullmatch(r"([A-Z0-9_]+): ENC\[AES256_GCM,data:[^,\]]+,iv:[^,\]]+,tag:[^,\]]+,type:str\]", line)
                if not entry:
                    found.append(f"{rel(p)}:{number}: expected one encrypted KEY: value")
                    continue
                key = entry[1]
                if key in owner:
                    found.append(f"{key}: in {owner[key]} and {rel(p)}")
                owner[key] = rel(p)
        self.assertNoViolations(found, "secrets layout")

    def test_readmes_stay_synchronized_and_concise(self):
        """README.md and README.fr.md stay a synchronized one-screen overview."""
        en = (ROOT / "README.md").read_text().splitlines()
        fr = (ROOT / "README.fr.md").read_text().splitlines()
        self.assertLessEqual(len(en), 60, "README.md must stay a one-screen overview (<= 60 lines)")
        self.assertLessEqual(len(fr), 60, "README.fr.md must stay a one-screen overview (<= 60 lines)")
        self.assertEqual(
            [l.startswith("## ") for l in en].count(True),
            [l.startswith("## ") for l in fr].count(True),
            "README.md and README.fr.md must have matching sections",
        )
        self.assertIn("README.fr.md", "\n".join(en), "README.md must link to README.fr.md")
        self.assertIn("README.md", "\n".join(fr), "README.fr.md must link to README.md")

    def test_flake_declares_inputs_only(self):
        """flake.nix declares inputs and delegates outputs to flake-parts + import-tree."""
        text = (ROOT / "flake.nix").read_text()
        self.assertIn("flake-parts.lib.mkFlake", text)
        self.assertIn("import-tree", text)
        for forbidden in ("nixosConfigurations", "darwinConfigurations", "homeConfigurations"):
            self.assertNotIn(forbidden, text, f"flake.nix must not define {forbidden}")

    def test_agents_md_stays_minimal(self):
        """Enforce rules via lints, assertions, and tests instead of growing AGENTS.md."""
        size = (ROOT / "AGENTS.md").stat().st_size
        self.assertLessEqual(
            size,
            1024,
            f"AGENTS.md is {size} bytes (> 1024): convert rules into lints/tests instead of prose",
        )


if __name__ == "__main__":
    unittest.main()
