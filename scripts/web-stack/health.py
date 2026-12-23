"""Recover HTTP services after three failed probes, with a per-unit cooldown."""

import json
from pathlib import Path
import subprocess
import time
import urllib.error
import urllib.request


def ready_units(units, now):
    """Read one systemd snapshot. Ignore stopped, starting and unknown units."""
    if not units:
        return set()
    output = subprocess.check_output(
        ["systemctl", "show", "-p", "Id,ActiveState,ActiveEnterTimestampMonotonic", *units],
        text=True,
    )
    ready = set()
    for block in output.strip().split("\n\n"):
        props = dict(line.split("=", 1) for line in block.splitlines() if "=" in line)
        since = props.get("ActiveEnterTimestampMonotonic", "")
        if props.get("ActiveState") == "active" and since.isdigit() and 0 < int(since) <= (now - 300) * 1_000_000:
            ready.add(props["Id"])
    return ready


def recover(services, state, now, ready, probe, restart):
    for name, service in services.items():
        unit = service["unit"]
        previous = state.get(name, {})
        last = previous.get("last", 0)
        if unit not in ready:
            state[name] = {"failures": 0, "last": last}
            continue
        healthy = probe(service["url"])
        failures = 0 if healthy else previous.get("failures", 0) + 1
        if failures >= 3 and now - last >= 600:
            print(f"{unit}: three failed probes, requesting recovery", flush=True)
            restart(unit)
            failures, last = 0, now
        state[name] = {"failures": failures, "last": last}
    return state


def probe(url):
    try:
        with urllib.request.urlopen(url, timeout=4) as response:
            return response.status < 400
    except urllib.error.HTTPError as error:
        # An authenticated application may still be healthy.
        return error.code in (401, 403)
    except (OSError, urllib.error.URLError):
        return False


def use_plain_http():
    """Loopback HTTP only: skip the default opener, which loads every CA certificate."""
    opener = urllib.request.OpenerDirector()
    for handler in (
        urllib.request.HTTPHandler,
        urllib.request.HTTPDefaultErrorHandler,
        urllib.request.HTTPRedirectHandler,
        urllib.request.HTTPErrorProcessor,
    ):
        opener.add_handler(handler())
    urllib.request.install_opener(opener)


def main():
    if Path("/run/web-stack-maintenance").exists():
        return
    use_plain_http()
    services = json.loads(Path("/etc/web-stack/native.json").read_text())
    path = Path("/run/web-stack-health/state.json")
    try:
        state = json.loads(path.read_text())
    except (FileNotFoundError, ValueError):
        state = {}
    monitored = {k: v for k, v in services.items() if v["url"]}
    now = time.monotonic()
    ready = ready_units([s["unit"] for s in monitored.values()], now)

    def restart(unit):
        # A previous probe may have blocked while the unit was restarting.
        if unit in ready_units([unit], time.monotonic()):
            subprocess.run(["systemctl", "try-restart", "--no-block", unit], check=False)

    path.write_text(json.dumps(recover(monitored, state, now, ready, probe, restart)))


if __name__ == "__main__":
    main()
