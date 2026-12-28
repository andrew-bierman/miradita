# Direct Beszel capability inventory

Source baseline: upstream Beszel **v0.21.0** (`system.Stats`, `container.Stats`, `systems.info`, and the `system_stats` / `container_stats` record collections). This document covers the **direct Beszel provider** only. Homepage's independent typed Beszel proxy is audited separately in [#4](https://github.com/andrew-bierman/miradita/issues/4) and [the adapter plan](plans/homepage-beszel-adapter.md); direct histories are never labelled as Homepage history and Homepage results are not evidence for this provider.

Values in this inventory are labelled by where a gap lives:

- **Host data** — the agent did not send the field (hardware absent, collector disabled, or feature unavailable on that host).
- **Upstream Beszel** — the wire field or record collection exists upstream with a particular shape/semantics that differs from a dashboard assumption.
- **Miradita adapter** — fetch/decode/model mapping was missing or lossy in `BeszelClient`, `BeszelMetrics`, or `Models`.
- **Miradita renderer** — decoded values were not offered in detail rows or native history charts.

## System commit fields (`system_stats.stats`)

| Capability | Wire fields | Decode / model | Detail / chart | Assessment |
| --- | --- | --- | --- | --- |
| CPU | `cpu`, `cpub[5]`, `cpus[]`, `cpum` | `HostMetrics.cpu`, `cpuBreakdown`, `cpuCoreUsagePercent`, `maxCPUPercent` | CPU detail, CPU/core/breakdown charts, `cpu-max` when averaged history carries it | Closed for live and averaged ranges. `cpum` is **Upstream Beszel / Host data**: the agent writes only `cpu`; the hub computes `cpum` while averaging, so live `1m` records correctly omit the peak series. |
| Memory / cache / ARC | `m`, `mu`, `mp`, `mb`, `mz`, `mm` | `memoryTotalBytes`, `memoryUsedBytes`, `memoryCacheBytes`, `memoryARCBytes`, `maxMemoryUsedBytes` | Memory detail (including ZFS ARC), memory/cache/ARC/peak charts | Closed. `mz` (ARC) and `mm` (peak) were **Miradita adapter / renderer** omissions; both are now decoded and charted only when present. |
| Swap | `s`, `su` | `swapTotalBytes`, `swapUsedBytes` | Swap detail and `swap` chart | Closed. |
| Disk capacity | `d`, `du`, `dp` | `diskTotalBytes`, `diskUsedBytes`, `diskPercent` | Storage detail and `disk`, `disk-used` charts | Closed. Root disk naming and extra filesystem percentages come from `systems.info` and are listed under Host identity / root disk below. |
| Disk activity / I/O | `dios[6]`, `diosm[6]`, `dr`, `dw`, `drm`, `dwm`, `diom[2]`, `diot[2]` | `diskIO`, `maxDiskIO`, `diskReadBytesPerSecond`, `diskWriteBytesPerSecond`, `maxDiskReadBytesPerSecond`, `maxDiskWriteBytesPerSecond`, `diskTotalReadBytes`, `diskTotalWriteBytes` | Disk activity detail and utilization/read/write/read-time/write-time/latency/weighted-I/O charts plus `-max` peaks | Closed. `drm`/`dwm` are averaged-history rate peaks (same upstream rule as `cpum`). One **Miradita adapter/renderer semantic difference** remains documented: `dios[5]`/`diosm[5]` is stored and charted as the raw upstream value (bounded-percentage disabled), whereas the Beszel web UI divides that index by 100 before display. The raw value is preserved rather than clipped; existing tests pin this convention. |
| Network | `b[2]`, `ns`, `nr`, `bm[2]`, `nsm`, `nrm` | `networkUploadBytesPerSecond`, `networkDownloadBytesPerSecond`, max upload/download | Network detail, upload/download and peak charts | Closed. Native `b`/`bm` byte pairs take precedence over legacy MiB/s `ns`/`nr`/`nsm`/`nrm` fields, including an explicit zero. |
| Network interfaces | `ni{name:[4]}` | `networkInterfaces` (rates and counters) | Interface detail and per-interface upload/download charts | Closed. |
| Load average | `la[3]` | `loadAverage` | Load detail and 1/5/15-minute charts | Closed. |
| Temperatures | `t{name}`, `dt` (info) | `temperaturesCelsius`, `HostInfoSummary.dashboardTemperatureCelsius` | Temperature detail and per-sensor charts; `dt` fallback labelled “Dashboard temperature” | Closed. `dt` was an **Miradita adapter/UI** omission; sensor readings remain **Host data** when the agent has none. |
| GPU | `g{id:{n,u,mu,mt,p,pp,e}}` | `GPUMetrics` including `packagePowerWatts`, `engines`; info fallback `g` | Graphics detail; utilization, memory, power, package-power, and per-engine charts | Closed. `pp` and per-engine `e` were **Miradita adapter/renderer** omissions. GPU presence itself is **Host data**. |
| Fans | `f{name}` | `fanRPM` | Fan detail and per-fan charts | Closed. |
| Wi-Fi | `wf{name}`, `info.wf{name:{s,r}}` | `wifiSignalDBm`, `HostInfoSummary.wifi` (SSID and/or signal) | Wi-Fi detail and per-interface signal charts | Closed. Live signal rows include the info SSID when both exist; SSID-only or signal-only entries render without inventing the missing value. |
| Battery / UPS | `bat[percent,state]`, `bats{name}` | `batteryPercent`, `batteryState`, `batteriesPercent`, info fallback | Battery detail and battery/per-battery charts | Closed. Invalid percent or state values are discarded, not coerced. |
| Filesystems | `efs{name:{d,du,r,w,rb,wb,tr,tw,rm,wm,rbm,wbm,dios,diosm}}` | `FilesystemMetrics` including totals, per-filesystem I/O and peaks | Filesystem detail and used/read/write/totals/I/O/peak charts | Closed for fields the agent emits; absent filesystems are **Host data**. Legacy `r`/`w` and `rm`/`wm` values are used only when native byte-rate fields are absent. |
| ZFS storage pools | `z{id:{n,hu,hi,raw,d,du,rb,wb,h}}` | `ZFSPoolMetrics` | Storage detail pool rows and per-pool total/used/read/write charts; `hu`/`hi` suppress their chart groups | Closed for the `stats.z` payload carried by `system_stats`. Missing pools are **Host data**; option-out flags are **Upstream Beszel**. Upstream also stores a separate `zfs_pools` detail collection (`ZfsPoolRecord`) that this session does not fetch. |
| Containers | `container_stats.stats[]` (`n`, `c`, `m`, `ns`, `nr`, `b`) | `ContainerMetrics` via `ContainerStatsRecord` / `BeszelContainerStats` | Containers detail section; per-container CPU/memory/upload/download/total-network charts | Closed for JSON fields. Container presence is **Host data** (agent Docker/container support). `Health`, `Status`, `Id`, `Image`, `Ports`, and `UpdateAvailable` are CBOR-only upstream and are not in the JSON collection. Missing `container_stats` reads leave containers unavailable instead of failing host history or inventing zeros. |
| Services / package updates | `info.sv[total,failed]`, `info.pu[total,security]` | `HostInfoSummary.serviceTotal/serviceFailed`, `packageUpdatesTotal/packageUpdatesSecurity` | System detail rows (shows “Not reported” when absent) | Closed for the summary counts the `info` record carries. Upstream's separate `systemd_services` collection and on-demand package-update detail are outside this inventory; no per-service or per-package list is claimed. |
| Host identity / root disk | `info.rdn`, `info.efs`, `v`, `u` | `rootDiskName`, `extraFilesystemPercent`, `agentVersion`, `uptimeSeconds` | Storage rows and System detail | Closed. Root disk name and extra filesystem percentages are shown even when no detailed sample exists. |

