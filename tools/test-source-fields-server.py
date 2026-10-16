#!/usr/bin/env python3
"""Local synthetic source-field UI fixture. Never proxies or contacts external services."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json

PAYLOAD = {"pending": 12, "inventory": {"available": 37, "unreported": None},
           "workers": [{"name": "Sample worker", "active": True}],
           "provenance": "Synthetic source-fields fixture"}


BOARD = [{"name": "Work", "services": [{"name": "Queue", "widgets": [{
    "type": "customapi", "service_group": "Work", "service_name": "Queue", "index": 0,
    "mappings": [{"field": "pending", "label": "Waiting"},
                 {"field": "unconfigured", "unknown": {"nested": [0, None, True]}}],
    "extra": {"synthetic": True}
}]}]}]

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        valid = self.path in ("/summary", "/board")
        payload = BOARD if self.path == "/board" else PAYLOAD
        body = json.dumps(payload if valid else {"error": "Unknown fixture route"}).encode()
        self.send_response(200 if valid else 404)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        print(json.dumps({"fixture": "source-fields-v1",
                          "origin": f"http://127.0.0.1:{server.server_port}"}), flush=True)
        server.serve_forever()
