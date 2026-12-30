# Miradita ESP32 / E-Ink Companion Display

Low-power ESP32 firmware and zero-heap C11 core library for always-on monochrome e-ink status displays polling `GET /v1/eink-snapshot` on `miradita-worker` (or any compatible Miradita snapshot endpoint).

## Architecture

- **Zero dynamic allocation (`malloc`-free):** Snapshot parsing, 1-bit monochrome framebuffer drawing, and deep-sleep scheduling run entirely on bounded static/stack buffers so the device can wake and sleep indefinitely without heap fragmentation.
- **Byte-bounded wire contract (`< 2 KiB`):** Polls `GET /v1/eink-snapshot` using either `Authorization: Bearer <token>` or explicit HTTP `Basic` credentials.
- **Deep-sleep lifecycle:** Wake → Wi-Fi STA join → HTTPS/HTTP `GET /v1/eink-snapshot` → JSON parse → 1-bit e-ink framebuffer render (fresh, stale banner, empty notice, or error indicator) → SPI panel flush → Wi-Fi radio off → `esp_deep_sleep_start()`.
- **Explicit provenance:** Header always renders `[SYN]` for synthetic sandbox payloads and `[LIVE]` for live deployments.

## Compact Snapshot Contract (`GET /v1/eink-snapshot`)

```json
{
  "v": 1,
  "provenance": "synthetic",
  "synthetic": true,
  "state": "fresh",
  "ts": "2026-10-16T18:00:00.000Z",
  "updated": "2026-10-16T18:00:00.000Z",
  "age_s": 0,
  "stale_after_s": 180,
  "hosts": [
    {
      "id": "synthetichost001",
      "name": "DEMO Server",
      "status": "up",
      "cpu": 25.4,
      "mem": 41.2,
      "disk": 37.1,
      "temp": 48.4
    }
  ]
}
```

Supported worker scenarios: `healthy` (`200`, `state: "fresh"`), `stale` (`200`, `state: "stale"`, `age_s >= 900`), `empty` (`200`, `state: "empty"`, `hosts: []`), `offline` (`503`), and `auth-required` (`401`).

## Host Verification (No Hardware Required)

```sh
make -C targets/esp32-eink lint
make -C targets/esp32-eink test
make -C targets/esp32-eink cli
```

Preview a snapshot payload in ASCII:

```sh
targets/esp32-eink/build/miradita_eink_cli --ascii < snapshot.json
```

## Flashing on ESP32 (PlatformIO)

1. Create an ignored `targets/esp32-eink/include/config.local.h` defining `MIRADITA_EINK_WIFI_SSID`, `MIRADITA_EINK_WIFI_PASS`, `MIRADITA_EINK_ENDPOINT_URL`, and either `MIRADITA_EINK_BEARER_TOKEN` or `MIRADITA_EINK_BASIC_USER`/`MIRADITA_EINK_BASIC_PASS` (plus `MIRADITA_EINK_ROOT_CA` for HTTPS). Never commit credentials.
2. Override the weak `miradita_board_flush_eink(const miradita_eink_fb_t *fb)` hook for your SPI e-ink driver (SSD1680 / UC8151 / GxEPD2).
3. Build and flash:

```sh
pio run -d targets/esp32-eink -e esp32dev -t upload
```
