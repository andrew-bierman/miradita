"""Checks that the hub fixture follows the PocketBase rules the app depends on."""
from datetime import datetime, timedelta, timezone
import http.client
import json
import os
from pathlib import Path
import subprocess
import sys
import threading
import time
import unittest
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

import beszel_hub as hub


class HubTests(unittest.TestCase):
    def setUp(self):
        self.server = hub.HubServer()
        thread = threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.02})
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def request(self, path, token=None, body=None, method=None):
        request = Request(self.server.origin + path, method=method,
                          data=json.dumps(body).encode() if body is not None else None)
        if token:
            request.add_header("Authorization", token)
        try:
            with urlopen(request, timeout=5) as response:
                return response.status, json.load(response)
        except HTTPError as error:
            with error:
                return error.code, json.load(error)

    def sign_in(self, password=hub.PASSWORD):
        return self.request("/api/collections/users/auth-with-password",
                            body={"identity": hub.EMAIL, "password": password})

    def refresh(self, token):
        return self.request("/api/collections/users/auth-refresh", token=token, method="POST")

    def list(self, collection, token=None, **query):
        return self.request(f"/api/collections/{collection}/records?{urlencode(query)}", token=token)

    def switch(self, scenario):
        status, _ = self.request(f"/__fixture__/scenario?name={scenario}", method="POST")
        self.assertEqual(status, 200)

    def counts(self):
        return self.request("/__fixture__/state")[1]["counts"]

    def token(self):
        status, auth = self.sign_in()
        self.assertEqual(status, 200)
        return auth["token"]

    def test_healthy_hub_lists_three_computers_and_current_history(self):
        token = self.token()
        status, page = self.list("systems", token, page=1, perPage=100)
        self.assertEqual(status, 200)
        self.assertEqual([row["name"] for row in page["items"]], ["Hub Server", "Hub Studio", "Hub Travel"])
        self.assertEqual({row["status"] for row in page["items"]}, {"up"})
        self.assertEqual(page["totalPages"], 1)
        for row in page["items"]:
            _, history = self.list("system_stats", token, sort="-created", perPage=60,
                                   filter=f"system = '{row['id']}' && type = '1m'")
            self.assertEqual(len(history["items"]), 60)
            newest = datetime.fromisoformat(history["items"][0]["created"])
            self.assertLess(datetime.now(timezone.utc) - newest, timedelta(minutes=2))
            self.assertEqual(history["items"][0]["stats"]["cpu"], row["info"]["cpu"])

    def test_wrong_password_is_rejected_with_400(self):
        status, error = self.sign_in(password="wrong")
        self.assertEqual((status, error["status"]), (400, 400))
        self.assertEqual(self.counts(), {"auth_400": 1})

    def test_guest_list_is_empty_and_refresh_is_401(self):
        for token in (None, "not-a-token"):
            status, page = self.list("systems", token)
            self.assertEqual((status, page["items"], page["totalItems"]), (200, [], 0))
            self.assertEqual(self.refresh(token)[0], 401)

    def test_expired_token_lists_nothing_and_a_new_sign_in_recovers(self):
        token = self.token()
        self.switch("expired")
        status, page = self.list("systems", token)
        self.assertEqual((status, page["items"]), (200, []))
        self.assertEqual(self.refresh(token)[0], 401)
        self.assertEqual(len(self.list("systems", self.token())[1]["items"]), 3)
        self.assertEqual(self.list("systems", token)[1]["items"], [])

    def test_refresh_issues_a_new_token_for_the_same_account(self):
        first = self.sign_in()[1]
        status, second = self.refresh(first["token"])
        self.assertEqual(status, 200)
        self.assertNotEqual(first["token"], second["token"])
        self.assertEqual(first["record"]["id"], second["record"]["id"])
        # PocketBase tokens have no server state: the old one works until it expires.
        for auth in (first, second):
            self.assertEqual(len(self.list("systems", auth["token"])[1]["items"]), 3)

    def test_type_filter_with_created_bound_returns_matching_rows_newest_first(self):
        token = self.token()
        bound = hub.wire_date(datetime.now(timezone.utc) - timedelta(hours=6))
        system = hub.COMPUTERS[0]["id"]
        status, page = self.list("system_stats", token, sort="-created", perPage=100,
                                 filter=f"system = '{system}' && type = '20m' && created > '{bound}'")
        self.assertEqual(status, 200)
        dates = [row["created"] for row in page["items"]]
        self.assertEqual(len(dates), 18)
        self.assertEqual(dates, sorted(dates, reverse=True))
        self.assertGreater(min(dates), bound)
        self.assertEqual({(row["type"], row["system"]) for row in page["items"]}, {("20m", system)})

    def test_every_record_type_covers_its_range_within_one_hundred_rows(self):
        token = self.token()
        expected = {"1m": 60, "10m": 72, "20m": 72, "120m": 84, "480m": 90}
        for kind, rows in expected.items():
            _, page = self.list("system_stats", token, perPage=100, sort="-created",
                                filter=f"system = '{hub.COMPUTERS[1]['id']}' && type = '{kind}'")
            self.assertEqual((page["totalItems"], page["totalPages"]), (rows, 1), kind)

    def test_peak_is_at_the_same_wall_clock_time_across_clock_changes(self):
        previous = os.environ.get("TZ")

        def restore():
            os.environ.pop("TZ", None) if previous is None else os.environ.update(TZ=previous)
            time.tzset()
        self.addCleanup(restore)
        os.environ["TZ"] = "America/New_York"
        time.tzset()
        # Just after each clock change, the latest 03:12 is still the day before, at the old offset.
        for now, expected in (("2026-03-08T07:05:00+00:00", "2026-03-07T03:12:00-05:00"),
                              ("2026-03-08T12:00:00+00:00", "2026-03-08T03:12:00-04:00"),
                              ("2026-11-01T07:30:00+00:00", "2026-10-31T03:12:00-04:00"),
                              ("2026-11-01T18:00:00+00:00", "2026-11-01T03:12:00-05:00")):
            with self.subTest(now=now):
                self.assertEqual(hub.peak_date(datetime.fromisoformat(now)), datetime.fromisoformat(expected))

    def test_known_peak_is_the_highest_value_of_the_last_24_hours(self):
        token = self.token()
        peak = self.request("/__fixture__/state")[1]["peak"]
        _, page = self.list("system_stats", token, perPage=100,
                            filter=f"system = '{peak['system']}' && type = '20m'")
        highest = max(page["items"], key=lambda row: row["stats"]["cpu"])
        self.assertEqual((highest["stats"]["cpu"], highest["created"]), (peak["cpu"], peak["created"]))
        local = datetime.fromisoformat(peak["created"]).astimezone()
        self.assertEqual((local.hour, local.minute), (3, 12))

    def test_paging_and_unsupported_filters(self):
        token = self.token()
        _, page = self.list("systems", token, page=2, perPage=2)
        self.assertEqual((len(page["items"]), page["totalPages"]), (1, 2))
        for bad in ("system ~ 'x'", "nonsense", "missing = 'x'"):
            self.assertEqual(self.list("system_stats", token, filter=bad)[0], 400, bad)

    def test_one_history_fails_while_the_others_load(self):
        token = self.token()
        self.switch("history-failing")
        statuses = [self.list("system_stats", token, filter=f"system = '{row['id']}' && type = '1m'")[0]
                    for row in hub.COMPUTERS]
        self.assertEqual(statuses, [200, 500, 200])

    def test_down_and_paused_computers_stop_reporting(self):
        token = self.token()
        for scenario in ("down", "paused"):
            self.switch(scenario)
            rows = self.list("systems", token)[1]["items"]
            self.assertEqual([row["status"] for row in rows], ["up", scenario, "up"])
            _, page = self.list("system_stats", token, sort="-created", perPage=1,
                                filter=f"system = '{hub.AFFECTED}' && type = '1m'")
            age = datetime.now(timezone.utc) - datetime.fromisoformat(page["items"][0]["created"])
            self.assertGreater(age, timedelta(minutes=9))

    def test_no_computers_keeps_the_session_valid(self):
        token = self.token()
        self.switch("empty")
        self.assertEqual(self.list("systems", token)[1]["items"], [])
        self.assertEqual(self.refresh(token)[0], 200)

    def test_offline_drops_connections_then_recovers(self):
        token = self.token()
        self.switch("offline")
        for method, path in (("GET", "/api/collections/systems/records"),
                             ("POST", "/api/collections/users/auth-refresh")):
            connection = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=5)
            self.addCleanup(connection.close)
            connection.request(method, path, headers={"Authorization": token})
            with self.assertRaises((http.client.RemoteDisconnected, ConnectionResetError)):
                connection.getresponse()
        self.switch("healthy")
        self.assertEqual(len(self.list("systems", token)[1]["items"]), 3)

    def test_alerts_have_an_active_and_a_resolved_row(self):
        token = self.token()
        rows = self.list("alerts_history", token, sort="-created", perPage=50)[1]["items"]
        self.assertEqual([bool(row["resolved"]) for row in rows], [False, True])
        self.assertLess(rows[1]["created"], rows[1]["resolved"])
        self.switch("down")
        self.assertIn("Status", [row["name"] for row in self.list("alerts_history", token)[1]["items"]])

    def test_an_alert_can_start_and_end(self):
        token = self.token()

        def raised():
            rows = self.list("alerts_history", token, sort="-created", perPage=50)[1]["items"]
            return [(row["name"], bool(row["resolved"])) for row in rows if row["system"] == hub.AFFECTED]

        self.assertEqual(self.request("/__fixture__/alert?name=resolved", method="POST")[0], 404)
        self.assertEqual(raised(), [])
        self.assertEqual(self.request("/__fixture__/alert?name=raised", method="POST")[0], 200)
        self.assertEqual(raised(), [("Memory", False)])
        self.assertEqual(len(self.list("alerts_history", token, filter="resolved = ''")[1]["items"]), 2)
        self.request("/__fixture__/alert?name=resolved", method="POST")
        self.assertEqual(raised(), [("Memory", True)])
        self.assertEqual(self.list("alerts_history")[1]["items"], [], "A guest must see no alerts")
        self.request("/__fixture__/reset", method="POST")
        token = self.token()
        self.assertEqual(raised(), [])

    def test_counts_name_the_record_type_and_reset_clears_them(self):
        token = self.token()
        self.list("system_stats", token, filter=f"system = '{hub.AFFECTED}' && type = '20m'")
        self.assertEqual(self.counts(), {"auth_200": 1, "stats_20m_200": 1})
        self.request("/__fixture__/reset", method="POST")
        self.assertEqual(self.counts(), {})
        self.assertEqual(self.list("systems", token)[1]["items"], [])

    def test_malformed_content_length_is_a_failed_sign_in_not_a_dropped_connection(self):
        for length in ("abc", "-5", ""):
            with self.subTest(length=length):
                connection = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=5)
                self.addCleanup(connection.close)
                connection.putrequest("POST", "/api/collections/users/auth-with-password")
                connection.putheader("Content-Length", length)
                connection.endheaders()
                response = connection.getresponse()
                self.assertEqual(response.status, 400)
                response.read()

    def test_unknown_routes_and_scenarios_are_404(self):
        self.assertEqual(self.request("/api/collections/secrets/records")[0], 404)
        self.assertEqual(self.request("/__fixture__/scenario?name=unknown", method="POST")[0], 404)

    def test_command_prints_a_loopback_origin_first(self):
        script = Path(hub.__file__)
        with subprocess.Popen([sys.executable, "-u", script, "--duration", "30"],
                              stdout=subprocess.PIPE, text=True) as process:
            try:
                ready = json.loads(process.stdout.readline())
            finally:
                process.terminate()
        self.assertEqual(ready["fixture"], hub.FIXTURE)
        self.assertRegex(ready["origin"], r"^http://127\.0\.0\.1:\d+$")


if __name__ == "__main__":
    unittest.main()
