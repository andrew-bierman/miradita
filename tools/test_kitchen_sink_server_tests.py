"""Synthetic fixture tests; standard library only, no external traffic."""
import importlib.util
import json
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from urllib.error import HTTPError
from urllib.request import Request, urlopen

SCRIPT = Path(__file__).with_name('test-kitchen-sink-server.py')
spec = importlib.util.spec_from_file_location('kitchen_fixture', SCRIPT)
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)


class KitchenFixtureTests(unittest.TestCase):
    def test_configuration_has_five_native_families_and_no_live_or_beszel_bindings(self):
        deployment, layout, expectations, _ = fixture.documents('http://127.0.0.1:12345')
        self.assertEqual({s['presentation'] for s in deployment['sources']}, {'statistics', 'list', 'health', 'gauges', 'timeSeries'})
        self.assertTrue(layout['title'].startswith('DEMO'))
        self.assertEqual({c['binding']['source'] for c in layout['cards']}, {s['id'] for s in deployment['sources']})
        self.assertTrue(all(s['endpoint'].startswith('http://127.0.0.1:12345/') for s in deployment['sources']))
        self.assertTrue(all(c['title'].startswith('DEMO') for c in layout['cards']))
        self.assertTrue(all(s['provenance'] == 'fixture' for s in deployment['sources']))
        self.assertEqual(expectations['provenance'], 'DEMO DATA')
        self.assertEqual(len(expectations['cards']), len(layout['cards']))
        self.assertFalse(any('homepage' in s for s in deployment['sources']))

    def test_samples_are_repeatable_observations_and_states_remain_honest(self):
        _, _, _, responses = fixture.documents('http://127.0.0.1:12345')
        state = dict(responses=responses, epoch=1800000000, sample_interval=3)
        first = fixture.response('/series', state, 0)
        repeated = fixture.response('/series', state, 1)
        next_sample = fixture.response('/series', state, 3)
        self.assertEqual(first['checked_at'], repeated['checked_at'])
        self.assertEqual(first['sample'], repeated['sample'])
        self.assertNotEqual(first['checked_at'], next_sample['checked_at'])
        self.assertEqual(next_sample['sample'], 24)
        self.assertEqual(fixture.response('/queue', state, 0)['state'], 'Credential required')
        self.assertEqual(fixture.response('/capacity', state, 0)['state'], 'Stale')
        self.assertEqual(fixture.response('/activity', state, 0)['coverage'], 'connected-observed-sessions')
        self.assertIsNone(fixture.response('/not-a-route', state, 0))

    def test_healthy_scenario_is_fresh_with_valid_observed_idle_and_no_complete_claim(self):
        deployment, layout, expectations, responses = fixture.documents('http://127.0.0.1:12345', 'healthy')
        self.assertTrue(layout['title'].endswith('Healthy'))
        self.assertTrue(all(s['provenance'] == 'fixture' for s in deployment['sources']))
        state = dict(responses=responses, epoch=1800000000, sample_interval=3, scenario='healthy')
        self.assertEqual(fixture.response('/queue', state, 0)['pending'], 7)
        self.assertEqual(fixture.response('/workers', state, 0)['heartbeat'], 'Healthy')
        self.assertEqual(fixture.response('/health', state, 0)['status'], 'ok')
        self.assertEqual(fixture.response('/capacity', state, 0), dict(state='Fresh', age='0s', used=42))
        activity = fixture.response('/activity', state, 3)
        self.assertEqual(activity['coverage'], 'connected-observed-sessions')
        self.assertEqual(activity['sessions'][0]['state'], 'idle')
        self.assertEqual(activity['sessions'][0]['evidence'], 'validated-idle')
        self.assertEqual(activity['sessions'][0]['observedAt'], activity['collectorCheckedAt'])
        self.assertEqual(activity['sessions'][0]['sequence'], 2)
        self.assertEqual(expectations['cards'][-1]['minimumSeriesSamples'], 2)
        self.assertTrue(all('Unavailable' in c['absentText'] for c in expectations['cards']))
        self.assertEqual(expectations['provenance'], 'DEMO DATA')
        with self.assertRaises(ValueError):
            fixture.documents('http://127.0.0.1:12345', 'invented')

    def test_real_loopback_routes_and_absolute_deadline_under_incomplete_request(self):
        with tempfile.TemporaryDirectory() as parent:
            output = Path(parent) / 'fresh'
            process = subprocess.Popen([sys.executable, str(SCRIPT), '--duration', '2', '--output-dir', str(output)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            started = time.monotonic()
            try:
                ready = json.loads(process.stdout.readline())
                self.assertTrue(ready['origin'].startswith('http://127.0.0.1:'))
                with urlopen(ready['origin'] + '/series', timeout=1) as response:
                    body = json.load(response)
                    self.assertIn('checked_at', body)
                with self.assertRaises(HTTPError) as denied:
                    urlopen(Request(ready['origin'] + '/series', headers={'Authorization': 'synthetic-not-secret'}), timeout=1)
                self.assertEqual(denied.exception.code, 400)
                denied.exception.close()
                self.assertEqual(json.loads(Path(ready['files']['layout']).read_text())['title'], fixture.TITLE)
                self.assertEqual(output.stat().st_mode & 0o777, 0o700)
                self.assertEqual(Path(ready['files']['layout']).stat().st_mode & 0o777, 0o600)
                port = int(ready['origin'].rsplit(':', 1)[1])
                # Keep a request blocked across the absolute deadline, not just between requests.
                time.sleep(1.2)
                with socket.create_connection(('127.0.0.1', port), timeout=1) as incomplete:
                    incomplete.sendall(b'GET /series HTTP/1.1\r\nHost: localhost\r\n')
                    process.wait(timeout=4)
                self.assertLess(time.monotonic() - started, 4)
                self.assertEqual(process.returncode, 0, process.stderr.read())
            finally:
                if process.poll() is None:
                    process.terminate()
                    process.wait(timeout=3)
                process.stdout.close()
                process.stderr.close()


if __name__ == '__main__':
    unittest.main()
