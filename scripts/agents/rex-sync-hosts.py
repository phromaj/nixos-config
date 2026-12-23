#!/usr/bin/env python3
"""Merge Nix-declared remote hosts into Rex.app's RexSync.servers UserDefaults (NSData JSON).

Preserves runtime fields written by Rex.app (lastHostID, lastInstanceID,
preferredURL, acceptsAnonymousClients, disconnected) and any unmanaged hosts.
"""

from __future__ import annotations

import json
from pathlib import Path
import plistlib
import subprocess
import sys

DOMAIN = "com.superlogical.rex"
KEY = "RexSync.servers"


def read_current() -> dict:
    try:
        out = subprocess.check_output(
            ["/usr/bin/defaults", "export", DOMAIN, "-"],
            stderr=subprocess.DEVNULL,
        )
        prefs = plistlib.loads(out)
        raw = prefs.get(KEY)
        if isinstance(raw, (bytes, bytearray)):
            parsed = json.loads(raw.decode("utf-8"))
            if isinstance(parsed, dict) and isinstance(parsed.get("records"), list):
                return parsed
    except (OSError, ValueError, subprocess.SubprocessError, plistlib.InvalidFileException):
        pass
    return {"formatVersion": 1, "records": []}


def merge_hosts(current: dict, declared: list[dict]) -> dict:
    existing = list(current.get("records") or [])
    by_id = {r.get("id"): r for r in existing if isinstance(r, dict) and r.get("id")}
    by_name = {r.get("name"): r for r in existing if isinstance(r, dict) and r.get("name")}

    declared_ids = set()
    merged_records: list[dict] = []
    for host in declared:
        hid = host["id"]
        label = host["label"]
        declared_ids.add(hid)
        prev = by_id.get(hid) or by_name.get(label) or {}
        record = dict(prev)
        record["id"] = hid
        record["name"] = label
        record["icon"] = host.get("icon", "globe")
        record["locators"] = list(host["endpoints"])
        merged_records.append(record)

    declared_names = {h["label"] for h in declared}
    for record in existing:
        if not isinstance(record, dict):
            continue
        if record.get("id") in declared_ids or record.get("name") in declared_names:
            continue
        merged_records.append(record)

    return {
        "formatVersion": current.get("formatVersion", 1),
        "records": merged_records,
    }


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if len(args) != 1:
        print("usage: rex-sync-hosts.py <hosts.json>", file=sys.stderr)
        return 2
    declared = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    current = read_current()
    merged = merge_hosts(current, declared)
    payload = json.dumps(merged, separators=(",", ":"), sort_keys=True).encode("utf-8")
    current_payload = json.dumps(current, separators=(",", ":"), sort_keys=True).encode("utf-8")
    if payload == current_payload:
        return 0
    subprocess.run(
        ["/usr/bin/defaults", "write", DOMAIN, KEY, "-data", payload.hex()],
        check=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
