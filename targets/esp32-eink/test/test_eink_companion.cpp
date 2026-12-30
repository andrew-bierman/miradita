#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstring>

#include "display_layout.h"
#include "eink_config.h"
#include "snapshot_parser.h"

namespace {

using namespace miradita::eink;

void testParseHealthySnapshot() {
  const char* json =
      R"({"v":1,"provenance":"synthetic","synthetic":true,"scenario":"healthy","ts":"2026-10-16T19:00:00.000Z","stale":false,"hosts":[{"id":"synthetichost001","name":"DEMO Server","status":"up","cpu":34.2,"mem":44.1,"disk":37.1,"temp":50.5,"updated":"2026-10-16T19:00:00.000Z"},{"id":"synthetichost002","name":"DEMO Workstation","status":"down","cpu":12.0,"mem":61.5,"disk":54.7,"temp":45.0,"updated":"2026-10-16T19:00:00.000Z"}]})";

  EinkSnapshot snapshot{};
  const ParseStatus status = parseEinkSnapshot(json, std::strlen(json), snapshot);
  assert(status == ParseStatus::kOk);
  assert(snapshot.version == 1);
  assert(std::strcmp(snapshot.provenance.data(), "synthetic") == 0);
  assert(std::strcmp(snapshot.scenario.data(), "healthy") == 0);
  assert(std::strcmp(snapshot.timestamp.data(), "2026-10-16T19:00:00.000Z") == 0);
  assert(snapshot.synthetic == true);
  assert(snapshot.stale == false);
  assert(snapshot.hostCount == 2);
  assert(std::strcmp(snapshot.hosts[0].name.data(), "DEMO Server") == 0);
  assert(snapshot.hosts[0].up == true);
  assert(std::fabs(snapshot.hosts[0].cpu - 34.2F) < 0.05F);
  assert(std::fabs(snapshot.hosts[0].mem - 44.1F) < 0.05F);
  assert(std::fabs(snapshot.hosts[0].disk - 37.1F) < 0.05F);
  assert(std::fabs(snapshot.hosts[0].temp - 50.5F) < 0.05F);
  assert(snapshot.hosts[1].up == false);
}

void testParseStaleAndEmptyScenarios() {
  const char* staleJson =
      R"({"v":1,"provenance":"live","synthetic":false,"scenario":"stale","ts":"2026-10-16T18:45:00.000Z","stale":true,"hosts":[]})";
  EinkSnapshot snapshot{};
  assert(parseEinkSnapshot(staleJson, std::strlen(staleJson), snapshot) == ParseStatus::kOk);
  assert(snapshot.synthetic == false);
  assert(snapshot.stale == true);
  assert(snapshot.hostCount == 0);
}

void testRejectInvalidPayloads() {
  EinkSnapshot snapshot{};
  assert(parseEinkSnapshot("", 0, snapshot) == ParseStatus::kEmpty);
  assert(parseEinkSnapshot("{}", 2, snapshot) == ParseStatus::kInvalidSchema);

  const char* badJson = R"({"v":1,"provenance":"synthetic","hosts":[)";
  assert(parseEinkSnapshot(badJson, std::strlen(badJson), snapshot) == ParseStatus::kMalformedJson);

  const char* badVersion = R"({"v":2,"provenance":"synthetic","hosts":[]})";
  assert(parseEinkSnapshot(badVersion, std::strlen(badVersion), snapshot) == ParseStatus::kInvalidSchema);

  char oversized[kMaxPayloadBytes + 16];
  std::memset(oversized, ' ', sizeof(oversized));
  assert(parseEinkSnapshot(oversized, sizeof(oversized), snapshot) == ParseStatus::kTooLarge);
}

void testUnavailableMetricsAndRequiredFlags() {
  const char* json =
      R"({"v":1,"provenance":"live","synthetic":false,"stale":false,"hosts":[{"name":"h","status":"up","cpu":null}]})";
  EinkSnapshot snapshot{};
  assert(parseEinkSnapshot(json, std::strlen(json), snapshot) == ParseStatus::kOk);
  assert(std::isnan(snapshot.hosts[0].cpu));
  assert(std::isnan(snapshot.hosts[0].mem));
  char line[64]{};
  formatHostLine(snapshot.hosts[0], line, sizeof(line));
  assert(std::strstr(line, "C --") != nullptr);
  assert(std::strstr(line, "M --") != nullptr);

  // Without these a synthetic or stale payload would be labelled live and fresh.
  const char* noSynthetic = R"({"v":1,"provenance":"synthetic","stale":false,"hosts":[]})";
  assert(parseEinkSnapshot(noSynthetic, std::strlen(noSynthetic), snapshot) == ParseStatus::kInvalidSchema);
  const char* noStale = R"({"v":1,"provenance":"synthetic","synthetic":true,"hosts":[]})";
  assert(parseEinkSnapshot(noStale, std::strlen(noStale), snapshot) == ParseStatus::kInvalidSchema);
}

void testFormattingAndSleepBackoff() {
  HostMetric host{};
  std::snprintf(host.name.data(), host.name.size(), "DEMO Server");
  host.up = true;
  host.cpu = 34.0F;
  host.mem = 44.0F;
  host.disk = 37.0F;
  host.temp = 51.0F;

  char line[64]{};
  formatHostLine(host, line, sizeof(line));
  assert(std::strstr(line, "DEMO Server") != nullptr);
  assert(std::strstr(line, "UP") != nullptr);
  assert(std::strstr(line, "C 34") != nullptr);

  EinkSnapshot snap{};
  snap.synthetic = true;
  snap.stale = true;
  std::snprintf(snap.timestamp.data(), snap.timestamp.size(), "2026-10-16T19:00:00Z");
  // The widest possible line must fit the panel: x=4, 8 px per character.
  HostMetric wide = host;
  std::snprintf(wide.name.data(), wide.name.size(), "a-very-long-host-name");
  wide.cpu = wide.mem = wide.disk = wide.temp = 100.0F;
  formatHostLine(wide, line, sizeof(line));
  assert(4 + std::strlen(line) * 8 <= DisplayBuffer::kWidth);
  assert(std::strstr(line, "100C") != nullptr);

  char banner[96]{};
  formatFreshnessBanner(snap, banner, sizeof(banner));
  assert(std::strstr(banner, "SYNTHETIC") != nullptr);
  assert(std::strstr(banner, "STALE") != nullptr);

  PollConfig cfg{};
  cfg.pollIntervalSeconds = 300;
  cfg.errorBackoffSeconds = 60;
  cfg.maxErrorBackoffSeconds = 900;
  assert(computeSleepSeconds(cfg, true, 0) == 300);
  assert(computeSleepSeconds(cfg, false, 0) == 60);
  assert(computeSleepSeconds(cfg, false, 1) == 120);
  assert(computeSleepSeconds(cfg, false, 10) == 900);
}

void testDisplayBufferRendering() {
  const char* json =
      R"({"v":1,"provenance":"synthetic","synthetic":true,"scenario":"healthy","ts":"2026-10-16T19:00:00.000Z","stale":false,"hosts":[{"id":"h1","name":"DEMO Server","status":"up","cpu":55.0,"mem":40.0,"disk":30.0,"temp":48.0,"updated":"2026-10-16T19:00:00.000Z"}]})";
  EinkSnapshot snap{};
  assert(parseEinkSnapshot(json, std::strlen(json), snap) == ParseStatus::kOk);

  DisplayBuffer canvas;
  assert(canvas.countBlackPixels() == 0);

  renderSnapshot(canvas, snap);
  assert(canvas.countBlackPixels() > 500);

  renderErrorState(canvas, "AUTH FAILED", "401", &snap);
  assert(canvas.countBlackPixels() > 500);

  renderErrorState(canvas, "WIFI TIMEOUT", "RETRY", nullptr);
  assert(canvas.countBlackPixels() > 400);
}

void testFastFillRectPopcountAndHash() {
  struct RectCase {
    int x;
    int y;
    int w;
    int h;
    bool black;
  };
  const RectCase cases[] = {
      {0, 0, 296, 18, true},
      {3, 5, 4, 3, true},      // single byte unaligned
      {5, 10, 23, 7, true},    // spans 4 bytes with partial ends
      {8, 12, 16, 4, false},   // byte-aligned clear inside filled region
      {-4, -2, 12, 6, true},   // clipped negative origin
      {290, 124, 20, 10, true} // clipped past far corner
  };

  DisplayBuffer fast;
  DisplayBuffer ref;
  for (const auto& tc : cases) {
    fast.fillRect(tc.x, tc.y, tc.w, tc.h, tc.black);
    for (int dy = 0; dy < tc.h; ++dy) {
      for (int dx = 0; dx < tc.w; ++dx) {
        ref.setPixel(tc.x + dx, tc.y + dy, tc.black);
      }
    }
    assert(fast.countBlackPixels() == ref.countBlackPixels());
    assert(fast.contentHash() == ref.contentHash());
    for (int y = 0; y < static_cast<int>(DisplayBuffer::kHeight); ++y) {
      for (int x = 0; x < static_cast<int>(DisplayBuffer::kWidth); ++x) {
        assert(fast.getPixel(x, y) == ref.getPixel(x, y));
      }
    }
  }

  const std::uint64_t beforeFlip = fast.contentHash();
  fast.setPixel(100, 60, !fast.getPixel(100, 60));
  assert(fast.contentHash() != beforeFlip);
}

void testAttentionClassificationAndOrdering() {
  EinkSnapshot snap{};
  snap.hostCount = 5;
  snap.totalHostsSeen = 5;

  // 0: healthy low
  std::snprintf(snap.hosts[0].name.data(), snap.hosts[0].name.size(), "alpha");
  snap.hosts[0].up = true;
  snap.hosts[0].cpu = 15.0F;
  snap.hosts[0].mem = 20.0F;
  snap.hosts[0].disk = 30.0F;

  // 1: warning memory
  std::snprintf(snap.hosts[1].name.data(), snap.hosts[1].name.size(), "beta");
  snap.hosts[1].up = true;
  snap.hosts[1].cpu = 40.0F;
  snap.hosts[1].mem = 82.0F;
  snap.hosts[1].disk = 50.0F;

  // 2: critical temperature despite low CPU
  std::snprintf(snap.hosts[2].name.data(), snap.hosts[2].name.size(), "gamma");
  snap.hosts[2].up = true;
  snap.hosts[2].cpu = 35.0F;
  snap.hosts[2].temp = 84.0F;

  // 3: down host with NaN metrics
  std::snprintf(snap.hosts[3].name.data(), snap.hosts[3].name.size(), "delta");
  snap.hosts[3].up = false;

  // 4: critical CPU (higher utilization than gamma)
  std::snprintf(snap.hosts[4].name.data(), snap.hosts[4].name.size(), "epsilon");
  snap.hosts[4].up = true;
  snap.hosts[4].cpu = 96.0F;

  assert(classifyHostAlert(snap.hosts[0]) == HostAlertLevel::kHealthy);
  assert(classifyHostAlert(snap.hosts[1]) == HostAlertLevel::kWarning);
  assert(classifyHostAlert(snap.hosts[2]) == HostAlertLevel::kCritical);
  assert(classifyHostAlert(snap.hosts[3]) == HostAlertLevel::kDown);
  assert(classifyHostAlert(snap.hosts[4]) == HostAlertLevel::kCritical);

  std::array<std::size_t, kMaxHosts> order{};
  const std::size_t count = sortHostsByAttention(snap, order);
  assert(count == 5);
  assert(order[0] == 3);  // down first
  assert(order[1] == 4);  // critical 96% CPU
  assert(order[2] == 2);  // critical 84C temp
  assert(order[3] == 1);  // warning 82% mem
  assert(order[4] == 0);  // healthy last
}

void testPaginationAndRefreshSkipPolicy() {
  EinkSnapshot snap{};
  snap.version = 1;
  snap.hostCount = 6;
  snap.totalHostsSeen = 10;
  std::snprintf(snap.timestamp.data(), snap.timestamp.size(), "2026-10-16T19:00:00Z");
  for (std::size_t i = 0; i < snap.hostCount; ++i) {
    std::snprintf(snap.hosts[i].name.data(), snap.hosts[i].name.size(), "node-%u", static_cast<unsigned>(i + 1));
    snap.hosts[i].up = (i != 5);  // last host is down -> promoted to page 1!
    snap.hosts[i].cpu = 10.0F + static_cast<float>(i) * 10.0F;
  }

  assert(pageCountForSnapshot(snap) == 2);

  DisplayBuffer page0;
  DisplayBuffer page1;
  DisplayBuffer pageWrapped;
  renderSnapshot(page0, snap, 0);
  renderSnapshot(page1, snap, 1);
  renderSnapshot(pageWrapped, snap, 2);

  assert(page0.contentHash() != page1.contentHash());
  assert(page0.contentHash() == pageWrapped.contentHash());
  // Left alert rail must be lit for the down host promoted to row 0 on page 0.
  assert(page0.getPixel(1, 26));
  // Alert rail must NOT be lit on page 1 where all remaining hosts are healthy.
  assert(!page1.getPixel(1, 26));

  // Refresh-skipping policy saves battery while preventing ghosting.
  const std::uint64_t h0 = page0.contentHash();
  const std::uint64_t h1 = page1.contentHash();
  assert(shouldFlushDisplay(false, 0, h0, 0) == true);
  assert(shouldFlushDisplay(true, h0, h0, 0) == false);
  assert(shouldFlushDisplay(true, h0, h0, kMaxSkippedRefreshes - 1) == false);
  assert(shouldFlushDisplay(true, h0, h0, kMaxSkippedRefreshes) == true);
  assert(shouldFlushDisplay(true, h0, h1, 0) == true);

  // Verify new alert/overflow glyphs render pixels.
  DisplayBuffer glyphCanvas;
  glyphCanvas.drawText(4, 4, "!+", true);
  assert(glyphCanvas.countBlackPixels() > 16);
}

}  // namespace

int main() {
  testParseHealthySnapshot();
  testParseStaleAndEmptyScenarios();
  testRejectInvalidPayloads();
  testUnavailableMetricsAndRequiredFlags();
  testFormattingAndSleepBackoff();
  testDisplayBufferRendering();
  testFastFillRectPopcountAndHash();
  testAttentionClassificationAndOrdering();
  testPaginationAndRefreshSkipPolicy();
  std::printf("esp32-eink native unit tests: 9/9 passed\n");
  return 0;
}
