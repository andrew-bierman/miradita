#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "miradita_eink_cycle.h"
#include "miradita_eink_renderer.h"
#include "miradita_eink_snapshot.h"

static void test_parse_healthy_synthetic_snapshot(void) {
    const char *json =
        "{\"v\":1,\"provenance\":\"synthetic\",\"synthetic\":true,\"state\":\"fresh\","
        "\"ts\":\"2026-10-16T18:00:00.000Z\",\"updated\":\"2026-10-16T18:00:00.000Z\","
        "\"age_s\":0,\"stale_after_s\":180,\"hosts\":["
        "{\"id\":\"synthetichost001\",\"name\":\"DEMO Server\",\"status\":\"up\",\"cpu\":25.4,\"mem\":41.2,\"disk\":37.1,\"temp\":48.4},"
        "{\"id\":\"synthetichost002\",\"name\":\"DEMO Workstation\",\"status\":\"up\",\"cpu\":34.16,\"mem\":48.6,\"disk\":54.7,\"temp\":50.5}"
        "]}";

    miradita_eink_snapshot_t snap;
    assert(miradita_eink_parse_snapshot(json, strlen(json), &snap) == MIRADITA_PARSE_OK);
    assert(snap.version == 1);
    assert(snap.provenance == MIRADITA_PROVENANCE_SYNTHETIC);
    assert(snap.synthetic == true);
    assert(snap.state == MIRADITA_STATE_FRESH);
    assert(!miradita_eink_snapshot_is_stale(&snap));
    assert(strcmp(snap.ts, "2026-10-16T18:00:00.000Z") == 0);
    assert(snap.has_updated == true);
    assert(snap.has_age == true);
    assert(snap.age_s == 0);
    assert(snap.stale_after_s == 180);
    assert(snap.host_count == 2U);

    assert(strcmp(snap.hosts[0].id, "synthetichost001") == 0);
    assert(strcmp(snap.hosts[0].name, "DEMO Server") == 0);
    assert(snap.hosts[0].status == MIRADITA_HOST_UP);
    assert(snap.hosts[0].has_cpu && snap.hosts[0].cpu_x10 == 254);
    assert(snap.hosts[0].has_mem && snap.hosts[0].mem_x10 == 412);
    assert(snap.hosts[0].has_disk && snap.hosts[0].disk_x10 == 371);
    assert(snap.hosts[0].has_temp && snap.hosts[0].temp_x10 == 484);

    /* Rounding check on 34.16 -> 342 tenths. */
    assert(snap.hosts[1].cpu_x10 == 342);
    assert(strcmp(miradita_eink_provenance_badge(snap.provenance), "SYN") == 0);
}

static void test_parse_live_down_null_escaped_and_unknown_fields(void) {
    const char *json =
        "{\"v\":1,\"provenance\":\"live\",\"synthetic\":false,\"state\":\"fresh\","
        "\"extra\":{\"nested\":[1,2,true,null,\"ok\"]},"
        "\"ts\":\"2026-10-16T18:05:00Z\",\"updated\":\"2026-10-16T18:01:00Z\","
        "\"age_s\":240,\"stale_after_s\":180,\"hosts\":["
        "{\"id\":\"h1\",\"name\":\"Rack \\\"A\\\"\\u0020Box\",\"status\":\"down\",\"cpu\":105.9,\"mem\":null,\"disk\":-3.2,\"temp\":-12.36,\"ignored\":42}"
        "]}";

    miradita_eink_snapshot_t snap;
    assert(miradita_eink_parse_snapshot(json, strlen(json), &snap) == MIRADITA_PARSE_OK);
    assert(snap.provenance == MIRADITA_PROVENANCE_LIVE);
    assert(snap.synthetic == false);
    assert(strcmp(miradita_eink_provenance_badge(snap.provenance), "LIVE") == 0);
    /* Age 240 > stale_after_s 180 marks snapshot stale even when state says fresh. */
    assert(miradita_eink_snapshot_is_stale(&snap));
    assert(snap.host_count == 1U);
    assert(strcmp(snap.hosts[0].name, "Rack \"A\" Box") == 0);
    assert(snap.hosts[0].status == MIRADITA_HOST_DOWN);
    assert(snap.hosts[0].has_cpu && snap.hosts[0].cpu_x10 == 1000);
    assert(!snap.hosts[0].has_mem && snap.hosts[0].mem_x10 == MIRADITA_METRIC_NA);
    assert(snap.hosts[0].has_disk && snap.hosts[0].disk_x10 == 0);
    assert(snap.hosts[0].has_temp && snap.hosts[0].temp_x10 == -124);
}

