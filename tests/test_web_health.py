"""Native health probes must not create restart loops or undo maintenance."""

import unittest
from unittest import mock

from _helpers import load_script

health = load_script("scripts/web-stack/health.py")


class HealthTest(unittest.TestCase):
    def setUp(self):
        self.services = {"app": {"unit": "app.service", "url": "http://localhost/"}}
        self.state = {}
        self.restarts = []

    def tick(self, now=1000, active=True, healthy=False):
        ready = {"app.service"} if active else set()
        self.state = health.recover(self.services, self.state, now, ready,
                                    lambda _: healthy, self.restarts.append)

    def test_one_snapshot_skips_recent_stopped_and_unknown_units(self):
        units = {"ok": 700, "young": 701, "off": 100, "missing": 0}
        output = "\n\n".join(
            f"ActiveState={'inactive' if name == 'off' else 'active'}\n"
            f"Id={name}\nActiveEnterTimestampMonotonic={since * 1_000_000}"
            for name, since in units.items()
        )
        with mock.patch.object(health.subprocess, "check_output", return_value=output) as show:
            self.assertEqual(health.ready_units(list(units), 1000), {"ok"})
            self.assertEqual(health.ready_units([], 1000), set())
            show.assert_called_once()

    def test_three_failures_and_cooldown(self):
        self.tick()
        self.tick()
        self.assertEqual(self.restarts, [])
        self.tick()
        self.assertEqual(self.restarts, ["app.service"])
        for _ in range(10):
            self.tick(now=1100)
        self.assertEqual(len(self.restarts), 1)
        self.tick(now=1700)
        self.assertEqual(len(self.restarts), 2)

    def test_stopped_service_is_not_started(self):
        for _ in range(5):
            self.tick(active=False)
        self.assertEqual(self.restarts, [])

    def test_success_resets_failures(self):
        self.tick()
        self.tick()
        self.tick(healthy=True)
        self.tick()
        self.assertEqual(self.restarts, [])


if __name__ == "__main__":
    unittest.main()
