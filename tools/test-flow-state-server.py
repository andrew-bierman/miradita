#!/usr/bin/env python3
"""Loopback-only synthetic loading/offline/recovery fixture; no external requests."""
from http.server import BaseHTTPRequestHandler, HTTPServer, ThreadingHTTPServer
import json
import threading
import time

phase = 'loading'
lock = threading.Lock()

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        global phase
        with lock:
            if self.path == '/__fixture__/offline':
                phase = 'offline'
            elif self.path == '/__fixture__/recover':
                phase = 'recovered'
            current = phase
        if self.path.startswith('/__fixture__/'):
            self.reply(200, {'fixture': 'flow-states-v1', 'phase': current})
        elif self.path == '/summary':
            if current == 'loading':
                time.sleep(8)
                with lock:
                    if phase == 'loading':
                        phase = 'healthy'
                    current = phase
            if current == 'offline':
                self.reply(503, {'fixture': 'flow-states-v1'})
            else:
                self.reply(200, {'state': 'Fresh', 'age': '0s', 'pending': 9 if current == 'recovered' else 12})
        else:
            self.reply(404, {})

    def reply(self, status, payload):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

class LoopbackHTTPServer(ThreadingHTTPServer):
    def server_bind(self):
        super(HTTPServer, self).server_bind()
        self.server_name, self.server_port = self.server_address[:2]


if __name__ == '__main__':
    with LoopbackHTTPServer(('127.0.0.1', 0), Handler) as server:
        print(json.dumps({'fixture': 'flow-states-v1', 'origin': f'http://127.0.0.1:{server.server_port}'}), flush=True)
        server.serve_forever()
