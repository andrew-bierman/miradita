# Healthy demo coverage

For [#17](https://github.com/andrew-bierman/miradita/issues/17), the inventory at `38fb5db` covers the 12 unique cards in `DemoShowcase.sections(now:)`. Each uses the same sample clock and fixture provenance. The Healthy demo in `App/WidgetGallery.swift` traverses all four sections. Its contents differ from the default dashboard.

| Section | Example | Family | Detail destination and data |
| --- | --- | --- | --- |
| Computers | Home server, Studio workstation | metrics | HostHistoryView for each host, 30 samples with CPU, memory, disk and network readings |
| Work & automation | Job queue | statistics | WidgetDetail with pending, running, completed and total jobs |
| Work & automation | Workers, Agent activity | list | Worker assignments and agent states in separate lists |
| Work & automation | Queue throughput | timeSeries | Completed jobs per minute for 12 minutes |
| Services & capacity | Service health | health | Four service checks and status descriptions |
| Services & capacity | Server capacity | gauges | Bounded storage, memory and CPU percentages |
| Services & capacity | Server traffic | timeSeries | Download and upload history from the server |
| Library & media | Audiobook library, Media playback | statistics | Catalog and playback counts |
| Library & media | Library transfers | list | Three transfer progress records |

The Attention list is not part of the Healthy demo, because healthy samples need no attention. Development builds can start in another sample scene with `--demo-scene "Host down"`, which shows the strip, the list and one ended alert.

All non-host rows open WidgetDetail. Media examples use statistics and lists. A dedicated playback controller is outside these six renderers. Unsupported content and stale, unavailable or authentication states belong in separate failure fixtures.

Run `swift test -j 3 --filter DemoShowcaseTests` for provenance, uniqueness, family coverage and agreement between history, totals and related cards. These tests do not exercise remote navigation. On a disposable profile open Settings → Try the demo, enter and back out of each card and check focus restoration. Confirm the original layout and sources survive dismissal. Repeat on a configured dashboard for compact, standard and detailed cards and compact, standard and comfortable board spacing. The gallery uses default card presentation. Density combinations, physical focus and return paths still need device evidence.
