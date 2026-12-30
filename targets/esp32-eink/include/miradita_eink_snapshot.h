#ifndef MIRADITA_EINK_SNAPSHOT_H
#define MIRADITA_EINK_SNAPSHOT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "miradita_eink_config.h"

#ifdef __cplusplus
extern "C" {
#endif

#define MIRADITA_METRIC_NA ((int16_t)-32768)

typedef enum {
    MIRADITA_PROVENANCE_UNKNOWN = 0,
    MIRADITA_PROVENANCE_SYNTHETIC = 1,
    MIRADITA_PROVENANCE_LIVE = 2
} miradita_provenance_t;

typedef enum {
    MIRADITA_STATE_UNKNOWN = 0,
    MIRADITA_STATE_FRESH = 1,
    MIRADITA_STATE_STALE = 2,
    MIRADITA_STATE_EMPTY = 3
} miradita_snapshot_state_t;

typedef enum {
    MIRADITA_HOST_UNKNOWN = 0,
    MIRADITA_HOST_UP = 1,
    MIRADITA_HOST_DOWN = 2
} miradita_host_status_t;

typedef enum {
    MIRADITA_PARSE_OK = 0,
    MIRADITA_PARSE_ERR_EMPTY = 1,
    MIRADITA_PARSE_ERR_TOO_LARGE = 2,
    MIRADITA_PARSE_ERR_SYNTAX = 3,
    MIRADITA_PARSE_ERR_SCHEMA = 4
} miradita_parse_error_t;

typedef struct {
    char id[MIRADITA_EINK_HOST_ID_CAP + 1U];
    char name[MIRADITA_EINK_HOST_NAME_CAP + 1U];
    miradita_host_status_t status;
    /* Fixed-point tenths (e.g. 254 => 25.4%, 484 => 48.4 C). */
    int16_t cpu_x10;
    int16_t mem_x10;
    int16_t disk_x10;
    int16_t temp_x10;
    bool has_cpu;
    bool has_mem;
    bool has_disk;
    bool has_temp;
} miradita_eink_host_t;

typedef struct {
    int32_t version;
    miradita_provenance_t provenance;
    bool synthetic;
    miradita_snapshot_state_t state;
    char ts[MIRADITA_EINK_TIMESTAMP_CAP + 1U];
    char updated[MIRADITA_EINK_TIMESTAMP_CAP + 1U];
    bool has_updated;
    int32_t age_s;
    bool has_age;
    int32_t stale_after_s;
    bool truncated;
    size_t host_count;
    miradita_eink_host_t hosts[MIRADITA_EINK_MAX_HOSTS];
} miradita_eink_snapshot_t;

miradita_parse_error_t miradita_eink_parse_snapshot(
    const char *json,
    size_t len,
    miradita_eink_snapshot_t *out
);

bool miradita_eink_snapshot_is_stale(const miradita_eink_snapshot_t *snap);
const char *miradita_eink_provenance_badge(miradita_provenance_t prov);
const char *miradita_eink_parse_error_str(miradita_parse_error_t err);

#ifdef __cplusplus
}
#endif

#endif /* MIRADITA_EINK_SNAPSHOT_H */
