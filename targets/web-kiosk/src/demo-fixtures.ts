/**
 * Deterministic synthetic demo configuration and widget snapshots for immediate
 * zero-backend wall-kiosk preview. All items carry provenance: "fixture".
 */

import type { DashboardConfiguration, WidgetSnapshot } from "./contracts.ts";

export function buildDemoConfiguration(): DashboardConfiguration {
  return {
    version: 1,
    title: "Miradita Wall Demo",
    columns: 2,
    visualDensity: "comfortable",
    appearance: { background: "midnight", accent: "teal" },
    screenPaging: true,
    cards: [
      {
        id: "demo-hosts",
        type: "hosts",
        title: "Compute Fleet",
        binding: { source: "fixture:beszel" },
        size: "large",
        density: "detailed",
      },
      {
        id: "demo-health",
        type: "health",
        title: "Service Health",
        binding: { source: "fixture:health" },
        size: "small",
        density: "standard",
      },
      {
        id: "demo-capacity",
        type: "gauges",
        title: "Storage & Memory",
        binding: { source: "fixture:capacity" },
        size: "small",
        density: "standard",
      },
      {
        id: "demo-queue",
        type: "statistics",
        title: "Job Queue",
        binding: {
          source: "fixture:queue",
          fieldKeys: ["pending", "completed", "failed", "latency"],
          fieldLabels: {
            pending: "Pending",
            completed: "Completed",
            failed: "Failed",
            latency: "Queue p95",
          },
        },
        size: "small",
        density: "standard",
      },
      {
        id: "demo-workers",
        type: "list",
        title: "Active Workers",
        binding: { source: "fixture:workers" },
        size: "small",
        density: "standard",
      },
      {
        id: "demo-throughput",
        type: "timeSeries",
        title: "Synthetic Throughput",
        binding: { source: "fixture:series" },
        size: "medium",
        density: "standard",
      },
    ],
    sections: [
      {
        id: "sec-fleet",
        title: "Fleet & Health",
        cardIDs: ["demo-hosts", "demo-health", "demo-capacity"],
      },
      {
        id: "sec-ops",
        title: "Queues & Telemetry",
        cardIDs: ["demo-queue", "demo-workers", "demo-throughput"],
      },
    ],
  };
}

