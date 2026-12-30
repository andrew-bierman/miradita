#if defined(ARDUINO) || defined(ESP_PLATFORM)

#include <Arduino.h>
#include <HTTPClient.h>
#include <SPI.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <esp_sleep.h>
#include <string.h>

#include "miradita_eink_config.h"
#include "miradita_eink_cycle.h"

namespace {

static uint8_t g_fb_storage[MIRADITA_EINK_FB_BYTES(
    MIRADITA_EINK_DEFAULT_WIDTH,
    MIRADITA_EINK_DEFAULT_HEIGHT
)];

struct Esp32Context {
    const char *endpoint_url;
    const char *wifi_ssid;
    const char *wifi_pass;
    const char *bearer_token;
    const char *basic_user;
    const char *basic_pass;
};

static bool connect_wifi(const char *ssid, const char *pass, uint32_t timeout_ms) {
    if (ssid == nullptr || ssid[0] == '\0') {
        return false;
    }
    WiFi.mode(WIFI_STA);
    WiFi.setAutoReconnect(false);
    WiFi.begin(ssid, pass ? pass : "");

    uint32_t start = millis();
    while (WiFi.status() != WL_CONNECTED) {
        if ((millis() - start) >= timeout_ms) {
            return false;
        }
        delay(100);
    }
    return true;
}

static void build_snapshot_url(const char *base_url, char *out, size_t cap) {
    size_t blen = strlen(base_url);
    while (blen > 0U && base_url[blen - 1U] == '/') {
        blen--;
    }
    snprintf(out, cap, "%.*s%s", (int)blen, base_url, MIRADITA_EINK_SNAPSHOT_PATH);
}

static bool esp32_fetch_snapshot(
    void *raw_ctx,
    char *buf,
    size_t cap,
    miradita_eink_fetch_result_t *result
) {
    auto *ctx = static_cast<Esp32Context *>(raw_ctx);
    memset(result, 0, sizeof(*result));

    if (!connect_wifi(ctx->wifi_ssid, ctx->wifi_pass, MIRADITA_EINK_WIFI_TIMEOUT_MS)) {
        result->status = MIRADITA_FETCH_WIFI_FAILED;
        return false;
    }

    char url[256];
    build_snapshot_url(ctx->endpoint_url, url, sizeof(url));

    HTTPClient http;
    http.setTimeout(MIRADITA_EINK_HTTP_TIMEOUT_MS);
    http.setFollowRedirects(HTTPC_DISABLE_FOLLOW_REDIRECTS);

    WiFiClient plain_client;
    WiFiClientSecure secure_client;
    bool is_https = (strncmp(url, "https://", 8U) == 0);
    bool begun = false;
    if (is_https) {
        if (MIRADITA_EINK_ROOT_CA != nullptr) {
            secure_client.setCACert(MIRADITA_EINK_ROOT_CA);
        }
        begun = http.begin(secure_client, url);
    } else {
        begun = http.begin(plain_client, url);
    }

    if (!begun) {
        result->status = MIRADITA_FETCH_HTTP_ERROR;
        WiFi.disconnect(true);
        WiFi.mode(WIFI_OFF);
        return false;
    }

    http.addHeader("Accept", "application/json");
    if (ctx->bearer_token != nullptr && ctx->bearer_token[0] != '\0') {
        char auth_hdr[320];
        snprintf(auth_hdr, sizeof(auth_hdr), "Bearer %s", ctx->bearer_token);
        http.addHeader("Authorization", auth_hdr);
        memset(auth_hdr, 0, sizeof(auth_hdr));
    } else if (ctx->basic_user != nullptr && ctx->basic_user[0] != '\0') {
        char auth_hdr[384];
        if (miradita_eink_encode_basic_auth(ctx->basic_user, ctx->basic_pass ? ctx->basic_pass : "", auth_hdr, sizeof(auth_hdr))) {
            http.addHeader("Authorization", auth_hdr);
        }
        memset(auth_hdr, 0, sizeof(auth_hdr));
    }

    int code = http.GET();
    result->http_status = code;
    if (code <= 0) {
        result->status = (code == HTTPC_ERROR_READ_TIMEOUT) ? MIRADITA_FETCH_TIMEOUT : MIRADITA_FETCH_HTTP_ERROR;
        http.end();
        WiFi.disconnect(true);
        WiFi.mode(WIFI_OFF);
        return false;
    }

    if (code != 200) {
        result->status = MIRADITA_FETCH_HTTP_ERROR;
        http.end();
        WiFi.disconnect(true);
        WiFi.mode(WIFI_OFF);
        return false;
    }

    int content_len = http.getSize();
    if (content_len > (int)cap) {
        result->status = MIRADITA_FETCH_TOO_LARGE;
        http.end();
        WiFi.disconnect(true);
        WiFi.mode(WIFI_OFF);
        return false;
    }

    WiFiClient *stream = http.getStreamPtr();
    size_t total = 0U;
    uint32_t last_rx = millis();
    while (http.connected() && (content_len < 0 || (int)total < content_len)) {
        size_t avail = stream->available();
        if (avail > 0U) {
            if (total >= cap) {
                result->status = MIRADITA_FETCH_TOO_LARGE;
                http.end();
                WiFi.disconnect(true);
                WiFi.mode(WIFI_OFF);
                return false;
            }
            size_t to_read = avail;
            if (to_read > (cap - total)) {
                to_read = cap - total;
            }
            int n = stream->readBytes(buf + total, to_read);
            if (n > 0) {
                total += (size_t)n;
                last_rx = millis();
            }
        } else {
            if ((millis() - last_rx) >= MIRADITA_EINK_HTTP_TIMEOUT_MS) {
                result->status = MIRADITA_FETCH_TIMEOUT;
                http.end();
                WiFi.disconnect(true);
                WiFi.mode(WIFI_OFF);
                return false;
            }
            delay(5);
        }
    }

    http.end();
    WiFi.disconnect(true);
    WiFi.mode(WIFI_OFF);

    result->status = MIRADITA_FETCH_OK;
    result->body_len = total;
    return true;
}

/*
 * Board-specific SPI e-ink panel flush hook.
 * Replace or override for SSD1680 / UC8151 / GxEPD2 panels wired on SPI.
 * Framebuffer pixels are packed 1-bit monochrome (MSB-first, 1 = ink, 0 = white).
 */
__attribute__((weak)) bool miradita_board_flush_eink(const miradita_eink_fb_t *fb) {
    if (fb == nullptr || fb->pixels == nullptr) {
        return false;
    }
    Serial.printf(
        "[miradita-eink] framebuffer ready %ux%u (%u bytes, %u ink px)\n",
        (unsigned)fb->width,
        (unsigned)fb->height,
        (unsigned)fb->byte_len,
        (unsigned)miradita_fb_count_ink_pixels(fb)
    );
    return true;
}

static bool esp32_flush_display(void *ctx, const miradita_eink_fb_t *fb) {
    (void)ctx;
    return miradita_board_flush_eink(fb);
}

static void esp32_enter_deep_sleep(void *ctx, uint64_t sleep_us) {
    (void)ctx;
    Serial.printf("[miradita-eink] entering deep sleep for %llu s\n", (unsigned long long)(sleep_us / 1000000ULL));
    Serial.flush();
    esp_sleep_enable_timer_wakeup(sleep_us);
    esp_deep_sleep_start();
}

}  // namespace