static void test_parse_empty_and_stale_and_error_cases(void) {
    miradita_eink_snapshot_t snap;

    const char *empty_json =
        "{\"v\":1,\"provenance\":\"synthetic\",\"synthetic\":true,\"state\":\"empty\","
        "\"ts\":\"2026-10-16T18:00:00.000Z\",\"updated\":null,\"age_s\":null,\"stale_after_s\":180,\"hosts\":[]}";
    assert(miradita_eink_parse_snapshot(empty_json, strlen(empty_json), &snap) == MIRADITA_PARSE_OK);
    assert(snap.state == MIRADITA_STATE_EMPTY);
    assert(snap.host_count == 0U);
    assert(!snap.has_updated);
    assert(!snap.has_age);
    assert(!miradita_eink_snapshot_is_stale(&snap));

    assert(miradita_eink_parse_snapshot("", 0U, &snap) == MIRADITA_PARSE_ERR_EMPTY);
    assert(miradita_eink_parse_snapshot(NULL, 10U, &snap) == MIRADITA_PARSE_ERR_EMPTY);

    char oversized[MIRADITA_EINK_MAX_JSON_BYTES + 16U];
    memset(oversized, ' ', sizeof(oversized));
    assert(miradita_eink_parse_snapshot(oversized, MIRADITA_EINK_MAX_JSON_BYTES + 1U, &snap) == MIRADITA_PARSE_ERR_TOO_LARGE);

    const char *bad_syntax[] = {
        "[1,2,3]",
        "{\"hosts\":[]",
        "{\"hosts\":[]} trailing",
        "{\"hosts\":[{\"cpu\":01}]}",
        "{\"hosts\":[{\"name\":\"unterminated",
        "{\"a\":{\"b\":{\"c\":{\"d\":{\"e\":{\"f\":{\"g\":{\"h\":{\"i\":1}}}}}}}}}",
    };
    for (size_t i = 0U; i < sizeof(bad_syntax) / sizeof(bad_syntax[0]); i++) {
        assert(miradita_eink_parse_snapshot(bad_syntax[i], strlen(bad_syntax[i]), &snap) == MIRADITA_PARSE_ERR_SYNTAX);
    }

    const char *missing_hosts = "{\"v\":1,\"provenance\":\"synthetic\"}";
    assert(miradita_eink_parse_snapshot(missing_hosts, strlen(missing_hosts), &snap) == MIRADITA_PARSE_ERR_SCHEMA);
}

