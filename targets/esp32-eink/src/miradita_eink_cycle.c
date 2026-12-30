#include "miradita_eink_cycle.h"

#include <stdio.h>
#include <string.h>

uint32_t miradita_eink_clamp_poll_interval(uint32_t seconds) {
    if (seconds < MIRADITA_EINK_MIN_POLL_INTERVAL_S) {
        return MIRADITA_EINK_MIN_POLL_INTERVAL_S;
    }
    if (seconds > MIRADITA_EINK_MAX_POLL_INTERVAL_S) {
        return MIRADITA_EINK_MAX_POLL_INTERVAL_S;
    }
    return seconds;
}

bool miradita_eink_encode_basic_auth(const char *user, const char *pass, char *out, size_t out_cap) {
    static const char B64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    if (user == NULL || pass == NULL || out == NULL || out_cap < 11U) {
        return false;
    }
    size_t ulen = strlen(user);
    size_t plen = strlen(pass);
    if (ulen == 0U || ulen > 128U || plen > 128U) {
        return false;
    }
    size_t raw_len = ulen + 1U + plen;
    size_t b64_len = ((raw_len + 2U) / 3U) * 4U;
    if (6U + b64_len + 1U > out_cap) {
        return false;
    }

    uint8_t raw[258];
    memcpy(raw, user, ulen);
    raw[ulen] = (uint8_t)':';
    memcpy(raw + ulen + 1U, pass, plen);

    memcpy(out, "Basic ", 6U);
    size_t dst = 6U;
    for (size_t i = 0U; i < raw_len; i += 3U) {
        uint32_t v = ((uint32_t)raw[i]) << 16U;
        bool has1 = (i + 1U) < raw_len;
        bool has2 = (i + 2U) < raw_len;
        if (has1) v |= ((uint32_t)raw[i + 1U]) << 8U;
        if (has2) v |= (uint32_t)raw[i + 2U];

        out[dst++] = B64[(v >> 18U) & 0x3FU];
        out[dst++] = B64[(v >> 12U) & 0x3FU];
        out[dst++] = has1 ? B64[(v >> 6U) & 0x3FU] : '=';
        out[dst++] = has2 ? B64[v & 0x3FU] : '=';
    }
    out[dst] = '\0';
    memset(raw, 0, sizeof(raw));
    return true;
}

miradita_eink_cycle_config_t miradita_eink_default_cycle_config(void) {
    miradita_eink_cycle_config_t cfg;
    cfg.poll_interval_s = MIRADITA_EINK_DEFAULT_POLL_INTERVAL_S;
    cfg.error_retry_s = MIRADITA_EINK_ERROR_RETRY_INTERVAL_S;
    cfg.auth_retry_s = MIRADITA_EINK_AUTH_RETRY_INTERVAL_S;
    return cfg;
}

