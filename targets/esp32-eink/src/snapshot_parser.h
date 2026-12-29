#pragma once

#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>

#include "eink_config.h"

namespace miradita::eink {

enum class ParseStatus : std::uint8_t {
  kOk = 0,
  kEmpty,
  kTooLarge,
  kMalformedJson,
  kInvalidSchema
};

struct HostMetric {
  std::array<char, 32> id{};
  std::array<char, 32> name{};
  std::array<char, 32> updated{};
  bool up = false;
  float cpu = NAN;  // NAN means unavailable, never zero
  float mem = NAN;  // NAN means unavailable, never zero
  float disk = NAN;  // NAN means unavailable, never zero
  float temp = NAN;  // NAN means unavailable, never zero
};

struct EinkSnapshot {
  int version = 0;
  std::array<char, 16> provenance{};
  std::array<char, 24> scenario{};
  std::array<char, 32> timestamp{};
  bool synthetic = false;
  bool stale = false;
  std::size_t hostCount = 0;
  std::size_t totalHostsSeen = 0;
  std::array<HostMetric, kMaxHosts> hosts{};
};

ParseStatus parseEinkSnapshot(const char* json, std::size_t length, EinkSnapshot& out);
const char* parseStatusLabel(ParseStatus status);

}  // namespace miradita::eink
