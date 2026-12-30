#pragma once

#include <array>
#include <cstddef>
#include <cstdint>

#include "eink_config.h"
#include "snapshot_parser.h"

namespace miradita::eink {

class DisplayBuffer {
 public:
  static constexpr std::size_t kWidth = MIRADITA_EINK_WIDTH;
  static constexpr std::size_t kHeight = MIRADITA_EINK_HEIGHT;
  static constexpr std::size_t kBytesPerRow = (kWidth + 7) / 8;
  static constexpr std::size_t kBufferSize = kBytesPerRow * kHeight;

  DisplayBuffer() { clear(false); }

  void clear(bool black = false);
  void setPixel(int x, int y, bool black);
  bool getPixel(int x, int y) const;
  void fillRect(int x, int y, int w, int h, bool black);
  void drawRect(int x, int y, int w, int h, bool black);
  void drawText(int x, int y, const char* text, bool black = true);

  std::size_t countBlackPixels() const;
  std::uint64_t contentHash() const;
  const std::uint8_t* data() const { return buffer_.data(); }
  std::size_t size() const { return buffer_.size(); }

 private:
  std::array<std::uint8_t, kBufferSize> buffer_{};
};

enum class HostAlertLevel : std::uint8_t {
  kHealthy = 0,
  kWarning = 1,
  kCritical = 2,
  kDown = 3
};

HostAlertLevel classifyHostAlert(const HostMetric& host);
std::size_t pageCountForSnapshot(const EinkSnapshot& snapshot);
std::size_t sortHostsByAttention(const EinkSnapshot& snapshot,
                                 std::array<std::size_t, kMaxHosts>& outIndices);
bool shouldFlushDisplay(bool hasPreviousHash,
                        std::uint64_t previousHash,
                        std::uint64_t currentHash,
                        std::uint8_t skippedRefreshes);

void formatHostLine(const HostMetric& host, char* out, std::size_t outSize);
void formatFreshnessBanner(const EinkSnapshot& snapshot, char* out, std::size_t outSize);
std::uint32_t computeSleepSeconds(const PollConfig& config, bool lastRequestOk, std::uint32_t consecutiveErrors);

void renderSnapshot(DisplayBuffer& canvas, const EinkSnapshot& snapshot, std::size_t pageIndex = 0);
void renderErrorState(DisplayBuffer& canvas, const char* errorTitle, const char* detail, const EinkSnapshot* cached = nullptr);

}  // namespace miradita::eink
