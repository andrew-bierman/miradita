# Miradita Gateway

Puts live Beszel data on wall displays. One small process signs in to your hub, serves the [web kiosk](../../targets/web-kiosk/README.md), and answers the `/v1/eink-snapshot` endpoint that [ESP32 e-ink panels](../../targets/esp32-eink/README.md) read. Displays never hold the hub password.

Node 22 or newer, no packages to install. It only reads from the hub.

## Run it

Use a Beszel account that can see only the systems you want on display.

```bash
export MIRADITA_BESZEL_URL=https://beszel.example.com
export MIRADITA_BESZEL_EMAIL=display@example.com
export MIRADITA_BESZEL_PASSWORD_FILE=$HOME/.config/miradita/hub-password
node services/miradita-gateway/src/main.mjs
```

Open `http://localhost:8788/`. The kiosk starts on your live hosts; its [URL parameters](../../targets/web-kiosk/README.md#url-parameters) still work, for example `http://localhost:8788/?theme=light&dim=23:00-06:00`.

With Docker, from the repository root:

```bash
docker build -f services/miradita-gateway/Dockerfile -t miradita-gateway .
docker run -d --restart unless-stopped -p 8788:8788 \
  -e MIRADITA_BESZEL_URL -e MIRADITA_BESZEL_EMAIL -e MIRADITA_BESZEL_PASSWORD -e MIRADITA_GATEWAY_TOKEN \
  miradita-gateway
```

## Who can read it

By default only this machine can connect. To listen on the network (`MIRADITA_GATEWAY_HOST=0.0.0.0`, already set in the Docker image), choose one:

- **`MIRADITA_GATEWAY_TOKEN`**: displays must send it, as `Bearer <token>` or as the password in `Basic`. Best for e-ink panels. The kiosk keeps a token only until its tab closes, so someone has to type it (press `S`) after each restart.
- **`MIRADITA_GATEWAY_PUBLIC_READ=true`**: anyone who can reach the port can read host names, status and load. Suits an unattended kiosk on a trusted network.

The gateway speaks plain HTTP, which exposes the token on the network. Put a TLS proxy in front for anything beyond a trusted LAN. The proxy must pass the original `Host` and set `X-Forwarded-Proto: https`.

## Settings

| Variable | Default | |
| --- | --- | --- |
| `MIRADITA_BESZEL_URL` | required | Hub address. A path such as `/beszel` is kept |
| `MIRADITA_BESZEL_EMAIL` | required | Hub account |
| `MIRADITA_BESZEL_PASSWORD` or `…_FILE` | required | Hub password, or a file holding it |
| `MIRADITA_GATEWAY_HOST` | `127.0.0.1` | Address to listen on |
| `MIRADITA_GATEWAY_PORT` | `8788` | Port to listen on |
| `MIRADITA_GATEWAY_TOKEN` or `…_FILE` | none | Access token, at least 16 characters |
| `MIRADITA_GATEWAY_PUBLIC_READ` | `false` | `true` allows network access without a token |
| `MIRADITA_GATEWAY_ALLOWED_HOSTS` | none | Without a token, only IP addresses, single-word names and `.local` names are accepted, which stops other websites from reading the gateway through a visitor's browser. List any other DNS names here, separated by commas |
| `MIRADITA_KIOSK_DIR` | `targets/web-kiosk` | Kiosk files |

## Endpoints

| Path | |
| --- | --- |
| `/` | Web kiosk, opened on `/v1/systems` |
| `/v1/systems` | Up to 500 systems in the Beszel record-page shape, for the kiosk |
| `/v1/eink-snapshot` | At most 4 KiB, most urgent hosts first, for e-ink panels |
| `/healthz` | `starting`, `ok` or `degraded`. Always `200` while the process runs, no token needed |

The panel firmware rejects larger payloads and any status other than up or down. So the compact snapshot leaves out paused and pending systems, and hosts that do not fit; `omitted` counts them.

Both data endpoints carry only name, status, CPU, memory, disk, temperature and sample time. Addresses, ports and user ids stay on the hub.

## When the hub is down

- However many displays ask, the hub gets one refresh at most every 15 seconds, and none while nobody asks. Unchanged data answers `304`.
- Failed refreshes retry after 5 seconds, doubling up to a minute. Displays keep the last reading with its original time, marked stale once it is 3 minutes old. After an hour they get `503` with `Retry-After`.
- An expired hub session signs in again. The hub answers an expired session with an empty list, so an empty list is checked before it is shown.
- If the hub rejects the account, the last reading is dropped at once and sign-in is retried every 5 minutes.

## Tests

```bash
node --test services/miradita-gateway/test/*.test.mjs
```

They check responses against the kiosk's own parser and, when a C++ compiler is available, the ESP32 firmware's parser.
