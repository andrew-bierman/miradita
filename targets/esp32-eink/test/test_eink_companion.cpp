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

}  // namespace

int main() {
  testParseHealthySnapshot();
  testParseStaleAndEmptyScenarios();
  testRejectInvalidPayloads();
  testUnavailableMetricsAndRequiredFlags();
  testFormattingAndSleepBackoff();
  testDisplayBufferRendering();
  std::printf("esp32-eink native unit tests: 6/6 passed\n");
  return 0;
}
