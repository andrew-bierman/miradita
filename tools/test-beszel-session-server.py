#!/usr/bin/env python3
"""Ephemeral localhost-only Beszel contract fixture. No real credentials or upstreams.

Run explicitly: python3 tools/test-beszel-session-server.py --duration 600
Read the JSON ready line and pass its origin to TEST_RUNNER_MIRADITA_SESSION_FIXTURE_ORIGIN.
The server binds127.0.0.1:0 only, exits after duration or Ctrl-C, and logs only
route categories/status/counters. Never use a real account/password with it.
"""
import argparse
from collections import Counter
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import time
from urllib.parse import urlsplit

EMAIL = 'session-e2e@example.invalid'
PASSWORD = 'synthetic-test-only'
TOKEN = 'synthetic-session-fixture-token-not-a-real-credential'
ACCOUNT = 'fixtureaccount1'
HOST_ID = 'sessionfixture1'
HOST_NAME = 'SESSION E2E FIXTURE'


def payload(kind):
    now = datetime.now(timezone.utc).isoformat(timespec='milliseconds').replace('+00:00', 'Z')
    if kind == 'auth': return {'token': TOKEN, 'record': {'id': ACCOUNT}}
    items = ([{'id': HOST_ID, 'name': HOST_NAME, 'status': 'up', 'updated': now,
               'info': {'cpu': 17, 'mp': 31, 'dp': 43, 'bb': 2048}}]
             if kind == 'systems' else [{'created': now, 'stats': {'cpu': 17, 'mp': 31}}])
    return {'items': items, 'totalPages': 1, 'page': 1, 'perPage': 100, 'totalItems': len(items)}


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(3)

    def log_message(self, *_): pass

    def reply(self, status, value, route):
        self.server.counts[route + '_' + str(status)] += 1
        body = json.dumps(value, separators=(',', ':')).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        try: self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError): pass
        print(json.dumps({'route': route, 'status': status, 'count': self.server.counts[route + '_' + str(status)]}), flush=True)

    def do_POST(self):
        if urlsplit(self.path).path == '/api/collections/users/auth-refresh':
            valid = self.headers.get('Authorization') == TOKEN
            self.reply(200 if valid else 401, payload('auth') if valid else {}, 'refresh'); return
        if urlsplit(self.path).path != '/api/collections/users/auth-with-password':
            self.reply(404, {}, 'unknown'); return
        try:
            length = int(self.headers.get('Content-Length', '0'))
            if not 0 < length <= 4096: raise ValueError()
            data = json.loads(self.rfile.read(length))
            valid = data == {'identity': EMAIL, 'password': PASSWORD}
        except (ValueError, TypeError, OSError): valid = False
        self.reply(200 if valid else 400, payload('auth') if valid else {}, 'auth')

    def do_GET(self):
        path = urlsplit(self.path).path
        if path == '/__fixture__/counts':
            self.reply(200, {'fixture': 'beszel-session-e2e-v1', 'counts': dict(self.server.counts)}, 'counts'); return
        routes = {'/api/collections/systems/records': 'systems', '/api/collections/system_stats/records': 'stats'}
        kind = routes.get(path)
        if kind is None: self.reply(404, {}, 'unknown'); return
        if self.headers.get('Authorization') != TOKEN:
            self.reply(401, {}, kind); return
        time.sleep(self.server.response_delay)
        self.reply(200, payload(kind), kind)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--duration', type=int, default=600, choices=range(1, 1801), metavar='1..1800')
    parser.add_argument('--response-delay', type=float, default=0)
    args = parser.parse_args()
    if not 0 <= args.response_delay <= 5: parser.error('response delay must be between 0 and 5 seconds')
    with HTTPServer(('127.0.0.1', 0), Handler) as server:
        server.counts = Counter()
        server.response_delay = args.response_delay
        server.timeout = 0.5
        print(json.dumps({'fixture': 'beszel-session-e2e-v1', 'origin': 'http://127.0.0.1:' + str(server.server_port)}), flush=True)
        deadline = time.monotonic() + args.duration
        try:
            while time.monotonic() < deadline: server.handle_request()
        except KeyboardInterrupt: pass
        finally: print(json.dumps({'final_counts': dict(server.counts)}), flush=True)

if __name__ == '__main__': main()