static void test_layout_formatting_and_framebuffer_render(void) {
    const char *fresh_json =
        "{\"v\":1,\"provenance\":\"synthetic\",\"synthetic\":true,\"state\":\"fresh\","
        "\"ts\":\"2026-10-16T18:00:00.000Z\",\"updated\":\"2026-10-16T18:00:00.000Z\","
        "\"age_s\":0,\"stale_after_s\":180,\"hosts\":["
        "{\"id\":\"h1\",\"name\":\"DEMO Server\",\"status\":\"up\",\"cpu\":25.4,\"mem\":41.2,\"disk\":37.1,\"temp\":48.4},"
        "{\"id\":\"h2\",\"name\":\"DEMO Backup\",\"status\":\"down\",\"cpu\":null,\"mem\":null,\"disk\":80.0,\"temp\":null}"
        "]}";

    miradita_eink_snapshot_t snap;
    assert(miradita_eink_parse_snapshot(fresh_json, strlen(fresh_json), &snap) == MIRADITA_PARSE_OK);

    char header[64];
    (void)miradita_eink_format_header(&snap, header, sizeof(header));
    assert(strcmp(header, "MIRADITA [SYN] 1/2 UP") == 0);

    char line0[96], line1[96];
    (void)miradita_eink_format_host_line(&snap.hosts[0], line0, sizeof(line0));
    (void)miradita_eink_format_host_line(&snap.hosts[1], line1, sizeof(line1));
    assert(strcmp(line0, "UP DEMO Server C:25% M:41% D:37% 48C") == 0);
    assert(strcmp(line1, "DN DEMO Backup C:-- M:-- D:80% --") == 0);

    char age_buf[16];
    (void)miradita_eink_format_age(45, true, age_buf, sizeof(age_buf));
    assert(strcmp(age_buf, "45S") == 0);
    (void)miradita_eink_format_age(900, true, age_buf, sizeof(age_buf));
    assert(strcmp(age_buf, "15M") == 0);
    (void)miradita_eink_format_age(7200, true, age_buf, sizeof(age_buf));
    assert(strcmp(age_buf, "2H") == 0);
    (void)miradita_eink_format_age(0, false, age_buf, sizeof(age_buf));
    assert(strcmp(age_buf, "--") == 0);

    /* 296x128 framebuffer init, out-of-bounds safety, and fresh vs stale vs empty rendering. */
    uint8_t buf_small[MIRADITA_EINK_FB_BYTES(296, 128)];
    uint8_t buf_stale[MIRADITA_EINK_FB_BYTES(296, 128)];
    miradita_eink_fb_t fb_fresh, fb_stale;
    assert(!miradita_fb_init(&fb_fresh, buf_small, 16U, 296U, 128U));
    assert(miradita_fb_init(&fb_fresh, buf_small, sizeof(buf_small), 296U, 128U));
    assert(miradita_fb_init(&fb_stale, buf_stale, sizeof(buf_stale), 296U, 128U));

    miradita_fb_set_pixel(&fb_fresh, -1, -1, true);
    miradita_fb_set_pixel(&fb_fresh, 999, 999, true);
    assert(!miradita_fb_get_pixel(&fb_fresh, -1, 0));

    miradita_eink_render_snapshot(&fb_fresh, &snap, 300U);
    size_t fresh_ink = miradita_fb_count_ink_pixels(&fb_fresh);
    assert(fresh_ink > 2000U && fresh_ink < (296U * 128U));

    snap.state = MIRADITA_STATE_STALE;
    snap.age_s = 900;
    (void)miradita_eink_format_header(&snap, header, sizeof(header));
    assert(strcmp(header, "MIRADITA [SYN] STALE 15M") == 0);
    miradita_eink_render_snapshot(&fb_stale, &snap, 300U);
    assert(memcmp(fb_fresh.pixels, fb_stale.pixels, fb_fresh.byte_len) != 0);

    /* 400x300 large e-ink geometry + error screen. */
    uint8_t buf_large[MIRADITA_EINK_FB_BYTES(400, 300)];
    miradita_eink_fb_t fb_large;
    assert(miradita_fb_init(&fb_large, buf_large, sizeof(buf_large), 400U, 300U));
    miradita_eink_render_snapshot(&fb_large, &snap, 120U);
    assert(miradita_fb_count_ink_pixels(&fb_large) > 4000U);

    miradita_eink_render_error(&fb_large, "AUTH 401", "CHECK BEARER OR BASIC TOKEN", 900U);
    assert(miradita_fb_count_ink_pixels(&fb_large) > 3000U);
}