void setup() {
    Serial.begin(115200);
    delay(50);

    miradita_eink_fb_t fb;
    if (!miradita_fb_init(&fb, g_fb_storage, sizeof(g_fb_storage), MIRADITA_EINK_DEFAULT_WIDTH, MIRADITA_EINK_DEFAULT_HEIGHT)) {
        esp_sleep_enable_timer_wakeup((uint64_t)MIRADITA_EINK_ERROR_RETRY_INTERVAL_S * 1000000ULL);
        esp_deep_sleep_start();
        return;
    }

    Esp32Context ctx = {
        MIRADITA_EINK_ENDPOINT_URL,
        MIRADITA_EINK_WIFI_SSID,
        MIRADITA_EINK_WIFI_PASS,
        MIRADITA_EINK_BEARER_TOKEN,
        MIRADITA_EINK_BASIC_USER,
        MIRADITA_EINK_BASIC_PASS,
    };

    miradita_eink_hal_t hal = {
        &ctx,
        esp32_fetch_snapshot,
        esp32_flush_display,
        esp32_enter_deep_sleep,
    };

    miradita_eink_cycle_config_t cfg = miradita_eink_default_cycle_config();
    miradita_eink_cycle_report_t report;
    (void)miradita_eink_run_cycle(&cfg, &fb, &hal, &report);
}

void loop() {
    /* Unreachable after esp_deep_sleep_start(). */
}

#endif /* ARDUINO || ESP_PLATFORM */
