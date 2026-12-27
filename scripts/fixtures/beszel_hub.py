#!/usr/bin/env python3
"""Loopback-only Beszel hub that follows PocketBase's rules. No real accounts or upstreams.

Run: python3 scripts/fixtures/beszel_hub.py
The first output line is JSON with the origin. The server binds 127.0.0.1 on a free port
and exits after --duration seconds. It never prints tokens or request bodies.

Rules copied from PocketBase, because the app depends on them:
- A list request with a bad or expired token is a guest request: 200 with no items, not 401.
- auth-refresh with a bad token is 401. A wrong password is 400.
- An unsupported filter is 400.

Test controls, which need no token:
- POST /__fixture__/reset forgets every token, count and scenario.
- POST /__fixture__/scenario?name=NAME switches the scenario. "expired" also revokes every token
  issued so far, so a new sign-in works again.
- POST /__fixture__/alert?name=raised starts a memory alert on the affected computer, and
  name=resolved ends it.
- GET /__fixture__/state returns the scenario, the request counts and the known 24 hour peak.
"""
import argparse
from collections import Counter
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import math
import re
import socket
import threading
from urllib.parse import parse_qs, urlsplit

FIXTURE = "beszel-hub-v1"
EMAIL = "hub-e2e@example.invalid"
PASSWORD = "synthetic-hub-only"
ACCOUNT = "hubaccount00001"
SCENARIOS = ("healthy", "offline", "expired", "history-failing", "down", "paused", "empty")
PEAK_CPU = 91.0

# type: (minutes between samples, minutes kept)
RECORD_TYPES = {
    "1m": (1, 60),
    "10m": (10, 12 * 60),
    "20m": (20, 24 * 60),
    "120m": (120, 7 * 24 * 60),
    "480m": (480, 30 * 24 * 60),
}
# The first computer has the known peak. The second one fails, goes down or is paused.
COMPUTERS = (
    {"id": "hubserver000001", "name": "Hub Server", "cpu": 37.0, "mp": 52.0, "dp": 61.0},
    {"id": "hubstudio000001", "name": "Hub Studio", "cpu": 24.0, "mp": 45.0, "dp": 33.0},
    {"id": "hubtravel000001", "name": "Hub Travel", "cpu": 12.0, "mp": 28.0, "dp": 74.0},
)
AFFECTED = COMPUTERS[1]["id"]
# The affected computer's reading while its history fails, so a new value beside an old chart is visible.
FAILING_CPU = 63.0


def wire_date(date):
    """PocketBase's UTC date format, which also sorts as text."""
    return date.astimezone(timezone.utc).strftime("%Y-%m-%d %H:%M:%S.") + f"{date.microsecond // 1000:03d}Z"


def peak_date(now):
    """The latest 03:12 in this machine's time zone. A simulator uses the same zone."""
    # Wall-clock dates have no offset, so 03:12 stays 03:12 on either side of a clock change.
    peak = now.astimezone().replace(tzinfo=None, hour=3, minute=12, second=0, microsecond=0)
    if peak.astimezone() > now:
        peak -= timedelta(days=1)
    return peak.astimezone(timezone.utc)


def system_rows(scenario, now):
    if scenario == "empty":
        return []
    rows = []
    for computer in COMPUTERS:
        status, updated = "up", now
        if computer["id"] == AFFECTED and scenario in ("down", "paused"):
            status, updated = scenario, now - timedelta(minutes=10)
        cpu = FAILING_CPU if computer["id"] == AFFECTED and scenario == "history-failing" else computer["cpu"]
        rows.append({
            "id": computer["id"], "name": computer["name"], "status": status,
            "created": wire_date(now - timedelta(days=90)), "updated": wire_date(updated),
            "info": {"cpu": cpu, "mp": computer["mp"], "dp": computer["dp"],
                     "bb": 2048, "u": 172_800, "v": "0.21.0", "la": [0.8, 0.6, 0.4]},
        })
    return rows


def stats_rows(scenario, now):
    """Every record that a hub still keeps, for every computer and record type."""
    peak = peak_date(now)
    minute = now.replace(second=0, microsecond=0)
    rows = []
    for computer in COMPUTERS if scenario != "empty" else ():
        stopped = computer["id"] == AFFECTED and scenario in ("down", "paused")
        latest = now - timedelta(minutes=10) if stopped else now
        for kind, (interval, kept) in RECORD_TYPES.items():
            # One minute samples follow the clock. Longer ones share the peak's phase.
            anchor = minute if kind == "1m" else peak
            step = timedelta(minutes=interval)
            date = anchor + math.floor((now - anchor) / step) * step
            index = 0
            while date > now - timedelta(minutes=kept):
                if date <= latest:
                    cpu = computer["cpu"] if index == 0 else computer["cpu"] + 8 * math.sin(index / 3)
                    if kind == "20m" and date == peak and computer is COMPUTERS[0]:
                        cpu = PEAK_CPU
                    rows.append({
                        "id": f"{computer['id'][3:9]}{kind}{index}", "system": computer["id"], "type": kind,
                        "created": wire_date(date),
                        "stats": {"cpu": round(cpu, 2), "mp": computer["mp"], "m": 16, "mu": 8, "mb": 2,
                                  "d": 512, "du": round(5.12 * computer["dp"], 2), "dp": computer["dp"],
                                  "b": [1024, 2048], "dio": [4096, 1024], "la": [0.8, 0.6, 0.4]},
                    })
                date -= step
                index += 1
    return rows


