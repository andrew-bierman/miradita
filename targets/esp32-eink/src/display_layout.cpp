#include "display_layout.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstring>

namespace miradita::eink {
namespace {

// Compact 3x5 bitmap font for uppercase ASCII, digits, and punctuation (packed 15 bits per glyph).
std::uint16_t glyphBits(char ch) {
  char c = static_cast<char>(std::toupper(static_cast<unsigned char>(ch)));
  switch (c) {
    case 'A': return 0b010101111101101;
    case 'B': return 0b110101110101110;
    case 'C': return 0b011100100100011;
    case 'D': return 0b110101101101110;
    case 'E': return 0b111100110100111;
    case 'F': return 0b111100110100100;
    case 'G': return 0b011100101101011;
    case 'H': return 0b101101111101101;
    case 'I': return 0b111010010010111;
    case 'J': return 0b001001001101010;
    case 'K': return 0b101101110101101;
    case 'L': return 0b100100100100111;
    case 'M': return 0b101111101101101;
    case 'N': return 0b101111111101101;
    case 'O': return 0b010101101101010;
    case 'P': return 0b110101110100100;
    case 'Q': return 0b010101101111011;
    case 'R': return 0b110101110101101;
    case 'S': return 0b011100010001110;
    case 'T': return 0b111010010010010;
    case 'U': return 0b101101101101111;
    case 'V': return 0b101101101010010;
    case 'W': return 0b101101101111101;
    case 'X': return 0b101101010101101;
    case 'Y': return 0b101101010010010;
    case 'Z': return 0b111001010100111;
    case '0': return 0b111101101101111;
    case '1': return 0b010110010010111;
    case '2': return 0b111001111100111;
    case '3': return 0b111001111001111;
    case '4': return 0b101101111001001;
    case '5': return 0b111100111001111;
    case '6': return 0b111100111101111;
    case '7': return 0b111001001001001;
    case '8': return 0b111101111101111;
    case '9': return 0b111101111001111;
    case ':': return 0b000010000010000;
    case '.': return 0b000000000000010;
    case '-': return 0b000000111000000;
    case '/': return 0b001001010100100;
    case '%': return 0b101001010100101;
    case '[': return 0b110100100100110;
    case ']': return 0b011001001001011;
    case '!': return 0b010010010000010;
    case '+': return 0b000010111010000;
    default: return 0;
  }
}

constexpr std::uint8_t kNibblePopcount[16] = {
    0, 1, 1, 2, 1, 2, 2, 3,
    1, 2, 2, 3, 2, 3, 3, 4,
};

float peakHostUtilization(const HostMetric& host) {
  float peak = -1.0F;
  if (std::isfinite(host.cpu) && host.cpu > peak) peak = host.cpu;
  if (std::isfinite(host.mem) && host.mem > peak) peak = host.mem;
  if (std::isfinite(host.disk) && host.disk > peak) peak = host.disk;
  return peak;
}

void drawBar(DisplayBuffer& canvas, int x, int y, int w, int h, float percent) {
  canvas.drawRect(x, y, w, h, true);
  float clamped = std::max(0.0F, std::min(100.0F, percent));
  int innerW = static_cast<int>(((w - 2) * clamped) / 100.0F);
  if (innerW > 0) {
    canvas.fillRect(x + 1, y + 1, innerW, h - 2, true);
  }
}

void formatMetric(float value, char* out, std::size_t outSize) {
  if (std::isfinite(value)) {
    std::snprintf(out, outSize, "%3.0f", value);
  } else {
    std::snprintf(out, outSize, " --");
  }
}

}  // namespace

void DisplayBuffer::clear(bool black) {
  buffer_.fill(black ? 0xFF : 0x00);
}

void DisplayBuffer::setPixel(int x, int y, bool black) {
  if (x < 0 || y < 0 || static_cast<std::size_t>(x) >= kWidth ||
      static_cast<std::size_t>(y) >= kHeight) {
    return;
  }
  std::size_t byteIdx = static_cast<std::size_t>(y) * kBytesPerRow + (static_cast<std::size_t>(x) / 8);
  std::uint8_t mask = static_cast<std::uint8_t>(0x80U >> (x % 8));
  if (black) {
    buffer_[byteIdx] |= mask;
  } else {
    buffer_[byteIdx] &= static_cast<std::uint8_t>(~mask);
  }
}

bool DisplayBuffer::getPixel(int x, int y) const {
  if (x < 0 || y < 0 || static_cast<std::size_t>(x) >= kWidth ||
      static_cast<std::size_t>(y) >= kHeight) {
    return false;
  }
  std::size_t byteIdx = static_cast<std::size_t>(y) * kBytesPerRow + (static_cast<std::size_t>(x) / 8);
  std::uint8_t mask = static_cast<std::uint8_t>(0x80U >> (x % 8));
  return (buffer_[byteIdx] & mask) != 0;
}

void DisplayBuffer::fillRect(int x, int y, int w, int h, bool black) {
  if (w <= 0 || h <= 0) return;
  const int x0 = std::max(0, x);
  const int y0 = std::max(0, y);
  const int x1 = std::min(static_cast<int>(kWidth), x + w);
  const int y1 = std::min(static_cast<int>(kHeight), y + h);
  if (x0 >= x1 || y0 >= y1) return;

  const std::size_t firstByte = static_cast<std::size_t>(x0) / 8;
  const std::size_t lastByte = static_cast<std::size_t>(x1 - 1) / 8;
  const std::uint8_t leadMask = static_cast<std::uint8_t>(0xFFU >> (x0 % 8));
  const int trailingBits = ((x1 - 1) % 8) + 1;
  const std::uint8_t trailMask = static_cast<std::uint8_t>(0xFFU << (8 - trailingBits));
  const std::uint8_t fillByte = black ? 0xFFU : 0x00U;

  for (int row = y0; row < y1; ++row) {
    std::uint8_t* rowPtr = buffer_.data() + static_cast<std::size_t>(row) * kBytesPerRow;
    if (firstByte == lastByte) {
      const std::uint8_t mask = static_cast<std::uint8_t>(leadMask & trailMask);
      if (black) {
        rowPtr[firstByte] |= mask;
      } else {
        rowPtr[firstByte] &= static_cast<std::uint8_t>(~mask);
      }
      continue;
    }

    if (black) {
      rowPtr[firstByte] |= leadMask;
    } else {
      rowPtr[firstByte] &= static_cast<std::uint8_t>(~leadMask);
    }

    if (lastByte > firstByte + 1) {
      std::memset(rowPtr + firstByte + 1, fillByte, lastByte - firstByte - 1);
    }

    if (black) {
      rowPtr[lastByte] |= trailMask;
    } else {
      rowPtr[lastByte] &= static_cast<std::uint8_t>(~trailMask);
    }
  }
}

void DisplayBuffer::drawRect(int x, int y, int w, int h, bool black) {
  if (w <= 0 || h <= 0) return;
  for (int dx = 0; dx < w; ++dx) {
    setPixel(x + dx, y, black);
    setPixel(x + dx, y + h - 1, black);
  }
  for (int dy = 0; dy < h; ++dy) {
    setPixel(x, y + dy, black);
    setPixel(x + w - 1, y + dy, black);
  }
}

void DisplayBuffer::drawText(int x, int y, const char* text, bool black) {
  if (text == nullptr) return;
  int cursorX = x;
  for (std::size_t i = 0; text[i] != '\0'; ++i) {
    std::uint16_t bits = glyphBits(text[i]);
    for (int row = 0; row < 5; ++row) {
      for (int col = 0; col < 3; ++col) {
        int bitIndex = 14 - (row * 3 + col);
        if ((bits & (1U << bitIndex)) != 0) {
          setPixel(cursorX + col * 2, y + row * 2, black);
          setPixel(cursorX + col * 2 + 1, y + row * 2, black);
          setPixel(cursorX + col * 2, y + row * 2 + 1, black);
          setPixel(cursorX + col * 2 + 1, y + row * 2 + 1, black);
        }
      }
    }
    cursorX += 8;
  }
}

std::size_t DisplayBuffer::countBlackPixels() const {
  std::size_t total = 0;
  for (std::uint8_t byte : buffer_) {
    total += kNibblePopcount[byte >> 4] + kNibblePopcount[byte & 0x0FU];
  }
  return total;
}

std::uint64_t DisplayBuffer::contentHash() const {
  std::uint64_t hash = 14695981039346656037ULL;
  for (std::uint8_t byte : buffer_) {
    hash ^= static_cast<std::uint64_t>(byte);
    hash *= 1099511628211ULL;
  }
  return hash;
}

HostAlertLevel classifyHostAlert(const HostMetric& host) {
  if (!host.up) return HostAlertLevel::kDown;
  const float peak = peakHostUtilization(host);
  const bool criticalTemp = std::isfinite(host.temp) && host.temp >= kTempCriticalCelsius;
  if (peak >= kUtilizationCriticalPercent || criticalTemp) {
    return HostAlertLevel::kCritical;
  }
  const bool warningTemp = std::isfinite(host.temp) && host.temp >= kTempWarningCelsius;
  if (peak >= kUtilizationWarningPercent || warningTemp) {
    return HostAlertLevel::kWarning;
  }
  return HostAlertLevel::kHealthy;
}

std::size_t pageCountForSnapshot(const EinkSnapshot& snapshot) {
  const std::size_t count = std::min(snapshot.hostCount, kMaxHosts);
  if (count == 0) return 1;
  return (count + kHostsPerPage - 1) / kHostsPerPage;
}

std::size_t sortHostsByAttention(const EinkSnapshot& snapshot,
                                 std::array<std::size_t, kMaxHosts>& outIndices) {
  const std::size_t count = std::min(snapshot.hostCount, kMaxHosts);
  for (std::size_t i = 0; i < count; ++i) {
    outIndices[i] = i;
  }
  std::stable_sort(outIndices.begin(), outIndices.begin() + static_cast<std::ptrdiff_t>(count),
                   [&snapshot](std::size_t a, std::size_t b) {
                     const auto levelA = classifyHostAlert(snapshot.hosts[a]);
                     const auto levelB = classifyHostAlert(snapshot.hosts[b]);
                     if (levelA != levelB) {
                       return static_cast<std::uint8_t>(levelA) > static_cast<std::uint8_t>(levelB);
                     }
                     const float peakA = peakHostUtilization(snapshot.hosts[a]);
                     const float peakB = peakHostUtilization(snapshot.hosts[b]);
                     if (peakA != peakB) {
                       return peakA > peakB;
                     }
                     return a < b;
                   });
  return count;
}

bool shouldFlushDisplay(bool hasPreviousHash,
                        std::uint64_t previousHash,
                        std::uint64_t currentHash,
                        std::uint8_t skippedRefreshes) {
  if (!hasPreviousHash) return true;
  if (previousHash != currentHash) return true;
  return skippedRefreshes >= kMaxSkippedRefreshes;
}

void formatHostLine(const HostMetric& host, char* out, std::size_t outSize) {
  if (out == nullptr || outSize == 0) return;
  char cpu[8], mem[8], disk[8], temp[8];
  formatMetric(host.cpu, cpu, sizeof(cpu));
  formatMetric(host.mem, mem, sizeof(mem));
  formatMetric(host.disk, disk, sizeof(disk));
  formatMetric(host.temp, temp, sizeof(temp));
  // Worst case is 34 characters; the 296 px panel fits 36 at 8 px each.
  std::snprintf(out, outSize, "%-11.11s %s C%s M%s D%s %sC",
                host.name.data(), host.up ? "UP" : "DN", cpu, mem, disk, temp);
}

void formatFreshnessBanner(const EinkSnapshot& snapshot, char* out, std::size_t outSize) {
  if (out == nullptr || outSize == 0) return;
  const char* prov = snapshot.synthetic ? "SYNTHETIC" : "LIVE";
  const char* state = snapshot.stale ? "STALE" : "FRESH";
  std::snprintf(out, outSize, "MIRADITA %s %s %s", prov, state, snapshot.timestamp.data());
}

std::uint32_t computeSleepSeconds(const PollConfig& config, bool lastRequestOk, std::uint32_t consecutiveErrors) {
  if (lastRequestOk) {
    return config.pollIntervalSeconds > 0 ? config.pollIntervalSeconds : 60;
  }
  std::uint32_t shift = consecutiveErrors > 4 ? 4 : consecutiveErrors;
  std::uint32_t delay = config.errorBackoffSeconds << shift;
  return std::min(delay, config.maxErrorBackoffSeconds);
}

void renderSnapshot(DisplayBuffer& canvas, const EinkSnapshot& snapshot, std::size_t pageIndex) {
  canvas.clear(false);

  std::array<std::size_t, kMaxHosts> ranked{};
  const std::size_t rankedCount = sortHostsByAttention(snapshot, ranked);

  std::size_t alertCount = 0;
  for (std::size_t i = 0; i < rankedCount; ++i) {
    if (classifyHostAlert(snapshot.hosts[ranked[i]]) != HostAlertLevel::kHealthy) {
      ++alertCount;
    }
  }

  // Header bar
  canvas.fillRect(0, 0, static_cast<int>(DisplayBuffer::kWidth), 18, true);
  char header[64];
  if (alertCount > 0) {
    std::snprintf(header, sizeof(header), "MIRADITA %s%s !%u",
                  snapshot.synthetic ? "[SYNTH]" : "[LIVE]",
                  snapshot.stale ? " [STALE]" : "",
                  static_cast<unsigned>(alertCount));
  } else {
    std::snprintf(header, sizeof(header), "MIRADITA %s%s",
                  snapshot.synthetic ? "[SYNTH]" : "[LIVE]",
                  snapshot.stale ? " [STALE]" : "");
  }
  canvas.drawText(4, 4, header, false);

  const std::size_t pages = pageCountForSnapshot(snapshot);
  const std::size_t activePage = pages > 0 ? (pageIndex % pages) : 0;

  if (rankedCount == 0) {
    canvas.drawText(8, 42, "NO HOSTS REPORTED", true);
  } else {
    const std::size_t startIdx = activePage * kHostsPerPage;
    const std::size_t endIdx = std::min(rankedCount, startIdx + kHostsPerPage);
    for (std::size_t slot = 0; startIdx + slot < endIdx; ++slot) {
      const HostMetric& host = snapshot.hosts[ranked[startIdx + slot]];
      const HostAlertLevel alert = classifyHostAlert(host);
      const int y = 24 + static_cast<int>(slot) * 22;

      // High-contrast left alert rail for down/critical hosts so outages jump out on B/W e-ink.
      if (alert == HostAlertLevel::kDown || alert == HostAlertLevel::kCritical) {
        canvas.fillRect(0, y, 3, 18, true);
      }

      char line[64];
      formatHostLine(host, line, sizeof(line));
      canvas.drawText(4, y, line, true);
      const float cpu = host.cpu;
      drawBar(canvas, 4, y + 12, static_cast<int>(DisplayBuffer::kWidth) - 8, 6,
              std::isfinite(cpu) ? cpu : 0.0F);
    }
  }

  // Footer
  canvas.drawRect(0, static_cast<int>(DisplayBuffer::kHeight) - 16, static_cast<int>(DisplayBuffer::kWidth), 16, true);
  canvas.drawText(4, static_cast<int>(DisplayBuffer::kHeight) - 12,
                  snapshot.timestamp[0] != '\0' ? snapshot.timestamp.data() : "TS UNKNOWN", true);
  // Show pagination progress (P1/2) and any host overflow beyond kMaxHosts clearly.
  char footerRight[24]{};
  if (pages > 1 && snapshot.totalHostsSeen > rankedCount) {
    std::snprintf(footerRight, sizeof(footerRight), "P%u/%u +%u",
                  static_cast<unsigned>(activePage + 1),
                  static_cast<unsigned>(pages),
                  static_cast<unsigned>(snapshot.totalHostsSeen - rankedCount));
  } else if (pages > 1) {
    std::snprintf(footerRight, sizeof(footerRight), "P%u/%u",
                  static_cast<unsigned>(activePage + 1),
                  static_cast<unsigned>(pages));
  } else if (snapshot.totalHostsSeen > kHostsPerPage) {
    std::snprintf(footerRight, sizeof(footerRight), "%u MORE",
                  static_cast<unsigned>(snapshot.totalHostsSeen - kHostsPerPage));
  }
  if (footerRight[0] != '\0') {
    const int textW = static_cast<int>(std::strlen(footerRight)) * 8;
    const int rightX = std::max(4, static_cast<int>(DisplayBuffer::kWidth) - textW - 4);
    canvas.drawText(rightX, static_cast<int>(DisplayBuffer::kHeight) - 12, footerRight, true);
  }
}

void renderErrorState(DisplayBuffer& canvas, const char* errorTitle, const char* detail, const EinkSnapshot* cached) {
  if (cached != nullptr && cached->hostCount > 0) {
    EinkSnapshot staleCopy = *cached;
    staleCopy.stale = true;
    renderSnapshot(canvas, staleCopy);
    canvas.fillRect(0, static_cast<int>(DisplayBuffer::kHeight) - 16, static_cast<int>(DisplayBuffer::kWidth), 16, true);
    canvas.drawText(4, static_cast<int>(DisplayBuffer::kHeight) - 12,
                    errorTitle != nullptr ? errorTitle : "SYNC ERR", false);
    return;
  }

  canvas.clear(false);
  canvas.fillRect(0, 0, static_cast<int>(DisplayBuffer::kWidth), 18, true);
  canvas.drawText(4, 4, "MIRADITA [OFFLINE]", false);
  canvas.drawText(8, 36, errorTitle != nullptr ? errorTitle : "POLL FAILED", true);
  if (detail != nullptr) {
    canvas.drawText(8, 56, detail, true);
  }
}

}  // namespace miradita::eink
