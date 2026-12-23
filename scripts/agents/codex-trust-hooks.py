"""Resolve and cache Codex trusted_hash entries for immutable Nix-managed hooks."""
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import tomllib

HASH_RE = re.compile(r"^sha256:[0-9a-f]{64}$")


def is_immutable_managed_file(path: Path) -> bool:
    """Only auto-trust hooks.json when it is a read-only Nix symlink."""
    if not path.is_symlink() or not path.is_file():
        return False
    try:
        mode = stat.S_IMODE(path.stat().st_mode)
    except OSError:
        return False
    return (mode & 0o222) == 0


def query_hooks(codex_exe: str, hooks_json: Path) -> list[tuple[str, str]]:
    """Ask the pinned codex binary for the exact currentHash of each hook."""
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        home = root / "home"
        codex_dir = home / ".codex"
        codex_dir.mkdir(parents=True)
        (codex_dir / "hooks.json").write_bytes(hooks_json.read_bytes())
        (codex_dir / "config.toml").write_text(
            f'[features]\nhooks = true\n\n[projects.{json.dumps(str(home))}]\ntrust_level = "trusted"\n'
        )
        env = {
            "HOME": str(home),
            "CODEX_HOME": str(codex_dir),
            "XDG_CONFIG_HOME": str(home / ".config"),
            "XDG_CACHE_HOME": str(home / ".cache"),
            "TMPDIR": str(root),
            "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
            "TERM": "dumb",
            "NO_COLOR": "1",
            "CI": "1",
        }
        proc = subprocess.Popen(
            [codex_exe, "app-server"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
            cwd=home,
        )
        assert proc.stdin is not None and proc.stdout is not None and proc.stderr is not None
        try:
            proc.stdin.write(
                json.dumps(
                    {
                        "jsonrpc": "2.0",
                        "id": 1,
                        "method": "initialize",
                        "params": {
                            "clientInfo": {"name": "nix-codex-trust-hooks", "version": "1"},
                            "capabilities": {"experimentalApi": True},
                        },
                    }
                )
                + "\n"
            )
            proc.stdin.flush()
            while True:
                line = proc.stdout.readline()
                if not line:
                    raise RuntimeError(f"codex app-server exited before initialize: {proc.stderr.read()}")
                msg = json.loads(line)
                if msg.get("id") == 1:
                    if "error" in msg:
                        raise RuntimeError(f"codex initialize error: {msg['error']}")
                    break

            proc.stdin.write(json.dumps({"jsonrpc": "2.0", "method": "initialized"}) + "\n")
            proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 2, "method": "hooks/list", "params": {}}) + "\n")
            proc.stdin.flush()

            response = None
            while True:
                line = proc.stdout.readline()
                if not line:
                    raise RuntimeError(f"codex app-server exited before hooks/list: {proc.stderr.read()}")
                msg = json.loads(line)
                if msg.get("id") == 2:
                    if "error" in msg:
                        raise RuntimeError(f"codex hooks/list error: {msg['error']}")
                    response = msg["result"]
                    break
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=5)

        prefix = str(codex_dir / "hooks.json") + ":"
        entries: list[tuple[str, str]] = []
        for group in response.get("data", []):
            for hook in group.get("hooks", []):
                key = hook["key"]
                if not key.startswith(prefix):
                    continue
                slot = key[len(prefix) :]
                current_hash = hook["currentHash"]
                if not HASH_RE.fullmatch(current_hash):
                    raise RuntimeError(f"Unexpected hash for {slot}: {current_hash!r}")
                entries.append((slot, current_hash))
        if not entries:
            raise RuntimeError(f"codex hooks/list returned no hooks for {hooks_json}")
        return sorted(entries)


def render_trust_toml(home: Path, entries: list[tuple[str, str]]) -> str:
    lines: list[str] = []
    for slot, current_hash in entries:
        full_key = f"{home}/.codex/hooks.json:{slot}"
        lines.append(f"[hooks.state.{json.dumps(full_key)}]")
        lines.append(f"trusted_hash = {json.dumps(current_hash)}")
        lines.append("")
    rendered = "\n".join(lines)
    if rendered:
        tomllib.loads(rendered)
    return rendered


def trusted_hooks_toml(codex_exe: str | None, home: Path, state_dir: Path) -> bytes:
    """Return cached [hooks.state.*] TOML for immutable ~/.codex/hooks.json."""
    if not codex_exe:
        return b""
    hooks_path = home / ".codex/hooks.json"
    if not is_immutable_managed_file(hooks_path):
        return b""
    hooks_sha256 = hashlib.sha256(hooks_path.read_bytes()).hexdigest()
    cache_path = state_dir / "codex-hook-trust.json"
    entries: list[tuple[str, str]] | None = None
    if cache_path.is_file():
        try:
            cached = json.loads(cache_path.read_text())
            if (
                cached.get("codex_exe") == codex_exe
                and cached.get("hooks_sha256") == hooks_sha256
                and isinstance(cached.get("entries"), list)
                and all(
                    isinstance(item, list)
                    and len(item) == 2
                    and isinstance(item[0], str)
                    and isinstance(item[1], str)
                    and HASH_RE.fullmatch(item[1])
                    for item in cached["entries"]
                )
            ):
                entries = [(slot, digest) for slot, digest in cached["entries"]]
        except (OSError, ValueError):
            entries = None

    if entries is None:
        try:
            entries = query_hooks(codex_exe, hooks_path)
        except Exception as exc:
            print(f"Skipping automatic Codex hook trust: {exc}", file=sys.stderr)
            return b""
        state_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
        payload = json.dumps(
            {
                "codex_exe": codex_exe,
                "hooks_sha256": hooks_sha256,
                "entries": [[slot, digest] for slot, digest in entries],
            },
            indent=2,
        )
        with tempfile.NamedTemporaryFile(dir=state_dir, delete=False, mode="w") as tmp:
            tmp.write(payload + "\n")
        try:
            os.replace(tmp.name, cache_path)
        finally:
            Path(tmp.name).unlink(missing_ok=True)

    rendered = render_trust_toml(home, entries)
    return ("\n" + rendered).encode() if rendered else b""
