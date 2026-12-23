"""Check the rendered routes, not just whether some app answers on a port."""

import json
import os
from pathlib import Path
import re
import shlex
import unittest
from urllib.parse import urlsplit


@unittest.skipUnless(os.environ.get("WEB_ROUTING_FIXTURE"), "requires the Nix web fixture")
class WebRoutingTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(Path(os.environ["WEB_ROUTING_FIXTURE"]).read_text())
        cls.caddy = cls.fixture["caddy"]

    def upstream(self, host):
        block = re.search(r"(?ms)^\s*" + re.escape(host) + r"\s*\{(.*?)^\s*\}", self.caddy)
        self.assertIsNotNone(block, host)
        upstream = re.search(r"reverse_proxy\s+(\S+)", block[1])
        self.assertIsNotNone(upstream, host)
        return upstream[1]

    def test_caddy_routes_match_native_services(self):
        for subdomain, service in {
            "docs": "paperless", "monitor": "beszel", "woodpecker": "woodpecker-server",
        }.items():
            with self.subTest(service=service):
                self.assertEqual(self.upstream(subdomain + ".example.com"),
                                 urlsplit(self.fixture["services"][service]["url"]).netloc)

    def test_portal_checks_match_native_services(self):
        portal = self.fixture["portal"]
        for section in portal:
            for link in section["links"]:
                if not link["check"]:
                    continue
                service = "woodpecker-server" if link["id"] == "woodpecker" else link["id"]
                with self.subTest(service=service):
                    self.assertEqual(urlsplit(link["check"]).netloc,
                                     urlsplit(self.fixture["services"][service]["url"]).netloc)

    def test_woodpecker_probe_uses_woodpecker_listener(self):
        self.assertEqual(self.fixture["services"]["woodpecker-server"]["url"],
                         "http://" + self.fixture["woodpeckerAddress"] + "/version")

    def test_smoke_runtime_provides_getent(self):
        # Inspect the generated wrapper, not the interactive shell's PATH.
        path_line = next(line for line in self.fixture["smokeScript"].splitlines()
                         if line.startswith("export PATH="))
        for package in ["getent", "jq"]:
            with self.subTest(package=package):
                self.assertRegex(path_line, rf"/nix/store/[^/:]+-{package}-[^/:]+/bin")

    def test_every_beszel_command_uses_existing_state(self):
        service = self.fixture["beszel"]
        for command in [service["ExecStart"], *service["ExecStartPre"]]:
            with self.subTest(command=command):
                self.assertIn("--dir=" + service["dataDir"], shlex.split(command))


if __name__ == "__main__":
    unittest.main()
