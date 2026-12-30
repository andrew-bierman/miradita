#ifndef MIRADITA_EINK_CYCLE_H
#define MIRADITA_EINK_CYCLE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "miradita_eink_renderer.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    MIRADITA_FETCH_OK = 0,
    MIRADITA_FETCH_WIFI_FAILED = 1,
    MIRADITA_FETCH_TIMEOUT = 2,
    MIRADITA_FETCH_HTTP_ERROR = 3,
    MIRADITA_FETCH_TOO_LARGE = 4
} miradita_eink_fetch_status_t;

typedef struct {
    miradita_eink_fetch_status_t status;
    int32_t http_status;
    size_t body_len;
} miradita_eink_fetch_result_t;

typedef enum {
    MIRADITA_OUTCOME_FRESH = 0,
    MIRADITA_OUTCOME_STALE = 1,
    MIRADITA_OUTCOME_EMPTY = 2,
    MIRADITA_OUTCOME_AUTH_ERROR = 3,
    MIRADITA_OUTCOME_OFFLINE = 4,
    MIRADITA_OUTCOME_NETWORK_ERROR = 5,
    MIRADITA_OUTCOME_PARSE_ERROR = 6
} miradita_eink_cycle_outcome_t;

typedef struct {
    uint32_t poll_interval_s;
    uint32_t error_retry_s;
    uint32_t auth_retry_s;
} miradita_eink_cycle_config_t;

typedef struct {
    void *ctx;
    bool (*fetch_snapshot)(void *ctx, char *buf, size_t cap, miradita_eink_fetch_result_t *result);
    bool (*flush_display)(void *ctx, const miradita_eink_fb_t *fb);
    void (*enter_deep_sleep)(void *ctx, uint64_t sleep_us);
} miradita_eink_hal_t;

typedef struct {
    miradita_eink_cycle_outcome_t outcome;
    int32_t http_status;
    miradita_parse_error_t parse_error;
    uint32_t next_sleep_s;
    bool display_flushed;
    bool slept;
    miradita_eink_snapshot_t snapshot;
} miradita_eink_cycle_report_t;

uint32_t miradita_eink_clamp_poll_interval(uint32_t seconds);
bool miradita_eink_encode_basic_auth(const char *user, const char *pass, char *out, size_t out_cap);

miradita_eink_cycle_config_t miradita_eink_default_cycle_config(void);
bool miradita_eink_run_cycle(
    const miradita_eink_cycle_config_t *config,
    miradita_eink_fb_t *fb,
    const miradita_eink_hal_t *hal,
    miradita_eink_cycle_report_t *report
);

#ifdef __cplusplus
}
#endif

#endif /* MIRADITA_EINK_CYCLE_H */