Unknown wire keys are ignored by decoding and absent values stay `nil` / “not reported”. The detail view states that only values reported by the agent are available and that missing capabilities are not zero; tests pin that unavailable summaries/readings do not become zeros.

## History records and ranges

Beszel keeps live one-minute records and hub-averaged record types `10m`, `20m`, `120m`, and `480m`. The hub sums counters and averages gauges while rolling up longer records, and computes the `*m` / max fields only during that rollup. A host with no averaged records yet therefore legitimately has no peak series.

| Miradita range | Record type | Span | Sample interval | Averaged? | Upstream site equivalent |
| --- | --- | --- | --- | --- | --- |
| `.minute` | `1m` | 60 s | 60 s | No | `1m` |
| `.hour` | `1m` | 3,600 s | 60 s | No | `1h` |
| `.halfDay` | `10m` | 43,200 s | 600 s | Yes | `12h` |
| `.day` | `20m` | 86,400 s | 1,200 s | Yes | `24h` |
| `.week` | `120m` | 604,800 s | 7,200 s | Yes | `1w` |
| `.month` | `480m` | 2,592,000 s | 28,800 s | Yes | `30d` |

`HostHistoryRange.minute` and `isAveraged` close the missing upstream `1m` chart range. Each history read queries `system_stats` and `container_stats` with the same `system = '…' && type = '…' && created > '…'` filter, newest-first server sort, and `perPage=100`; samples are returned oldest first. Container samples attach to a host sample at the same timestamp (or within 5 seconds); if no matching container record exists, containers remain empty rather than being forward-filled with fabricated zeros. Non-auth failures of the optional `container_stats` read preserve host history; authentication and cancellation failures still propagate.

## Intentionally not claimed

- **Homepage Beszel projections** are a separate provider, contract, and acceptance path; see [#4](https://github.com/andrew-bierman/miradita/issues/4).
- A per-container disk-I/O, restart, health, image, port, or update chart is not implemented because those fields are not present in the JSON `container_stats` `stats` entries used by this session. Reporting them from another source would need a separate contract and live proof.
- Average/Max toggle parity with the Beszel web UI is represented by separate native series when the loaded history contains peak fields; no synthetic peak is derived locally from raw samples.
- Thresholds, alerts, SMART health, monitors, service lists, and package lists are separate Beszel collections/features and are not implied by this field/chart inventory.

## Test evidence

- Field decoding, units, invalid-value rejection, containers, and info summary: `Tests/DashboardCoreTests/BeszelMetricsTests.swift`.
- Historical ranges, container request pairing, and optional container failure: `Tests/DashboardCoreTests/HostHistoryRangeTests.swift`.
- Wire fetch, container attachment, optional failure, and summary availability: `Tests/DashboardCoreTests/ClientTests.swift`.
- Native chart catalog coverage, peak gating, pool opt-outs, and unavailable selections: `Tests/DashboardCoreTests/HostMetricChartCatalogTests.swift` and `Tests/DashboardCoreTests/DashboardHostChartTests.swift`.
- Showcase coverage inventory and populated demo series: `Tests/DashboardCoreTests/DemoShowcaseTests.swift` (runs in the SwiftPM test targets; not executed in this Linux worktree because it has no Swift toolchain).
