"""Shared helpers for repository unit tests."""

import importlib.util
import os
from pathlib import Path
import shutil
import sys

ROOT = Path(os.environ.get("TEST_REPO", Path(__file__).resolve().parents[1]))


def load_script(relative_path: str, name: str | None = None):
    path = ROOT / relative_path
    spec = importlib.util.spec_from_file_location(name or path.stem.replace("-", "_"), path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def write_executable(path: Path, body: str, *, shebang: str | None = None) -> Path:
    if shebang is None:
        header = f"#!{shutil.which('bash')}\nset -euo pipefail\n"
    elif shebang == "python":
        header = f"#!{sys.executable}\n"
    else:
        header = f"#!{shebang}\n"
    path.write_text(header + body.rstrip("\n") + "\n", encoding="utf-8")
    path.chmod(0o755)
    return path