bool miradita_eink_run_cycle(
    const miradita_eink_cycle_config_t *config,
    miradita_eink_fb_t *fb,
    const miradita_eink_hal_t *hal,
    miradita_eink_cycle_report_t *report
) {
    if (fb == NULL || fb->pixels == NULL || hal == NULL || hal->fetch_snapshot == NULL) {
        return false;
    }

    miradita_eink_cycle_config_t cfg = (config != NULL) ? *config : miradita_eink_default_cycle_config();
    uint32_t poll_s = miradita_eink_clamp_poll_interval(cfg.poll_interval_s);
    uint32_t err_s = miradita_eink_clamp_poll_interval(cfg.error_retry_s);
    uint32_t auth_s = miradita_eink_clamp_poll_interval(cfg.auth_retry_s);

    miradita_eink_cycle_report_t local_report;
    memset(&local_report, 0, sizeof(local_report));
    local_report.next_sleep_s = poll_s;

    char body[MIRADITA_EINK_MAX_JSON_BYTES + 1U];
    memset(body, 0, sizeof(body));
    miradita_eink_fetch_result_t fetch_res;
    memset(&fetch_res, 0, sizeof(fetch_res));

    bool fetched = hal->fetch_snapshot(hal->ctx, body, MIRADITA_EINK_MAX_JSON_BYTES, &fetch_res);
    local_report.http_status = fetch_res.http_status;

    if (!fetched || fetch_res.status != MIRADITA_FETCH_OK) {
        if (fetch_res.status == MIRADITA_FETCH_WIFI_FAILED) {
            local_report.outcome = MIRADITA_OUTCOME_NETWORK_ERROR;
            local_report.next_sleep_s = err_s;
            miradita_eink_render_error(fb, "WIFI ERR", "UNABLE TO JOIN WIFI", err_s);
        } else if (fetch_res.status == MIRADITA_FETCH_TIMEOUT) {
            local_report.outcome = MIRADITA_OUTCOME_NETWORK_ERROR;
            local_report.next_sleep_s = err_s;
            miradita_eink_render_error(fb, "TIMEOUT", "ENDPOINT DID NOT RESPOND", err_s);
        } else if (fetch_res.status == MIRADITA_FETCH_TOO_LARGE) {
            local_report.outcome = MIRADITA_OUTCOME_PARSE_ERROR;
            local_report.next_sleep_s = err_s;
            miradita_eink_render_error(fb, "BODY >2K", "PAYLOAD EXCEEDED 2 KIB LIMIT", err_s);
        } else if (fetch_res.http_status == 401 || fetch_res.http_status == 403) {
            local_report.outcome = MIRADITA_OUTCOME_AUTH_ERROR;
            local_report.next_sleep_s = auth_s;
            char code[20];
            (void)snprintf(code, sizeof(code), "AUTH %d", (int)fetch_res.http_status);
            miradita_eink_render_error(fb, code, "CHECK BEARER OR BASIC TOKEN", auth_s);
        } else if (fetch_res.http_status == 429) {
            local_report.outcome = MIRADITA_OUTCOME_NETWORK_ERROR;
            local_report.next_sleep_s = err_s;
            miradita_eink_render_error(fb, "RATE 429", "RATE LIMIT REACHED", err_s);
        } else if (fetch_res.http_status >= 500) {
            local_report.outcome = MIRADITA_OUTCOME_OFFLINE;
            local_report.next_sleep_s = err_s;
            char code[20];
            (void)snprintf(code, sizeof(code), "OFFLINE %d", (int)fetch_res.http_status);
            miradita_eink_render_error(fb, code, "UPSTREAM SERVICE UNAVAILABLE", err_s);
        } else {
            local_report.outcome = MIRADITA_OUTCOME_NETWORK_ERROR;
            local_report.next_sleep_s = err_s;
            char code[24];
            if (fetch_res.http_status > 0) {
                (void)snprintf(code, sizeof(code), "HTTP %d", (int)fetch_res.http_status);
            } else {
                (void)snprintf(code, sizeof(code), "NET ERR");
            }
            miradita_eink_render_error(fb, code, "SNAPSHOT REQUEST FAILED", err_s);
        }
    } else if (fetch_res.http_status != 200) {
        if (fetch_res.http_status == 401 || fetch_res.http_status == 403) {
            local_report.outcome = MIRADITA_OUTCOME_AUTH_ERROR;
            local_report.next_sleep_s = auth_s;
            char code[20];
            (void)snprintf(code, sizeof(code), "AUTH %d", (int)fetch_res.http_status);
            miradita_eink_render_error(fb, code, "CHECK BEARER OR BASIC TOKEN", auth_s);
        } else if (fetch_res.http_status >= 500) {
            local_report.outcome = MIRADITA_OUTCOME_OFFLINE;
            local_report.next_sleep_s = err_s;
            char code[20];
            (void)snprintf(code, sizeof(code), "OFFLINE %d", (int)fetch_res.http_status);
            miradita_eink_render_error(fb, code, "UPSTREAM SERVICE UNAVAILABLE", err_s);
        } else {
            local_report.outcome = MIRADITA_OUTCOME_NETWORK_ERROR;
            local_report.next_sleep_s = err_s;
            char code[24];
            (void)snprintf(code, sizeof(code), "HTTP %d", (int)fetch_res.http_status);
            miradita_eink_render_error(fb, code, "UNEXPECTED HTTP RESPONSE", err_s);
        }
    } else {
        size_t body_len = fetch_res.body_len;
        if (body_len > MIRADITA_EINK_MAX_JSON_BYTES) {
            local_report.parse_error = MIRADITA_PARSE_ERR_TOO_LARGE;
            local_report.outcome = MIRADITA_OUTCOME_PARSE_ERROR;
            local_report.next_sleep_s = err_s;
            miradita_eink_render_error(fb, "BODY >2K", "PAYLOAD EXCEEDED 2 KIB LIMIT", err_s);
        } else {
            body[body_len] = '\0';
            miradita_parse_error_t perr = miradita_eink_parse_snapshot(body, body_len, &local_report.snapshot);
            local_report.parse_error = perr;
            if (perr != MIRADITA_PARSE_OK) {
                local_report.outcome = MIRADITA_OUTCOME_PARSE_ERROR;
                local_report.next_sleep_s = err_s;
                miradita_eink_render_error(fb, "PARSE ERR", miradita_eink_parse_error_str(perr), err_s);
            } else {
                if (local_report.snapshot.state == MIRADITA_STATE_EMPTY || local_report.snapshot.host_count == 0U) {
                    local_report.outcome = MIRADITA_OUTCOME_EMPTY;
                } else if (miradita_eink_snapshot_is_stale(&local_report.snapshot)) {
                    local_report.outcome = MIRADITA_OUTCOME_STALE;
                } else {
                    local_report.outcome = MIRADITA_OUTCOME_FRESH;
                }
                local_report.next_sleep_s = poll_s;
                miradita_eink_render_snapshot(fb, &local_report.snapshot, poll_s);
            }
        }
    }

    if (hal->flush_display != NULL) {
        local_report.display_flushed = hal->flush_display(hal->ctx, fb);
    }
    if (hal->enter_deep_sleep != NULL) {
        hal->enter_deep_sleep(hal->ctx, (uint64_t)local_report.next_sleep_s * 1000000ULL);
        local_report.slept = true;
    }

    if (report != NULL) {
        *report = local_report;
    }
    return true;
}
