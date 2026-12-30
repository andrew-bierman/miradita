CC ?= gcc
CFLAGS_STRICT := -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Wshadow -Wconversion -Iinclude
SAN_FLAGS ?= -fsanitize=address,undefined
BUILD_DIR := build

CORE_SRCS := src/miradita_eink_snapshot.c src/miradita_eink_renderer.c src/miradita_eink_cycle.c
TEST_BIN := $(BUILD_DIR)/miradita_eink_tests
CLI_BIN := $(BUILD_DIR)/miradita_eink_cli

.PHONY: all test lint cli clean

all: test cli

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

lint: $(BUILD_DIR)
	$(CC) $(CFLAGS_STRICT) -fsyntax-only $(CORE_SRCS) src/host_cli.c test/test_eink_companion.c

$(TEST_BIN): $(CORE_SRCS) test/test_eink_companion.c | $(BUILD_DIR)
	$(CC) $(CFLAGS_STRICT) $(SAN_FLAGS) $(CORE_SRCS) test/test_eink_companion.c -o $(TEST_BIN)

$(CLI_BIN): $(CORE_SRCS) src/host_cli.c | $(BUILD_DIR)
	$(CC) $(CFLAGS_STRICT) $(CORE_SRCS) src/host_cli.c -o $(CLI_BIN)

test: $(TEST_BIN)
	$(TEST_BIN)

cli: $(CLI_BIN)

clean:
	rm -rf $(BUILD_DIR)
