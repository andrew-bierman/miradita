# Miradita Web Kiosk

Zero-dependency HTML5, CSS, and native ES Module wall-display target for Miradita. Runs directly in any modern browser — no bundler, no `node_modules`, no CDN requests, and zero `innerHTML` on untrusted data.

## Features

- **Accepted payloads** (`src/contracts.mjs`):
  - `DashboardConfiguration` as exported by the apps (`version: 1`, 1–4 columns, ≤ 32 cards, section partitioning, `visualDensity`, `appearance`, `size`, `density`, `hostChart` validation, `256 KiB` size budget)
  - `WidgetSnapshot` (all 7 families: `metrics`, `statistics`, `list`, `health`, `gauges`, `timeSeries`, `unsupported`, family mismatch enforcement, `StatisticValue` zero/boolean/missing fidelity, `GaugeItem` fraction clamping, `isStale(at:)` `-60s` clock-skew and `staleAfter` parity)
  - Compact `/v1/eink-snapshot` payloads (#166) and Miradita Worker `RecordPage<SystemRecord>` responses
  - Record pages hold up to 500 systems (512 KiB). Beszel returns only 30 unless the endpoint sets `?perPage=500`; when more exist than were sent, Fleet Summary says so
  - Past 4 hosts the board splits into pages: first the hosts that need attention, worst first, then every host in source order. The compact format stays limited to 32 hosts and 16 KiB
  - Combined kiosk bundles `{ configuration, snapshots }`. This is a kiosk format: no Miradita app or service publishes it, so you must generate it yourself
- **Always-on wall display protection** (`src/kiosk-engine.mjs`):
  - **Auto-page cycling** across dashboard sections (with automatic card chunking, wrap-around, progress bar, and manual pause/resume)
  - **OLED burn-in pixel shift** using a bounded harmonic Lissajous path (`±0–24 px`) inside a padded stage so content never clips
  - **Scheduled idle dimming** supporting both same-day and overnight ranges (e.g. `23:00–06:00`) with instant wake on remote, keyboard, or touch input
  - **Offline `localStorage` cache** retaining the last validated snapshot with explicit `OFFLINE · CACHED` / `OFFLINE · STALE CACHE` indicators that keep source measurement timestamps distinct from local cache timestamps
  - **2D D-pad / TV-remote & keyboard navigation** (`Arrow*`, `ChannelUp`/`ChannelDown`, `MediaPlayPause`, `Select`/`Enter`, `GoBack`/`Escape`, and single-key hotkeys)
  - **Demo mode** with synthetic fixture data labeled `DEMO MODE`, shown only when no endpoint is configured or you press `D` (`R` returns to the endpoint). A configured endpoint that fails shows `UNAVAILABLE`, never demo numbers
- **Unattended sync** (`src/sync-engine.mjs`):
  - One request at a time, 15 s timeout, next request scheduled only once the last one settles
  - After a failure, retries in 1–2 s and doubles with jitter up to the poll interval (at least 60 s), so a short blip clears quickly and many displays do not retry in step. The footer counts down to the next try
  - Honors `Retry-After` (up to one hour). `401`/`403` go straight to the slowest retry rate
  - Sends `If-None-Match` when the source provides an `ETag`; a `304` keeps the current payload and its sample time. Across origins this needs CORS to expose `ETag` and allow `If-None-Match`
  - Stops polling while the page is hidden, and catches up when it is shown or the network returns
- **Host trends** (`src/host-history.mjs`):
  - `/v1/eink-snapshot` and system records carry only the current sample, so the kiosk keeps the ones it receives and draws CPU per host, plus memory when the card is expanded
  - One sample per minute at the source's measurement time, for up to 120 samples (two hours at the default poll) and 64 hosts. Samples without a timestamp are not recorded
  - Missed intervals and missing values break the line. A host that supplies its own `history` uses that instead
  - Kept in `localStorage` for the current endpoint only. **Clear Offline Cache** in Settings, or a different endpoint, erases it
- **High-contrast themes** (`styles.css`):
  - **OLED Pure Black** (`#000000` canvas for OLED TVs and tablets)
  - **Dark Slate** (`#0f172a` ambient wall displays)
  - **Light Paper** (`#fffdf8` warm paper with Miradita plum accents for bright rooms)
  - Every host and health status pairs color with an explicit symbol and word.

## Quick Start

Serve `targets/web-kiosk/` from any static HTTP server (native ES modules require HTTP/HTTPS rather than `file://`):

```bash
python3 -m http.server 8080 --directory targets/web-kiosk
# Open http://localhost:8080/
```

Without query parameters, the kiosk opens in **Demo Mode** so you can verify themes, auto-cycling, OLED pixel shift, and D-pad controls immediately.

### URL Parameters

| Parameter | Example | Description |
| --- | --- | --- |
| `endpoint` (or `eink`, `config`, `worker`) | `?endpoint=https://status.example.com/v1/eink-snapshot` | Miradita data endpoint (HTTPS required remotely; HTTP allowed for `localhost`, `.local`, and RFC 1918 LAN IPs) |
| `theme` | `?theme=oled` | `oled`, `dark`, or `light` |
| `cycle` | `?cycle=20` | Auto-page cycle interval in seconds (`5`–`3600`, or `0` to disable) |
| `poll` | `?poll=30` | Seconds between successful polls (`5`–`3600`); failures use the retry schedule above |
| `shift` | `?shift=6` | Max OLED burn-in pixel shift in pixels (`0`–`24`, `0` disables) |
| `dim` | `?dim=23:00-06:00` | Local-time dim window (`HH:MM-HH:MM`, overnight ranges supported) |
| `demo` | `?demo=1` | Force synthetic showcase mode |

> **Security boundary:** Never pass passwords or bearer tokens in URLs. If your endpoint requires a bearer token, press `S` to open Settings and enter a session-only token; it stays in memory for the active tab and is never written to `localStorage`.

## Keyboard & TV Remote (D-Pad) Controls

| Input | Action |
| --- | --- |
| `←` / `→` (stage level) or `ChannelUp` / `ChannelDown` / `PageUp` / `PageDown` | Previous / next page |
| `↑` / `↓` / `←` / `→` (card grid) | Move 2D focus across cards; crossing left/right edge wraps pages |
| `Enter` / `Select` | Focus first card or expand/collapse the focused card |
| `Esc` / `GoBack` / `Backspace` | Collapse expanded card, clear focus, or close Settings |
| `P` / `MediaPlayPause` / `Space` (stage) | Pause or resume auto-page cycling |
| `R` / `ColorF0Red` | Force immediate refresh |
| `T` | Cycle theme (`OLED` → `Dark` → `Light`) |
| `F` | Toggle browser fullscreen |
| `S` | Open Settings dialog |
| `D` | Switch to Demo Mode |
| `1`–`9` | Jump directly to page 1–9 |

## Deployment

For live Beszel hosts, run the [Miradita Gateway](../../services/miradita-gateway/README.md). It serves this kiosk and the data from one origin and keeps the hub password off the display.

To use another source, serve the files yourself. The kiosk makes plain browser requests, and the reference worker sends no CORS headers. Serve the kiosk and the data **from the same origin**, with a reverse proxy in front of the data source. If the source needs authorization, have the proxy add the `Authorization` header so no credential lives in the page or its URL, and restrict who can reach that proxy.

```nginx
server {
  listen 8080;
  root /srv/miradita/web-kiosk;
  add_header Content-Security-Policy "frame-ancestors 'none'";

  location = /v1/eink-snapshot {
    proxy_pass http://127.0.0.1:8787;
    proxy_set_header Authorization "Bearer <token>";
  }
}
```

Then point the display's browser at `http://<server>:8080/?endpoint=http://<server>:8080/v1/eink-snapshot` using its kiosk or full-screen mode (for Chromium, `--kiosk <url>`). `localhost`, `.local` and private LAN addresses may use plain HTTP; anything else needs HTTPS.

Not yet tried on Raspberry Pi, Fire TV, Android TV or iPad hardware.

## Supported Payload Examples

### Compact `/v1/eink-snapshot`

```json
{
  "version": 1,
  "title": "Home Rack",
  "provenance": "live",
  "sampledAt": "2026-12-29T13:00:00Z",
  "staleAfter": 180,
  "hosts": [
    { "id": "node-1", "name": "proxmox-01", "status": "up", "cpu": 24.5, "memory": 61.2, "disk": 44.0, "temp": 48.0 },
    { "id": "node-2", "name": "nas-01", "status": "up", "cpu": 9.1, "memory": 38.4, "disk": 72.6, "temp": 39.5 }
  ]
}
```

### Combined `DashboardConfiguration` + `WidgetSnapshot[]` Bundle

```json
{
  "configuration": {
    "version": 1,
    "title": "Operations Wall",
    "columns": 2,
    "screenPaging": true,
    "cards": [
      { "id": "queue", "type": "statistics", "title": "Build Queue", "binding": { "source": "ops:queue" } }
    ]
  },
  "snapshots": [
    {
      "config": { "id": "queue", "title": "Build Queue", "family": "statistics", "source": "ops:queue", "provenance": "live", "staleAfter": 180 },
      "sampledAt": "2026-12-29T13:00:00Z",
      "value": {
        "family": "statistics",
        "items": [
          { "id": "pending", "label": "Pending", "value": 4, "unit": "jobs" },
          { "id": "blocked", "label": "Blocked", "value": 0, "unit": "jobs" }
        ]
      }
    }
  ]
}
```

## Verification

Run the built-in Node test suite (Node 20+ / 22+, zero npm installs required):

```bash
node --test targets/web-kiosk/test/*.test.mjs
```
