# Miradita ESP32 / E-Ink Companion

Low-power ESP32 e-ink status display client for Miradita's compact `/v1/eink-snapshot` endpoint.

## Architecture

- **Deep-sleep cycle** (`src/main.cpp`): wakes from RTC timer, connects Wi-Fi, fetches `GET /v1/eink-snapshot` with `Authorization: Bearer ...` or `Basic ...`, renders a 1-bit monochrome framebuffer, flushes to the e-ink panel (`GxEPD2`), and returns to deep sleep with exponential backoff on errors.
- **Bounded JSON parser** (`src/snapshot_parser.h`, `src/snapshot_parser.cpp`): zero-heap-allocation, 4 KiB-bounded parser for `v`, `provenance`, `synthetic`, `scenario`, `ts`, `stale`, and up to 8 hosts (`id`, `name`, `status`, `cpu`, `mem`, `disk`, `temp`, `updated`).
- **1-bit framebuffer & layout** (`src/display_layout.h`, `src/display_layout.cpp`): hardware-independent 296x128 monochrome canvas, host metric formatting, provenance/stale badges, and cached-stale error fallback.

## Running Host Unit Tests

With any C++17 compiler (no hardware required):

```sh
c++ -std=c++17 -Wall -Wextra -Werror -I targets/esp32-eink/src \
  targets/esp32-eink/src/snapshot_parser.cpp \
  targets/esp32-eink/src/display_layout.cpp \
  targets/esp32-eink/test/test_eink_companion.cpp \
  -o .build/eink_test && ./.build/eink_test
```

## Data source

For live hosts, run the [Miradita Gateway](../../services/miradita-gateway/README.md) next to your Beszel hub and use its `/v1/eink-snapshot`. The synthetic `services/miradita-worker` serves the same endpoint with demo data marked `[SYNTH]`.

## Flashing ESP32 Hardware

Pass configuration through the `MIRADITA_BUILD_FLAGS` environment variable so credentials stay out of the repository:

```sh
export MIRADITA_BUILD_FLAGS='-DMIRADITA_WIFI_SSID=\"ssid\" -DMIRADITA_WIFI_PASSWORD=\"password\" -DMIRADITA_EINK_URL=\"https://host/v1/eink-snapshot\" -DMIRADITA_AUTH_HEADER=\"Basic\ BASE64\"'
pio run -d targets/esp32-eink -e esp32dev -t upload
```

- `https` needs the server's root CA as `MIRADITA_CA_CERT` (a PEM string). `-DMIRADITA_TLS_INSECURE` skips verification and exposes the credential to interception.
- `http` sends the credential in clear text.
- With the gateway, use `Bearer` and its access token, which does not expire. With the synthetic worker, use `Basic`: its bearer tokens expire after 24 hours and the client does not refresh them.
