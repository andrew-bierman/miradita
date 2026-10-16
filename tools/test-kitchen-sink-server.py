#!/usr/bin/env python3
"""Bounded foreground localhost-only synthetic kitchen-sink fixture; never live data.

Run with --duration 600 --output-dir .build/KitchenFixture-UNIQUE. Only a fresh
output directory is accepted. Read the JSON ready line for configuration paths.
No upstream requests, credentials, services, background jobs, or real URLs are used.
"""
import argparse
from copy import deepcopy
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import signal
import time
from urllib.parse import urlsplit

FIXTURES = Path(__file__).resolve().parents[1] / 'Tests/DashboardCoreTests/Fixtures'
TITLE = 'DEMO FIXTURES — Kitchen sink'


def documents(origin, scenario="mixed"):
    if scenario not in ("mixed", "healthy"):
        raise ValueError("Unknown fixture scenario")
    def read(name):
        return json.loads((FIXTURES / ('kitchen-sink-' + name + '.json')).read_text())
    deployment, layout, responses = read('deployment'), read('layout'), read('payloads')
    deployment.pop('boardURL', None)
    layout['title'] = TITLE + (' — Healthy' if scenario == 'healthy' else '')
    # The host collection requires Beszel auth; this server never impersonates it.
    layout['cards'] = [card for card in layout['cards'] if card['type'] != 'hosts']
    for source in deployment['sources']:
        source['endpoint'] = origin + urlsplit(source['endpoint']).path
        source.pop('homepage', None)
        source['title'] = 'DEMO · ' + source['title']
        source['provenance'] = 'fixture'
    for card in layout['cards']:
        card['title'] = 'DEMO · ' + card['title']
    series = deepcopy(deployment['sources'][0])
    series.update(id='example:series', title='DEMO · Observed fixture samples', presentation='timeSeries', endpoint=origin + '/series')
    series['freshness']['timestampKey'] = 'checked_at'
    series['fields'] = [dict(key='sample', label='Synthetic sample', kind='number', unit='units', detail='Synthetic server clock; not host telemetry')]
    deployment['sources'].append(series)
    layout['cards'].append(dict(id='example:series', type='timeSeries', title=series['title'], binding={'source': series['id']}, density='standard'))
    labels = {'example:queue': 'Queue counters', 'example:workers': 'Worker list', 'example:health': 'Service health',
              'example:capacity': 'Storage capacity', 'example:activity': 'Observed agents', 'example:series': 'Observed fixture samples'}
    expectations = {'title': layout['title'], 'provenance': 'DEMO DATA', 'cards': [dict(accessibilityID='widget-' + c['id'], expectedText=labels[c['id']], detailID='widget-detail-' + c['id']) for c in layout['cards']]}
    if scenario == 'healthy':
        responses['/queue'] = dict(state='Fresh', age='0s', pending=7, claimed=2)
        responses['/workers'] = dict(state='Fresh', age='0s', gateway='Running', heartbeat='Healthy')
        responses['/health'] = dict(state='Fresh', age='0s', status='ok')
        responses['/capacity'] = dict(state='Fresh', age='0s', used=42)
        responses['/activity']['sessions'] = [dict(id='synthetic-idle-session', state='idle', observedAt='2027-01-15T08:00:00Z', evidence='validated-idle', sequence=1)]
        # A known idle observation does not imply complete coverage of all sessions.
        states = ['Pending', 'Healthy', 'Healthy', '42', 'Last observed idle', 'Synthetic example history']
        for card, expected_state in zip(expectations['cards'], states):
            card['expectedState'] = expected_state
            card['absentText'] = ['Source authorization required', 'Source unavailable', 'Unavailable', 'No sample available', 'Stale sample']
        expectations['cards'][-1]['minimumSeriesSamples'] = 2
    return deployment, layout, expectations, responses


def response(path, state, elapsed):
    tick = int(elapsed // state['sample_interval'])
    age = int(elapsed - tick * state['sample_interval'])
    checked = state['epoch'] + tick * state['sample_interval']
    if path == '/series':
        return {'state': 'Fresh', 'age': str(age) + 's', 'checked_at': datetime.fromtimestamp(checked, timezone.utc).isoformat(timespec='milliseconds').replace('+00:00', 'Z'), 'sample': [12, 24, 18, 30][tick % 4]}
    value = deepcopy(state['responses'].get(path))
    if value is None:
        return None
    if path == '/activity':
        value['collectorCheckedAt'] = datetime.fromtimestamp(checked, timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')
        if state.get('scenario') == 'healthy':
            for session in value['sessions']:
                session['observedAt'] = value['collectorCheckedAt']
                session['sequence'] = tick + 1
    # Existing deliberate auth/stale/unknown examples remain unchanged.
    return value


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(1)

    def log_message(self, *_):
        pass

    def do_GET(self):
        # Do not accept credentials even accidentally; no headers/content are logged.
        parts = urlsplit(self.path)
        if self.headers.get('Authorization') or self.headers.get('Cookie'):
            return self.reply(400, {'error': 'Fixture accepts no credentials'})
        if parts.query or parts.fragment:
            return self.reply(404, {})
        value = self.server.state['documents'].get(parts.path)
        if value is None:
            value = response(parts.path, self.server.state, time.monotonic() - self.server.state['started'])
        self.reply(404 if value is None else 200, {} if value is None else value)

    def reply(self, status, value):
        body = json.dumps(value, separators=(',', ':')).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            pass


class DeadlineReached(BaseException):
    pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--duration', type=int, default=600, choices=range(1, 1801), metavar='1..1800')
    parser.add_argument('--sample-interval', type=int, default=2, choices=range(1, 61), metavar='1..60')
    parser.add_argument('--output-dir', type=Path)
    parser.add_argument('--scenario', choices=['mixed', 'healthy'], default='mixed')
    args = parser.parse_args()
    with HTTPServer(('127.0.0.1', 0), Handler) as server:
        origin = 'http://127.0.0.1:' + str(server.server_port)
        deployment, layout, expectations, responses = documents(origin, args.scenario)
        docs = {'/deployment': deployment, '/layout': layout, '/expectations': expectations}
        paths = {}
        if args.output_dir:
            args.output_dir.mkdir(mode=0o700, parents=False, exist_ok=False)
            for route, value in docs.items():
                path = args.output_dir / (route[1:] + '.json')
                with path.open('x') as handle:
                    path.chmod(0o600)
                    json.dump(value, handle, indent=2)
                    handle.write('\n')
                paths[route[1:]] = str(path.resolve())
        server.state = {'documents': docs, 'responses': responses, 'sample_interval': args.sample_interval,
                        'started': time.monotonic(), 'epoch': time.time(), 'scenario': args.scenario}
        server.timeout = 0.25
        def deadline(_signal, _frame):
            raise DeadlineReached()
        previous = signal.signal(signal.SIGALRM, deadline)
        signal.setitimer(signal.ITIMER_REAL, args.duration)
        print(json.dumps({'fixture': 'synthetic-kitchen-sink-v1', 'title': layout['title'], 'scenario': args.scenario, 'origin': origin,
                          'duration_seconds': args.duration, 'files': paths}), flush=True)
        try:
            while True:
                server.handle_request()
        except (DeadlineReached, KeyboardInterrupt):
            pass
        finally:
            signal.setitimer(signal.ITIMER_REAL, 0)
            signal.signal(signal.SIGALRM, previous)
    print(json.dumps({'fixture': 'synthetic-kitchen-sink-v1', 'stopped': True}), flush=True)


if __name__ == '__main__':
    main()