export function buildDemoSnapshots(nowMs: number): WidgetSnapshot[] {
  const iso = (offsetSec: number) => new Date(nowMs + offsetSec * 1000).toISOString();
  const phase = Math.floor(nowMs / 30_000);
  const wave = Math.sin(phase * 0.7);
  const round1 = (n: number) => Math.round(n * 10) / 10;

  const historyA = Array.from({ length: 12 }, (_, idx) => {
    const t = idx - 11;
    const w = Math.sin((phase + t) * 0.55);
    return {
      date: iso(t * 60),
      cpu: round1(26 + w * 9),
      memory: round1(48 + w * 3),
    };
  });

  const historyB = Array.from({ length: 12 }, (_, idx) => {
    const t = idx - 11;
    const w = Math.cos((phase + t) * 0.45);
    return {
      date: iso(t * 60),
      cpu: round1(68 + w * 11),
      memory: round1(74 + w * 4),
    };
  });

  return [
    {
      config: {
        id: "demo-hosts",
        title: "Compute Fleet",
        family: "metrics",
        source: "Synthetic demo — not real systems",
        provenance: "fixture",
        staleAfter: 180,
      },
      value: {
        family: "metrics",
        hosts: [
          {
            id: "demo-srv-01",
            name: "DEMO Server",
            status: "up",
            sampledAt: iso(-12),
            cpu: round1(28 + wave * 6),
            memory: round1(46.2 + wave * 2),
            disk: 37.1,
            temp: round1(48.5 + wave * 1.5),
            bytesPerSecond: 1_840_000,
            uptimeSeconds: 345_600,
            loadAverage: [0.84, 0.79, 0.65],
            history: historyA,
          },
          {
            id: "demo-wks-02",
            name: "DEMO Workstation",
            status: "up",
            sampledAt: iso(-18),
            cpu: round1(72 + wave * 8),
            memory: round1(76.4 + wave * 3),
            disk: 61.8,
            temp: round1(64.2 + wave * 2),
            bytesPerSecond: 6_420_000,
            uptimeSeconds: 128_400,
            loadAverage: [3.12, 2.88, 2.41],
            history: historyB,
          },
        ],
      },
      sampledAt: iso(-12),
      issue: null,
      sourceIsStale: false,
      fieldNotices: {},
      failedResponse: null,
    },
    {
      config: {
        id: "demo-health",
        title: "Service Health",
        family: "health",
        source: "Synthetic health fixture",
        provenance: "fixture",
        staleAfter: 180,
      },
      value: {
        family: "health",
        items: [
          { id: "gw", title: "Reverse Proxy", detail: "200 OK · 9 ms", state: "healthy" },
          { id: "db", title: "Primary Storage", detail: "RAID healthy · 37% used", state: "healthy" },
          { id: "backup", title: "Nightly Replication", detail: "Queue lag elevated", state: "warning" },
        ],
      },
      sampledAt: iso(-15),
      issue: null,
      sourceIsStale: false,
      fieldNotices: {},
      failedResponse: null,
    },
    {
      config: {
        id: "demo-capacity",
        title: "Storage & Memory",
        family: "gauges",
        source: "Synthetic capacity fixture",
        provenance: "fixture",
        staleAfter: 180,
      },
      value: {
        family: "gauges",
        items: [
          { id: "nvme", title: "NVMe Pool", value: 42, unit: "%", minimum: 0, maximum: 100 },
          { id: "ram", title: "Cluster Memory", value: 64, unit: "%", minimum: 0, maximum: 100 },
          { id: "gpu", title: "GPU VRAM", value: null, unit: "%", minimum: 0, maximum: 100 },
        ],
      },
      sampledAt: iso(-20),
      issue: null,
      sourceIsStale: false,
      fieldNotices: {},
      failedResponse: null,
    },
    {
      config: {
        id: "demo-queue",
        title: "Job Queue",
        family: "statistics",
        source: "Synthetic queue fixture",
        provenance: "fixture",
        staleAfter: 180,
      },
      value: {
        family: "statistics",
        items: [
          { id: "pending", label: "Pending", value: { kind: "number", value: 12 }, unit: "jobs" },
          { id: "completed", label: "Completed", value: { kind: "number", value: 248 }, unit: "jobs" },
          { id: "failed", label: "Failed", value: { kind: "number", value: 0 }, unit: "jobs" },
          { id: "latency", label: "Queue p95", value: { kind: "missing" }, unit: "ms" },
        ],
      },
      sampledAt: iso(-10),
      issue: null,
      sourceIsStale: false,
      fieldNotices: {},
      failedResponse: null,
    },
    {
      config: {
        id: "demo-workers",
        title: "Active Workers",
        family: "list",
        source: "Synthetic workers fixture",
        provenance: "fixture",
        staleAfter: 180,
      },
      value: {
        family: "list",
        items: [
          { id: "w-1", title: "Ingest Worker A", detail: "Processing media index", state: "Running" },
          { id: "w-2", title: "Snapshot Relay B", detail: "Polling edge telemetry", state: "Ready" },
          { id: "w-3", title: "Archive Compactor", detail: "Scheduled 03:00 local", state: "Idle" },
        ],
      },
      sampledAt: iso(-22),
      issue: null,
      sourceIsStale: false,
      fieldNotices: {},
      failedResponse: null,
    },
    {
      config: {
        id: "demo-throughput",
        title: "Synthetic Throughput",
        family: "timeSeries",
        source: "Synthetic series fixture",
        provenance: "fixture",
        staleAfter: 180,
      },
      value: {
        family: "timeSeries",
        items: [
          {
            id: "throughput",
            title: "Jobs / min",
            unit: "jobs/min",
            points: [9, 13, 11, 18, 16, 22, 20, 25, 21, 24].map((val, idx) => ({
              date: iso((idx - 9) * 60),
              value: round1(val + wave * 2),
              segment: 0,
            })),
          },
        ],
      },
      sampledAt: iso(-15),
      issue: null,
      sourceIsStale: false,
      fieldNotices: {},
      failedResponse: null,
    },
  ];
}
