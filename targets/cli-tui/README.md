# Miradita CLI

The fleet in a terminal: a one-shot status, a live dashboard, and a configuration checker. Needs Node 22 or later and nothing else; run it from a checkout.

```bash
export MIRADITA_ENDPOINT=https://status.example.com/v1/eink-snapshot
node targets/cli-tui/miradita.mjs status
node targets/cli-tui/miradita.mjs watch --interval 15
node targets/cli-tui/miradita.mjs validate-config dashboard.json
```

```text
Rack
1 of 2 up · 1 alert · sampled 12s ago

ALERTS
✕ Critical  nas-01: Down

STATE   COMPUTER      CPU  MEMORY   DISK  CPU TREND
✕ Down  nas-01          —       —  72.6%
● Up    proxmox-01  24.5%   61.2%  44.0%  ▂▂▃▂▂
```

## Commands

- **`status`** prints the fleet once. `--file <path|->` reads a saved payload instead of an endpoint.
- **`watch`** redraws in place. `r` refreshes, `q` or Ctrl-C quits. Columns drop out as the terminal narrows, and rows that do not fit are counted. When output is piped it prints one block per poll, or one JSON object per line with `--json`.
- **`validate-config`** checks an exported `DashboardConfiguration` against the shared contract and names the field that is wrong. It warns about cards that would show as placeholders. Size is measured without formatting, and import evidence is not checked.

`--json` and `--no-color` work as expected; color is also off with `NO_COLOR` or when piped. Run `--help` for every option.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Healthy, or the configuration is valid |
| 1 | Something needs attention, data is stale or missing, or the configuration is invalid |
| 2 | Wrong usage or an unreadable file |
| 3 | The source could not be reached or understood |

A host needs attention when it is not up, when CPU, memory or disk reaches 90%, or when its sample is old. Stale, undated, missing and partial data never count as healthy.

## Sources and security

It accepts the same payloads, limits and URLs as the [web kiosk](../web-kiosk/README.md) because it uses the kiosk's parser, sync engine and trend recorder. That includes retry with backoff, `Retry-After` and `ETag` revalidation in `watch`.

- Set `MIRADITA_TOKEN` to send a bearer token. There is no option for it, because arguments are visible to other users. Redirects are not followed.
- The token and the endpoint's query string are never printed.
- Control characters from a source are removed before they reach the terminal.
- Nothing is written to disk. Trends cover the current `watch` session.

## Tests

```bash
node --test targets/cli-tui/test/*.test.mjs
```
