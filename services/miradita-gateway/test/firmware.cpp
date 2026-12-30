// Feeds stdin to the real ESP32 parser and prints what the panel would draw first.
#include <cstdio>
#include <iostream>
#include <iterator>
#include <string>

#include "snapshot_parser.h"

int main() {
  const std::string json((std::istreambuf_iterator<char>(std::cin)), std::istreambuf_iterator<char>());
  miradita::eink::EinkSnapshot snapshot{};
  const auto status = miradita::eink::parseEinkSnapshot(json.data(), json.size(), snapshot);
  std::printf("%s %d %zu %s\n", miradita::eink::parseStatusLabel(status), snapshot.synthetic ? 1 : 0,
              snapshot.totalHostsSeen, snapshot.hosts[0].name.data());
  return 0;
}
