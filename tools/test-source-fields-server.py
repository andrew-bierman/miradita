#!/usr/bin/env python3
"""Local synthetic source-field UI fixture. Never proxies or contacts external services."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import threading

PAYLOAD = {"pending": 12, "inventory": {"available": 37, "unreported": None},
           "workers": [{"name": "Sample worker", "active": True}],
           "provenance": "Synthetic source-fields fixture"}


BOARD = [{"name": "Work", "services": [{"name": "Queue", "widgets": [{
    "type": "customapi", "service_group": "Work", "service_name": "Queue", "index": 0,
    "mappings": [{"field": "pending", "label": "Waiting"},
                 {"field": "unconfigured", "unknown": {"nested": [0, None, True]}}],
    "extra": {"synthetic": True}
}]}]}]

def ownership_service(name, label, group="Work"):
    return {"name": name, "widgets": [{"type": "customapi", "service_group": group,
        "service_name": name, "index": 0, "mappings": [{"field": "pending", "label": label}],
        "synthetic": True}]}


OWNERSHIP_BOARDS = {
    "one": [{"name": "Work", "services": [ownership_service("Queue", "Waiting"),
        ownership_service("Archive", "Archived jobs")]},
        {"name": "Storage", "services": [ownership_service("Queue", "Stored jobs", group="Storage")]}],
    "two": [{"name": "Work", "services": [ownership_service("New arrival", "New jobs"),
        ownership_service("Queue", "Waiting after update")]}]
}
# Same-named services across groups and two widgets of one service remain distinct.
OWNERSHIP_BOARDS["one"][0]["services"][0]["widgets"].append({"type": "customapi",
    "service_group": "Work", "service_name": "Queue", "index": 1,
    "mappings": [{"field": "pending", "label": "Secondary jobs"}], "synthetic": True})
ownership_generation = "one"
ownership_lock = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        global ownership_generation
        valid = self.path in ("/summary", "/board", "/ownership/board", "/__fixture__/ownership/one", "/__fixture__/ownership/two", "/source-identity", "/source-identity/unauthorized")
        if self.path.startswith("/__fixture__/ownership/") and valid:
            with ownership_lock:
                ownership_generation = self.path.rsplit("/", 1)[1]
                payload = {"fixture": "ownership-two-generations-v1", "generation": ownership_generation}
        elif self.path == "/ownership/board":
            with ownership_lock:
                payload = OWNERSHIP_BOARDS[ownership_generation]
        elif self.path == "/source-identity":
            payload = {"observed": 731, "transport_marker": "configured-source-http"}
        elif self.path == "/source-identity/unauthorized":
            payload = {"error": "Synthetic authorization failure"}
        else:
            payload = BOARD if self.path == "/board" else PAYLOAD
        body = json.dumps(payload if valid else {"error": "Unknown fixture route"}).encode()
        self.send_response(401 if self.path == "/source-identity/unauthorized" else 200 if valid else 404)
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
