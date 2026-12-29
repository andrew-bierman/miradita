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

Or with PlatformIO:

```sh
pio test -d targets/esp32-eink -e native
```

## Flashing ESP32 Hardware

Configure build flags (`-DMIRADITA_WIFI_SSID=...`, `-DMIRADITA_WIFI_PASSWORD=...`, `-DMIRADITA_EINK_URL=...`, `-DMIRADITA_AUTH_HEADER=...`) in `platformio.ini` and run:

```sh
pio run -d targets/esp32-eink -e esp32dev -t upload
```
