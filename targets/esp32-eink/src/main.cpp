#ifdef ARDUINO

#include <Arduino.h>
#include <GxEPD2_BW.h>
#include <HTTPClient.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <esp_sleep.h>

#include <cstring>

#include "display_layout.h"
#include "eink_config.h"
#include "snapshot_parser.h"

namespace {

// Waveshare 2.9" B/W (296x128) default SPI pinout on ESP32 DevKit
GxEPD2_BW<GxEPD2_290_T94_V2, GxEPD2_290_T94_V2::HEIGHT> display(
    GxEPD2_290_T94_V2(/*CS=*/5, /*DC=*/17, /*RST=*/16, /*BUSY=*/4));

RTC_DATA_ATTR std::uint32_t gConsecutiveErrors = 0;
RTC_DATA_ATTR bool gHasCachedSnapshot = false;
RTC_DATA_ATTR miradita::eink::EinkSnapshot gCachedSnapshot{};
RTC_DATA_ATTR bool gHasLastHash = false;
RTC_DATA_ATTR std::uint64_t gLastRenderedHash = 0;
RTC_DATA_ATTR std::uint8_t gSkippedRefreshes = 0;
RTC_DATA_ATTR std::uint8_t gPageIndex = 0;

miradita::eink::PollConfig loadConfig() {
  miradita::eink::PollConfig cfg;
#ifdef MIRADITA_WIFI_SSID
  cfg.wifiSsid = MIRADITA_WIFI_SSID;
#endif
#ifdef MIRADITA_WIFI_PASSWORD
  cfg.wifiPassword = MIRADITA_WIFI_PASSWORD;
#endif
#ifdef MIRADITA_EINK_URL
  cfg.endpointUrl = MIRADITA_EINK_URL;
#endif
#ifdef MIRADITA_AUTH_HEADER
  cfg.authHeader = MIRADITA_AUTH_HEADER;
#endif
#ifdef MIRADITA_CA_CERT
  cfg.caCertPem = MIRADITA_CA_CERT;
#endif
#ifdef MIRADITA_TLS_INSECURE
  cfg.useTlsInsecure = true;
#endif
  return cfg;
}

void flushCanvasToEink(const miradita::eink::DisplayBuffer& canvas) {
  display.init(115200, true, 2, false);
  display.setRotation(1);
  display.setFullWindow();
  display.firstPage();
  do {
    display.fillScreen(GxEPD_WHITE);
    display.drawBitmap(0, 0, canvas.data(),
                       static_cast<int16_t>(miradita::eink::DisplayBuffer::kWidth),
                       static_cast<int16_t>(miradita::eink::DisplayBuffer::kHeight),
                       GxEPD_BLACK);
  } while (display.nextPage());
  display.hibernate();
}

bool connectWifi(const miradita::eink::PollConfig& cfg) {
  WiFi.mode(WIFI_STA);
  WiFi.begin(cfg.wifiSsid, cfg.wifiPassword);
  const unsigned long deadline = millis() + 12000UL;
  while (WiFi.status() != WL_CONNECTED && millis() < deadline) {
    delay(150);
  }
  return WiFi.status() == WL_CONNECTED;
}

bool fetchSnapshot(const miradita::eink::PollConfig& cfg,
                   miradita::eink::EinkSnapshot& out,
                   const char*& errorTitle) {
  // The clients are declared first so they outlive http, which holds a reference.
  WiFiClient plainClient;
  WiFiClientSecure tlsClient;
  HTTPClient http;

  bool started = false;
  if (std::strncmp(cfg.endpointUrl, "https://", 8) == 0) {
    if (cfg.useTlsInsecure) {
      tlsClient.setInsecure();
    } else if (cfg.caCertPem[0] != '\0') {
      tlsClient.setCACert(cfg.caCertPem);
    } else {
      errorTitle = "NO CA CERT";
      return false;
    }
    started = http.begin(tlsClient, cfg.endpointUrl);
  } else {
    started = http.begin(plainClient, cfg.endpointUrl);
  }
  if (!started) {
    errorTitle = "HTTP INIT ERR";
    return false;
  }

  http.setTimeout(static_cast<uint16_t>(cfg.httpTimeoutMs));
  if (cfg.authHeader != nullptr && cfg.authHeader[0] != '\0') {
    http.addHeader("Authorization", cfg.authHeader);
  }

  const int status = http.GET();
  if (status != 200) {
    errorTitle = status == 401 ? "AUTH FAILED" : (status == 429 ? "RATE LIMITED" : "HTTP ERROR");
    http.end();
    return false;
  }

  String body = http.getString();
  http.end();

  const auto parseResult = miradita::eink::parseEinkSnapshot(body.c_str(), body.length(), out);
  if (parseResult != miradita::eink::ParseStatus::kOk) {
    errorTitle = "PARSE ERROR";
    return false;
  }
  return true;
}

}  // namespace

void setup() {
  Serial.begin(115200);
  const auto cfg = loadConfig();
  miradita::eink::DisplayBuffer canvas;
  miradita::eink::EinkSnapshot snapshot{};
  const char* errorTitle = nullptr;
  bool ok = false;

  if (connectWifi(cfg)) {
    ok = fetchSnapshot(cfg, snapshot, errorTitle);
  } else {
    errorTitle = "WIFI TIMEOUT";
  }

  WiFi.disconnect(true);
  WiFi.mode(WIFI_OFF);

  if (ok) {
    gConsecutiveErrors = 0;
    gCachedSnapshot = snapshot;
    gHasCachedSnapshot = true;
    const std::size_t pages = miradita::eink::pageCountForSnapshot(snapshot);
    const std::size_t activePage = pages > 1 ? (gPageIndex % pages) : 0;
    miradita::eink::renderSnapshot(canvas, snapshot, activePage);
    gPageIndex = pages > 1 ? static_cast<std::uint8_t>((activePage + 1) % pages) : 0;
  } else {
    ++gConsecutiveErrors;
    miradita::eink::renderErrorState(canvas, errorTitle, cfg.endpointUrl,
                                     gHasCachedSnapshot ? &gCachedSnapshot : nullptr);
  }

  const std::uint64_t frameHash = canvas.contentHash();
  if (miradita::eink::shouldFlushDisplay(gHasLastHash, gLastRenderedHash, frameHash, gSkippedRefreshes)) {
    flushCanvasToEink(canvas);
    gHasLastHash = true;
    gLastRenderedHash = frameHash;
    gSkippedRefreshes = 0;
  } else {
    ++gSkippedRefreshes;
  }

  // The first failure waits errorBackoffSeconds; each further one doubles it.
  const std::uint32_t sleepSec = miradita::eink::computeSleepSeconds(
      cfg, ok, gConsecutiveErrors > 0 ? gConsecutiveErrors - 1 : 0);
  esp_sleep_enable_timer_wakeup(static_cast<std::uint64_t>(sleepSec) * 1000000ULL);
  esp_deep_sleep_start();
}

void loop() {}

#endif  // ARDUINO
