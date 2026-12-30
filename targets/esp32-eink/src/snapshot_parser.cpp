#include "snapshot_parser.h"

#include <cctype>
#include <cstdlib>
#include <cstring>

namespace miradita::eink {
namespace {

class Cursor {
 public:
  Cursor(const char* data, std::size_t len) : data_(data), len_(len), pos_(0) {}

  void skipWhitespace() {
    while (pos_ < len_ && std::isspace(static_cast<unsigned char>(data_[pos_]))) {
      ++pos_;
    }
  }

  bool atEnd() const { return pos_ >= len_; }

  bool consume(char expected) {
    skipWhitespace();
    if (pos_ < len_ && data_[pos_] == expected) {
      ++pos_;
      return true;
    }
    return false;
  }

  template <std::size_t N>
  bool readString(std::array<char, N>& out) {
    skipWhitespace();
    if (pos_ >= len_ || data_[pos_] != '"') {
      return false;
    }
    ++pos_;
    std::size_t written = 0;
    while (pos_ < len_) {
      char ch = data_[pos_++];
      if (ch == '"') {
        out[written] = '\0';
        return true;
      }
      if (ch == '\\') {
        if (pos_ >= len_) return false;
        char esc = data_[pos_++];
        switch (esc) {
          case '"': ch = '"'; break;
          case '\\': ch = '\\'; break;
          case '/': ch = '/'; break;
          case 'b': ch = '\b'; break;
          case 'f': ch = '\f'; break;
          case 'n': ch = '\n'; break;
          case 'r': ch = '\r'; break;
          case 't': ch = '\t'; break;
          default: ch = esc; break;
        }
      }
      if (written + 1 < N) {
        out[written++] = ch;
      }
    }
    return false;
  }

  bool readBool(bool& out) {
    skipWhitespace();
    if (pos_ + 4 <= len_ && std::strncmp(data_ + pos_, "true", 4) == 0) {
      pos_ += 4;
      out = true;
      return true;
    }
    if (pos_ + 5 <= len_ && std::strncmp(data_ + pos_, "false", 5) == 0) {
      pos_ += 5;
      out = false;
      return true;
    }
    return false;
  }

  bool consumeNull() {
    skipWhitespace();
    if (pos_ + 4 <= len_ && std::strncmp(data_ + pos_, "null", 4) == 0) {
      pos_ += 4;
      return true;
    }
    return false;
  }

  bool readMetric(float& out) {
    if (consumeNull()) return true;
    double value = 0.0;
    if (!readNumber(value)) return false;
    out = static_cast<float>(value);
    return true;
  }

  bool readNumber(double& out) {
    skipWhitespace();
    if (pos_ >= len_) return false;
    char buf[48];
    std::size_t n = 0;
    while (pos_ < len_ && n + 1 < sizeof(buf)) {
      char ch = data_[pos_];
      if (std::isdigit(static_cast<unsigned char>(ch)) || ch == '-' || ch == '+' ||
          ch == '.' || ch == 'e' || ch == 'E') {
        buf[n++] = ch;
        ++pos_;
      } else {
        break;
      }
    }
    if (n == 0) return false;
    buf[n] = '\0';
    char* endPtr = nullptr;
    out = std::strtod(buf, &endPtr);
    return endPtr == buf + n;
  }

  bool skipValue(int depth = 0) {
    if (depth > 8) return false;
    skipWhitespace();
    if (pos_ >= len_) return false;
    char ch = data_[pos_];
    if (ch == '"') {
      std::array<char, 8> scratch{};
      return readString(scratch);
    }
    if (ch == '{') {
      ++pos_;
      skipWhitespace();
      if (consume('}')) return true;
      while (true) {
        std::array<char, 8> key{};
        if (!readString(key) || !consume(':') || !skipValue(depth + 1)) return false;
        if (consume('}')) return true;
        if (!consume(',')) return false;
      }
    }
    if (ch == '[') {
      ++pos_;
      skipWhitespace();
      if (consume(']')) return true;
      while (true) {
        if (!skipValue(depth + 1)) return false;
        if (consume(']')) return true;
        if (!consume(',')) return false;
      }
    }
    if (ch == 't' || ch == 'f') {
      bool b = false;
      return readBool(b);
    }
    if (pos_ + 4 <= len_ && std::strncmp(data_ + pos_, "null", 4) == 0) {
      pos_ += 4;
      return true;
    }
    double num = 0.0;
    return readNumber(num);
  }

