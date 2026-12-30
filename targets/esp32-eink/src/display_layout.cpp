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
    default: return 0;
  }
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
  for (int dy = 0; dy < h; ++dy) {
    for (int dx = 0; dx < w; ++dx) {
      setPixel(x + dx, y + dy, black);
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
    for (int bit = 0; bit < 8; ++bit) {
      if ((byte & (1U << bit)) != 0) ++total;
    }
  }
  return total;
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

void renderSnapshot(DisplayBuffer& canvas, const EinkSnapshot& snapshot) {
  canvas.clear(false);

  // Header bar
  canvas.fillRect(0, 0, static_cast<int>(DisplayBuffer::kWidth), 18, true);
  char header[64];
  std::snprintf(header, sizeof(header), "MIRADITA %s%s",
                snapshot.synthetic ? "[SYNTH]" : "[LIVE]",
                snapshot.stale ? " [STALE]" : "");
  canvas.drawText(4, 4, header, false);

  if (snapshot.hostCount == 0) {
    canvas.drawText(8, 42, "NO HOSTS REPORTED", true);
  } else {
    std::size_t rows = std::min<std::size_t>(snapshot.hostCount, 4);
    for (std::size_t i = 0; i < rows; ++i) {
      int y = 24 + static_cast<int>(i) * 22;
      char line[64];
      formatHostLine(snapshot.hosts[i], line, sizeof(line));
      canvas.drawText(4, y, line, true);
      const float cpu = snapshot.hosts[i].cpu;
      drawBar(canvas, 4, y + 12, static_cast<int>(DisplayBuffer::kWidth) - 8, 6,
              std::isfinite(cpu) ? cpu : 0.0F);
    }
  }

  // Footer
  canvas.drawRect(0, static_cast<int>(DisplayBuffer::kHeight) - 16, static_cast<int>(DisplayBuffer::kWidth), 16, true);
  canvas.drawText(4, static_cast<int>(DisplayBuffer::kHeight) - 12,
                  snapshot.timestamp[0] != '\0' ? snapshot.timestamp.data() : "TS UNKNOWN", true);
  // Only four rows fit; say so rather than silently dropping hosts.
  if (snapshot.totalHostsSeen > 4) {
    char more[16];
    std::snprintf(more, sizeof(more), "%u MORE",
                  static_cast<unsigned>(snapshot.totalHostsSeen - 4));
    canvas.drawText(static_cast<int>(DisplayBuffer::kWidth) - 68,
                    static_cast<int>(DisplayBuffer::kHeight) - 12, more, true);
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