typedef struct {
    miradita_eink_fetch_status_t status;
    int32_t http_status;
    const char *body;
    bool flush_called;
    uint64_t sleep_us;
} mock_hal_ctx_t;

static bool mock_fetch(void *raw_ctx, char *buf, size_t cap, miradita_eink_fetch_result_t *res) {
    mock_hal_ctx_t *ctx = (mock_hal_ctx_t *)raw_ctx;
    res->status = ctx->status;
    res->http_status = ctx->http_status;
    res->body_len = 0U;
    if (ctx->status != MIRADITA_FETCH_OK) {
        return false;
    }
    if (ctx->body != NULL) {
        size_t n = strlen(ctx->body);
        if (n > cap) {
            res->status = MIRADITA_FETCH_TOO_LARGE;
            return false;
        }
        memcpy(buf, ctx->body, n);
        res->body_len = n;
    }
    return true;
}

static bool mock_flush(void *raw_ctx, const miradita_eink_fb_t *fb) {
    mock_hal_ctx_t *ctx = (mock_hal_ctx_t *)raw_ctx;
    assert(miradita_fb_count_ink_pixels(fb) > 1000U);
    ctx->flush_called = true;
    return true;
}

static void mock_sleep(void *raw_ctx, uint64_t sleep_us) {
    mock_hal_ctx_t *ctx = (mock_hal_ctx_t *)raw_ctx;
    ctx->sleep_us = sleep_us;
}