def alert_rows(scenario, now):
    if scenario == "empty":
        return []
    rows = [
        {"id": "hubalertactive1", "system": COMPUTERS[0]["id"], "name": "Disk", "monitor_name": "",
         "value": 61.0, "created": wire_date(now - timedelta(minutes=40)), "resolved": ""},
        {"id": "hubalertsolved1", "system": COMPUTERS[2]["id"], "name": "CPU", "monitor_name": "",
         "value": 88.0, "created": wire_date(now - timedelta(hours=5)),
         "resolved": wire_date(now - timedelta(hours=4, minutes=30))},
    ]
    if scenario == "down":
        rows.append({"id": "hubalertstatus1", "system": AFFECTED, "name": "Status", "monitor_name": "",
                     "value": 0, "created": wire_date(now - timedelta(minutes=10)), "resolved": ""})
    return rows


def raised_rows(raised, resolved):
    """The alert that /__fixture__/alert starts and ends."""
    if raised is None:
        return []
    return [{"id": "hubalertraised1", "system": AFFECTED, "name": "Memory", "monitor_name": "", "value": 93.0,
             "created": wire_date(raised), "resolved": wire_date(resolved) if resolved else ""}]


CLAUSE = re.compile(r"\s*([a-z_]+)\s*(=|!=|>=|<=|>|<)\s*(?:'([^']*)'|\"([^\"]*)\")\s*")
COMPARISONS = {
    "=": lambda a, b: a == b, "!=": lambda a, b: a != b, ">": lambda a, b: a > b,
    ">=": lambda a, b: a >= b, "<": lambda a, b: a < b, "<=": lambda a, b: a <= b,
}


def apply_query(rows, query):
    """Filter, sort and page like a PocketBase list. Raises ValueError for what it cannot do."""
    for clause in query["filter"].split("&&") if query.get("filter") else ():
        match = CLAUSE.fullmatch(clause)
        if not match:
            raise ValueError("unsupported filter")
        field, operator, single, double = match.groups()
        wanted = single if single is not None else double
        if any(field not in row for row in rows):
            raise ValueError("unknown filter field")
        rows = [row for row in rows if COMPARISONS[operator](str(row[field]), wanted)]
    sort = query.get("sort", "")
    if sort:
        field = sort.lstrip("+-")
        if any(field not in row for row in rows):
            raise ValueError("unknown sort field")
        rows = sorted(rows, key=lambda row: str(row[field]), reverse=sort.startswith("-"))
    page = max(1, int(query.get("page", 1)))
    size = min(1000, max(1, int(query.get("perPage", 30))))
    return {"page": page, "perPage": size, "totalItems": len(rows),
            "totalPages": math.ceil(len(rows) / size), "items": rows[(page - 1) * size:page * size]}


class Hub:
    """State shared by all request threads."""
    def __init__(self):
        self.lock = threading.Lock()
        self.issued = 0
        self.reset()

    def reset(self):
        self.scenario = "healthy"
        self.raised = self.resolved = None
        self.tokens = set()
        self.counts = Counter()

    def switch(self, scenario):
        self.scenario = scenario
        if scenario == "expired":
            self.tokens.clear()

    def change_alert(self, name):
        if name == "raised":
            self.raised, self.resolved = datetime.now(timezone.utc), None
        else:
            self.resolved = datetime.now(timezone.utc)

    def issue_token(self):
        # The number keeps rising across resets, so an old token never becomes valid again.
        self.issued += 1
        token = f"synthetic-hub-token-{self.issued}"
        self.tokens.add(token)
        return token


