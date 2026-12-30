# Show a Prometheus fleet on the kiosk

If Prometheus already scrapes `node_exporter` on your machines, the kiosk can read it directly. There is no exporter, proxy or script to run: the endpoint is a Prometheus query URL.

## Set it up

1. Copy this URL and change `prometheus.local:9090` to your server. If your scrape job is not called `node`, also change `node` in `job%3D%22node%22`.

```text
http://prometheus.local:9090/api/v1/query?query=up%7Bjob%3D%22node%22%7D%20or%20label_replace%28100%20%2A%20%281%20-%20avg%20by%20%28instance%29%20%28rate%28node_cpu_seconds_total%7Bmode%3D%22idle%22%7D%5B5m%5D%29%29%29%2C%20%22miradita%22%2C%20%22cpu%22%2C%20%22%22%2C%20%22%22%29%20or%20label_replace%28100%20%2A%20%281%20-%20node_memory_MemAvailable_bytes%20%2F%20node_memory_MemTotal_bytes%29%2C%20%22miradita%22%2C%20%22memory%22%2C%20%22%22%2C%20%22%22%29%20or%20label_replace%28max%20by%20%28instance%29%20%28100%20%2A%20%281%20-%20node_filesystem_avail_bytes%7Bfstype%21~%22tmpfs%7Cramfs%7Coverlay%7Csquashfs%7Ciso9660%22%7D%20%2F%20node_filesystem_size_bytes%29%29%2C%20%22miradita%22%2C%20%22disk%22%2C%20%22%22%2C%20%22%22%29%20or%20label_replace%28max%20by%20%28instance%29%20%28node_hwmon_temp_celsius%29%2C%20%22miradita%22%2C%20%22temperature%22%2C%20%22%22%2C%20%22%22%29%20or%20label_replace%28sum%20by%20%28instance%29%20%28rate%28node_network_receive_bytes_total%7Bdevice%21%3D%22lo%22%7D%5B5m%5D%29%20%2B%20rate%28node_network_transmit_bytes_total%7Bdevice%21%3D%22lo%22%7D%5B5m%5D%29%29%2C%20%22miradita%22%2C%20%22network%22%2C%20%22%22%2C%20%22%22%29%20or%20label_replace%28time%28%29%20-%20node_boot_time_seconds%2C%20%22miradita%22%2C%20%22uptime%22%2C%20%22%22%2C%20%22%22%29
```

2. Open the kiosk, press `S`, paste the URL as the endpoint and save. The display remembers it.

The kiosk then pages through every host, lists the ones that need attention first and records CPU and memory trends, as it does for Beszel.

The kiosk calls Prometheus from the browser, so:

- `localhost`, `.local` names and private LAN addresses may use plain HTTP. Anything else needs HTTPS.
- A kiosk served over HTTPS cannot call a plain HTTP Prometheus; browsers block it.
- Prometheus allows cross-origin reads by default. If you set `--web.cors.origin`, include the kiosk's origin.
- Prometheus has no login by default, and its API exposes every metric it holds. Keep it on a trusted network.

## The query

This is the query in that URL:

```promql
up{job="node"}
or label_replace(100 * (1 - avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[5m]))), "miradita", "cpu", "", "")
or label_replace(100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes), "miradita", "memory", "", "")
or label_replace(max by (instance) (100 * (1 - node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|overlay|squashfs|iso9660"} / node_filesystem_size_bytes)), "miradita", "disk", "", "")
or label_replace(max by (instance) (node_hwmon_temp_celsius), "miradita", "temperature", "", "")
or label_replace(sum by (instance) (rate(node_network_receive_bytes_total{device!="lo"}[5m]) + rate(node_network_transmit_bytes_total{device!="lo"}[5m])), "miradita", "network", "", "")
or label_replace(time() - node_boot_time_seconds, "miradita", "uptime", "", "")
```

Each part gives one reading, named by its `miradita` label. Leave out any part you do not need, or replace it with your own expression.

| Series | Shown as |
| --- | --- |
| `up`, `probe_success`, or `miradita="status"` | Up, or down when the value is `0` |
| `miradita="cpu"`, `"memory"`, `"disk"` | Percent, 0 to 100 |
| `miradita="temperature"` | °C |
| `miradita="network"` | Bytes per second |
| `miradita="uptime"` | Seconds |

- Series with the same `instance` label are one host. Every series needs that label.
- The name on screen is `nodename` if the series has it, otherwise `instance` without its port.
- When a host has several series for one reading, the kiosk keeps the highest. If any status series says down, the host is down.
- A host with readings but no status series shows as unknown, not up.
- For websites and pings through `blackbox_exporter`, the whole query can be `probe_success`.

## What to expect

- **Sample time** is when Prometheus ran the query. Prometheus can reuse a sample for up to five minutes, so a reading may be slightly older than the time shown. A failed scrape shows as down at the next scrape.
- **Empty answers are errors.** If the query matches no hosts, the kiosk says so and keeps the last data on screen instead of showing an empty fleet.
- **Warnings** from Prometheus or Thanos, such as a partial response, appear on the Fleet Summary card.
- **Limits:** 500 hosts and 512 KiB per answer. Narrow the query with labels if you have more.