static void test_basic_auth_and_deep_sleep_cycle(void) {
    assert(miradita_eink_clamp_poll_interval(5U) == MIRADITA_EINK_MIN_POLL_INTERVAL_S);
    assert(miradita_eink_clamp_poll_interval(300U) == 300U);
    assert(miradita_eink_clamp_poll_interval(99999U) == MIRADITA_EINK_MAX_POLL_INTERVAL_S);

    char auth[128];
    assert(miradita_eink_encode_basic_auth("Aladdin", "open sesame", auth, sizeof(auth)));
    assert(strcmp(auth, "Basic QWxhZGRpbjpvcGVuIHNlc2FtZQ==") == 0);
    assert(!miradita_eink_encode_basic_auth("Aladdin", "open sesame", auth, 12U));
    assert(!miradita_eink_encode_basic_auth("", "pass", auth, sizeof(auth)));

    uint8_t storage[MIRADITA_EINK_FB_BYTES(296, 128)];
    miradita_eink_fb_t fb;
    assert(miradita_fb_init(&fb, storage, sizeof(storage), 296U, 128U));

    miradita_eink_cycle_config_t cfg = { .poll_interval_s = 180U, .error_retry_s = 45U, .auth_retry_s = 600U };

    /* 1. Healthy fresh wake -> poll -> render -> sleep cycle. */
    mock_hal_ctx_t ctx = {
        .status = MIRADITA_FETCH_OK,
        .http_status = 200,
        .body = "{\"v\":1,\"provenance\":\"synthetic\",\"synthetic\":true,\"state\":\"fresh\",\"ts\":\"2026-10-16T18:00:00Z\",\"updated\":\"2026-10-16T18:00:00Z\",\"age_s\":0,\"stale_after_s\":180,\"hosts\":[{\"id\":\"h1\",\"name\":\"DEMO Server\",\"status\":\"up\",\"cpu\":22.0,\"mem\":40.0,\"disk\":35.0,\"temp\":47.0}]}",
        .flush_called = false,
        .sleep_us = 0ULL,
    };
    miradita_eink_hal_t hal = { .ctx = &ctx, .fetch_snapshot = mock_fetch, .flush_display = mock_flush, .enter_deep_sleep = mock_sleep };
    miradita_eink_cycle_report_t rep;

    assert(miradita_eink_run_cycle(&cfg, &fb, &hal, &rep));
    assert(rep.outcome == MIRADITA_OUTCOME_FRESH);
    assert(rep.display_flushed && ctx.flush_called);
    assert(rep.slept && ctx.sleep_us == 180ULL * 1000000ULL);

    /* 2. Stale snapshot -> still renders with stale banner and sleeps normal poll interval. */
    ctx.flush_called = false;
    ctx.sleep_us = 0ULL;
    ctx.body = "{\"v\":1,\"provenance\":\"synthetic\",\"synthetic\":true,\"state\":\"stale\",\"ts\":\"2026-10-16T18:15:00Z\",\"updated\":\"2026-10-16T18:00:00Z\",\"age_s\":900,\"stale_after_s\":180,\"hosts\":[{\"id\":\"h1\",\"name\":\"DEMO Server\",\"status\":\"up\",\"cpu\":22.0,\"mem\":40.0,\"disk\":35.0,\"temp\":47.0}]}";
    assert(miradita_eink_run_cycle(&cfg, &fb, &hal, &rep));
    assert(rep.outcome == MIRADITA_OUTCOME_STALE);
    assert(ctx.flush_called && ctx.sleep_us == 180ULL * 1000000ULL);

    /* 3. HTTP 401 auth failure -> renders AUTH 401 and backs off to auth_retry_s. */
    ctx.status = MIRADITA_FETCH_HTTP_ERROR;
    ctx.http_status = 401;
    ctx.flush_called = false;
    ctx.sleep_us = 0ULL;
    assert(miradita_eink_run_cycle(&cfg, &fb, &hal, &rep));
    assert(rep.outcome == MIRADITA_OUTCOME_AUTH_ERROR);
    assert(ctx.flush_called && ctx.sleep_us == 600ULL * 1000000ULL);

    /* 4. HTTP 503 offline -> renders OFFLINE 503 and backs off to error_retry_s. */
    ctx.status = MIRADITA_FETCH_HTTP_ERROR;
    ctx.http_status = 503;
    ctx.flush_called = false;
    ctx.sleep_us = 0ULL;
    assert(miradita_eink_run_cycle(&cfg, &fb, &hal, &rep));
    assert(rep.outcome == MIRADITA_OUTCOME_OFFLINE);
    assert(ctx.flush_called && ctx.sleep_us == 45ULL * 1000000ULL);

    /* 5. Wi-Fi error -> renders WIFI ERR and sleeps error_retry_s. */
    ctx.status = MIRADITA_FETCH_WIFI_FAILED;
    ctx.http_status = 0;
    ctx.flush_called = false;
    ctx.sleep_us = 0ULL;
    assert(miradita_eink_run_cycle(&cfg, &fb, &hal, &rep));
    assert(rep.outcome == MIRADITA_OUTCOME_NETWORK_ERROR);
    assert(ctx.flush_called && ctx.sleep_us == 45ULL * 1000000ULL);

    /* 6. Malformed 200 payload -> renders PARSE ERR and sleeps error_retry_s. */
    ctx.status = MIRADITA_FETCH_OK;
    ctx.http_status = 200;
    ctx.body = "{\"broken\":";
    ctx.flush_called = false;
    ctx.sleep_us = 0ULL;
    assert(miradita_eink_run_cycle(&cfg, &fb, &hal, &rep));
    assert(rep.outcome == MIRADITA_OUTCOME_PARSE_ERROR);
    assert(rep.parse_error == MIRADITA_PARSE_ERR_SYNTAX);
    assert(ctx.flush_called && ctx.sleep_us == 45ULL * 1000000ULL);
}

int main(void) {
    test_parse_healthy_synthetic_snapshot();
    test_parse_live_down_null_escaped_and_unknown_fields();
    test_parse_empty_and_stale_and_error_cases();
    test_layout_formatting_and_framebuffer_render();
    test_basic_auth_and_deep_sleep_cycle();
    printf("ALL_ESP32_EINK_UNIT_TESTS_PASS\n");
    return 0;
}
