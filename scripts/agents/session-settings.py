"""Reset managed CLI preferences without redirecting homes, credentials or sessions."""
import fcntl
import importlib.util
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time

HOME = Path.home()
DEFAULTS = HOME / ".config/nix-config/agent-defaults"
STATE = HOME / ".local/state/nix-config/agent-settings"

# Files that mix app state and preferences: strip only managed preference keys.
STRIP_KEYS = {
    "agy": (
        ".gemini/antigravity-cli/settings.json",
        """agentMode allowNonWorkspaceAccess altScreenMode artifactReviewPolicy
        clearScrollbackOnResize colorScheme copyOnSelect darkColorScheme
        disableSlashCommands editor editorMode hideActiveItems historySize
        lightColorScheme model modelProvider notifications pickerGrouping
        queuedMessages runningLightSpeed showFeedbackSurvey showTips statusLine
        title usageIndicators useTerminalCursor verbosity vimInsertFirst effort""".split(),
    ),
    "opencode": (".local/state/opencode/model.json", ["recent", "variant", "speed"]),
}
PASSTHROUGH_VERBS = {"--help", "--version", "-h", "-V", "completion", "--completions"}
SERVER_VERBS = {
    ("opencode", "serve"),
    ("claude", "remote-control"),
    ("codex", "app-server"),
    ("codex", "remote-control"),
}


def replace(path, contents, backup=False):
    """Replace a whole file, never write through an old Home Manager link."""
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink():
        raise RuntimeError(f"Unexpected symlink at {path}, refusing to overwrite it")
    if path.exists():
        if contents == path.read_bytes():
            return
        if backup:
            path.rename(path.with_name(f"{path.name}.pre-nix-{time.time_ns()}"))
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(contents)
    try:
        os.replace(tmp.name, path)
    finally:
        Path(tmp.name).unlink(missing_ok=True)


def load_codex_trust(script_path):
    spec = importlib.util.spec_from_file_location("codex_trust_hooks", script_path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def reset(agent, files, initial=False, *, codex_trust=None, codex_exe=None):
    for name in files:
        contents = (DEFAULTS / name).read_bytes()
        if agent == "codex" and name == ".codex/config.toml" and codex_trust and codex_exe:
            contents += codex_trust.trusted_hooks_toml(codex_exe, HOME, STATE)
        replace(HOME / name, contents, initial)
    if agent not in STRIP_KEYS:
        return
    rel, keys = STRIP_KEYS[agent]
    path = HOME / rel
    if path.is_file() and not path.is_symlink():
        try:
            state = json.loads(path.read_text())
        except ValueError:
            print(f"Leaving unreadable local state unchanged at {path}", file=sys.stderr)
            return
        if isinstance(state, dict) and any(key in state for key in keys):
            for key in keys:
                state.pop(key, None)
            replace(path, (json.dumps(state, indent=2) + "\n").encode(), initial)


def run(agent, files, command, *, codex_trust=None, codex_exe=None):
    # A shared lock keeps one exiting client from cleaning up another's files.
    with (STATE / agent).open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_SH)
        reset(agent, files, codex_trust=codex_trust, codex_exe=codex_exe)
        proc = subprocess.Popen(command)
        for sig in (signal.SIGHUP, signal.SIGTERM, signal.SIGINT):
            signal.signal(sig, lambda signum, frame: proc.send_signal(signum))
        code = proc.wait()
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            pass
        else:
            reset(agent, files, codex_trust=codex_trust, codex_exe=codex_exe)
        return code if code >= 0 else 128 - code


def parse_flags(argv):
    codex_trust_path = None
    codex_exe = None
    prepend = []
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--codex-trust":
            codex_trust_path = argv[i + 1]
            i += 2
        elif arg == "--codex-exe":
            codex_exe = argv[i + 1]
            i += 2
        elif arg == "--prepend":
            prepend.append(argv[i + 1])
            i += 2
        else:
            break
    return codex_trust_path, codex_exe, prepend, argv[i:]


def main():
    codex_trust_path, codex_exe, prepend, rest = parse_flags(sys.argv[1:])
    agent, *command = rest
    manifest = DEFAULTS / "files.json"
    exe = command[0] if command else None
    user_args = command[1:]
    full_cmd = [exe, *prepend, *user_args] if exe else []
    verb = user_args[0] if user_args else None

    # Shell completion, diagnostics and deliberately isolated homes must not
    # reset preferences underneath an interactive client.
    if exe and (not manifest.is_file() or verb in PASSTHROUGH_VERBS):
        os.execv(exe, full_cmd)
    settings = json.loads(manifest.read_text())
    STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
    # Long-lived servers must not hold a session lock across client launches.
    if exe and (agent, verb) in SERVER_VERBS:
        os.execv(exe, full_cmd)

    codex_trust = load_codex_trust(codex_trust_path) if codex_trust_path else None

    if agent == "--activate":
        marker = STATE / "initialized"
        for name in set(settings) | set(STRIP_KEYS):
            with (STATE / name).open("a") as lock:
                try:
                    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    continue
                reset(
                    name,
                    settings.get(name, []),
                    not marker.exists(),
                    codex_trust=codex_trust,
                    codex_exe=codex_exe,
                )
        marker.touch()
        return 0

    return run(
        agent,
        settings.get(agent, []),
        full_cmd,
        codex_trust=codex_trust,
        codex_exe=codex_exe or (exe if agent == "codex" else None),
    )


if __name__ == "__main__":
    sys.exit(main())