 private:
  const char* data_;
  std::size_t len_;
  std::size_t pos_;
};

bool parseHostObject(Cursor& cursor, HostMetric& host, bool& hasStatus) {
  if (!cursor.consume('{')) return false;
  if (cursor.consume('}')) return true;

  while (true) {
    std::array<char, 32> key{};
    if (!cursor.readString(key) || !cursor.consume(':')) return false;

    if (std::strcmp(key.data(), "id") == 0) {
      if (!cursor.readString(host.id)) return false;
    } else if (std::strcmp(key.data(), "name") == 0) {
      if (!cursor.readString(host.name)) return false;
    } else if (std::strcmp(key.data(), "updated") == 0) {
      if (!cursor.readString(host.updated)) return false;
    } else if (std::strcmp(key.data(), "status") == 0) {
      std::array<char, 16> statusStr{};
      if (!cursor.readString(statusStr)) return false;
      if (std::strcmp(statusStr.data(), "up") == 0) {
        host.up = true;
        hasStatus = true;
      } else if (std::strcmp(statusStr.data(), "down") == 0) {
        host.up = false;
        hasStatus = true;
      } else {
        return false;
      }
    } else if (std::strcmp(key.data(), "cpu") == 0) {
      if (!cursor.readMetric(host.cpu)) return false;
    } else if (std::strcmp(key.data(), "mem") == 0) {
      if (!cursor.readMetric(host.mem)) return false;
    } else if (std::strcmp(key.data(), "disk") == 0) {
      if (!cursor.readMetric(host.disk)) return false;
    } else if (std::strcmp(key.data(), "temp") == 0) {
      if (!cursor.readMetric(host.temp)) return false;
    } else {
      if (!cursor.skipValue()) return false;
    }

    if (cursor.consume('}')) return true;
    if (!cursor.consume(',')) return false;
  }
}

}  // namespace

ParseStatus parseEinkSnapshot(const char* json, std::size_t length, EinkSnapshot& out) {
  out = EinkSnapshot{};
  if (json == nullptr || length == 0) return ParseStatus::kEmpty;
  if (length > kMaxPayloadBytes) return ParseStatus::kTooLarge;

  Cursor cursor(json, length);
  if (!cursor.consume('{')) return ParseStatus::kMalformedJson;

  bool hasVersion = false;
  bool hasHosts = false;
  bool hasProvenance = false;
  bool hasSynthetic = false;
  bool hasStale = false;

  if (!cursor.consume('}')) {
    while (true) {
      std::array<char, 32> key{};
      if (!cursor.readString(key) || !cursor.consume(':')) {
        return ParseStatus::kMalformedJson;
      }

      if (std::strcmp(key.data(), "v") == 0) {
        double v = 0.0;
        if (!cursor.readNumber(v)) return ParseStatus::kMalformedJson;
        out.version = static_cast<int>(v);
        hasVersion = true;
      } else if (std::strcmp(key.data(), "provenance") == 0) {
        if (!cursor.readString(out.provenance)) return ParseStatus::kMalformedJson;
        hasProvenance = out.provenance[0] != '\0';
      } else if (std::strcmp(key.data(), "scenario") == 0) {
        if (!cursor.readString(out.scenario)) return ParseStatus::kMalformedJson;
      } else if (std::strcmp(key.data(), "ts") == 0) {
        if (!cursor.readString(out.timestamp)) return ParseStatus::kMalformedJson;
      } else if (std::strcmp(key.data(), "synthetic") == 0) {
        if (!cursor.readBool(out.synthetic)) return ParseStatus::kMalformedJson;
        hasSynthetic = true;
      } else if (std::strcmp(key.data(), "stale") == 0) {
        if (!cursor.readBool(out.stale)) return ParseStatus::kMalformedJson;
        hasStale = true;
      } else if (std::strcmp(key.data(), "hosts") == 0) {
        if (!cursor.consume('[')) return ParseStatus::kMalformedJson;
        hasHosts = true;
        if (!cursor.consume(']')) {
          while (true) {
            HostMetric host{};
            bool hasStatus = false;
            if (!parseHostObject(cursor, host, hasStatus)) {
              return ParseStatus::kMalformedJson;
            }
            if (!hasStatus || host.name[0] == '\0') {
              return ParseStatus::kInvalidSchema;
            }
            ++out.totalHostsSeen;
            if (out.hostCount < kMaxHosts) {
              out.hosts[out.hostCount++] = host;
            }
            if (cursor.consume(']')) break;
            if (!cursor.consume(',')) return ParseStatus::kMalformedJson;
          }
        }
      } else {
        if (!cursor.skipValue()) return ParseStatus::kMalformedJson;
      }

      if (cursor.consume('}')) break;
      if (!cursor.consume(',')) return ParseStatus::kMalformedJson;
    }
  }

  cursor.skipWhitespace();
  if (!cursor.atEnd()) return ParseStatus::kMalformedJson;
  if (!hasVersion || out.version != 1 || !hasHosts || !hasProvenance ||
      !hasSynthetic || !hasStale) {
    return ParseStatus::kInvalidSchema;
  }
  return ParseStatus::kOk;
}

const char* parseStatusLabel(ParseStatus status) {
  switch (status) {
    case ParseStatus::kOk: return "ok";
    case ParseStatus::kEmpty: return "empty";
    case ParseStatus::kTooLarge: return "too_large";
    case ParseStatus::kMalformedJson: return "malformed_json";
    case ParseStatus::kInvalidSchema: return "invalid_schema";
  }
  return "unknown";
}

}  // namespace miradita::eink