class Handler(BaseHTTPRequestHandler):
    LISTS = {"systems": system_rows, "system_stats": stats_rows, "alerts_history": alert_rows}

    def setup(self):
        super().setup()
        self.connection.settimeout(5)

    def log_message(self, *_):
        pass

    @property
    def hub(self):
        return self.server.hub

    def reply(self, status, value, counted=None):
        if counted:
            with self.hub.lock:
                self.hub.counts[f"{counted}_{status}"] += 1
        body = json.dumps(value, separators=(",", ":")).encode()
        try:
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def fail(self, status, message, counted=None):
        self.reply(status, {"status": status, "message": message, "data": {}}, counted)

    def hang_up(self):
        """Close without an answer, which the app sees as a lost connection."""
        with self.hub.lock:
            self.hub.counts["dropped"] += 1
        try:
            self.connection.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

    def body(self):
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            # A malformed length is an unreadable body, like an oversized one, not a crashed handler.
            length = 0
        return self.rfile.read(length) if 0 < length <= 4096 else b""

    def token(self):
        return (self.headers.get("Authorization") or "").removeprefix("Bearer ")

    def do_POST(self):
        url, body = urlsplit(self.path), self.body()
        if url.path.startswith("/__fixture__/"):
            self.control(url)
            return
        with self.hub.lock:
            offline = self.hub.scenario == "offline"
        if offline:
            self.hang_up()
            return
        if url.path == "/api/collections/users/auth-with-password":
            try:
                valid = json.loads(body) == {"identity": EMAIL, "password": PASSWORD}
            except ValueError:
                valid = False
            if valid:
                self.authenticated("auth")
            else:
                self.fail(400, "Failed to authenticate.", "auth")
        elif url.path == "/api/collections/users/auth-refresh":
            with self.hub.lock:
                valid = self.token() in self.hub.tokens
            if valid:
                self.authenticated("refresh")
            else:
                self.fail(401, "The request requires valid record authorization token.", "refresh")
        else:
            self.fail(404, "The requested resource wasn't found.", "unknown")

    def authenticated(self, counted):
        with self.hub.lock:
            token = self.hub.issue_token()
        self.reply(200, {"token": token, "record": {"id": ACCOUNT, "collectionName": "users"}}, counted)

    def control(self, url):
        name = parse_qs(url.query).get("name", [""])[0]
        with self.hub.lock:
            if url.path == "/__fixture__/reset":
                self.hub.reset()
            elif url.path == "/__fixture__/scenario" and name in SCENARIOS:
                self.hub.switch(name)
            elif url.path == "/__fixture__/alert" and (name == "raised" or name == "resolved" and self.hub.raised):
                self.hub.change_alert(name)
            else:
                name = None
        if name is None:
            self.fail(404, "Unknown control or scenario.")
        else:
            self.reply(200, self.state())

    def state(self):
        with self.hub.lock:
            scenario, counts = self.hub.scenario, dict(self.hub.counts)
        return {"fixture": FIXTURE, "scenario": scenario, "counts": counts,
                "peak": {"system": COMPUTERS[0]["id"], "type": "20m", "cpu": PEAK_CPU,
                         "created": wire_date(peak_date(datetime.now(timezone.utc)))}}

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/__fixture__/state":
            self.reply(200, self.state())
            return
        with self.hub.lock:
            scenario = self.hub.scenario
            signed_in = self.token() in self.hub.tokens
            raised = raised_rows(self.hub.raised, self.hub.resolved)
        if scenario == "offline":
            self.hang_up()
            return
        match = re.fullmatch(r"/api/collections/(\w+)/records", url.path)
        if not match or match[1] not in self.LISTS:
            self.fail(404, "Missing or invalid collection context.", "unknown")
            return
        collection = match[1]
        query = {key: values[0] for key, values in parse_qs(url.query).items()}
        counted = collection
        if collection == "system_stats":
            kind = re.search(r"type\s*=\s*'(\w+)'", query.get("filter", ""))
            counted = f"stats_{kind[1] if kind else 'any'}"
            if scenario == "history-failing" and signed_in and AFFECTED in query.get("filter", ""):
                self.fail(500, "Something went wrong while processing your request.", counted)
                return
        # A guest passes no list rule, so PocketBase filters out every row.
        rows = self.LISTS[collection](scenario, datetime.now(timezone.utc)) if signed_in else []
        if collection == "alerts_history" and signed_in:
            rows += raised
        try:
            page = apply_query(rows, query)
        except ValueError:
            self.fail(400, "Something went wrong while processing your request. Invalid filter.", counted)
            return
        self.reply(200, page, counted)


class HubServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self):
        super().__init__(("127.0.0.1", 0), Handler)
        self.hub = Hub()

    @property
    def origin(self):
        return f"http://127.0.0.1:{self.server_port}"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--duration", type=int, default=7200, help="Seconds before the server exits")
    args = parser.parse_args()
    with HubServer() as server:
        print(json.dumps({"fixture": FIXTURE, "origin": server.origin}), flush=True)
        stop = threading.Timer(args.duration, server.shutdown)
        stop.daemon = True
        stop.start()
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
