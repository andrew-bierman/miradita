#pragma once

#include <cstdint>

namespace miradita::eink {

#ifndef MIRADITA_EINK_WIDTH
#define MIRADITA_EINK_WIDTH 296
#endif

#ifndef MIRADITA_EINK_HEIGHT
#define MIRADITA_EINK_HEIGHT 128
#endif

constexpr std::size_t kMaxPayloadBytes = 4096;
constexpr std::size_t kMaxHosts = 8;

struct PollConfig {
  const char* wifiSsid = "";
  const char* wifiPassword = "";
  const char* endpointUrl = "https://worker.example.invalid/v1/eink-snapshot";
  const char* authHeader = "";  // "Bearer <token>" or "Basic <base64>"
  std::uint32_t pollIntervalSeconds = 300;
  std::uint32_t errorBackoffSeconds = 60;
  std::uint32_t maxErrorBackoffSeconds = 900;
  std::uint32_t httpTimeoutMs = 8000;
  const char* caCertPem = "";  // PEM root CA; required for https unless useTlsInsecure
  bool useTlsInsecure = false;
};

}  // namespace miradita::eink
