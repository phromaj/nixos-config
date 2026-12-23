"""Unit tests for scripts/agents/rex-sync-hosts.py."""

import unittest

from _helpers import load_script

rex_sync_hosts = load_script("scripts/agents/rex-sync-hosts.py")


class RexSyncHostsTest(unittest.TestCase):
    def test_merge_preserves_runtime_fields_and_unmanaged_hosts(self):
        current = {
            "formatVersion": 1,
            "records": [
                {
                    "id": "00000000-0000-4000-8000-000000000002",
                    "name": "vps",
                    "icon": "globe",
                    "locators": ["ssh://vps"],
                    "lastHostID": "00000000-0000-4000-8000-00000000000a",
                    "lastInstanceID": "00000000-0000-4000-8000-00000000000b",
                },
                {
                    "id": "00000000-0000-4000-8000-000000000001",
                    "name": "alice@homeserver.example-tailnet.ts.net",
                    "icon": "globe",
                    "locators": ["ssh://alice@homeserver.example-tailnet.ts.net"],
                },
                {
                    "id": "11111111-1111-1111-1111-111111111111",
                    "name": "manual",
                    "icon": "globe",
                    "locators": ["ssh://manual"],
                },
            ],
        }
        declared = [
            {
                "id": "00000000-0000-4000-8000-000000000001",
                "label": "homeserver",
                "icon": "server.rack",
                "endpoints": ["https://homeserver.example-tailnet.ts.net", "ssh://homeserver"],
            },
            {
                "id": "00000000-0000-4000-8000-000000000002",
                "label": "vps",
                "icon": "cloud",
                "endpoints": ["https://vps.example-tailnet.ts.net", "ssh://vps"],
            },
        ]

        merged = rex_sync_hosts.merge_hosts(current, declared)
        self.assertEqual(merged["formatVersion"], 1)
        by_id = {r["id"]: r for r in merged["records"]}
        self.assertEqual(len(merged["records"]), 3)
        self.assertEqual(by_id["00000000-0000-4000-8000-000000000002"]["lastHostID"],
                         "00000000-0000-4000-8000-00000000000a")
        self.assertEqual(by_id["00000000-0000-4000-8000-000000000002"]["icon"], "cloud")
        self.assertEqual(by_id["00000000-0000-4000-8000-000000000002"]["locators"],
                         ["https://vps.example-tailnet.ts.net", "ssh://vps"])
        self.assertEqual(by_id["00000000-0000-4000-8000-000000000001"]["name"], "homeserver")
        self.assertIn("11111111-1111-1111-1111-111111111111", by_id)


if __name__ == "__main__":
    unittest.main()
