#include "miradita_eink_renderer.h"

#include <ctype.h>
#include <stdio.h>
#include <string.h>

/* Compact 5x7 ASCII bitmap font for 0x20..0x5F (lowercase folds cleanly to uppercase). */
static const uint8_t FONT_5X7[64][5] = {
    {0x00,0x00,0x00,0x00,0x00}, /* ' ' */
    {0x00,0x00,0x5F,0x00,0x00}, /* '!' */
    {0x00,0x07,0x00,0x07,0x00}, /* '"' */
    {0x14,0x7F,0x14,0x7F,0x14}, /* '#' */
    {0x24,0x2A,0x7F,0x2A,0x12}, /* '$' */
    {0x23,0x13,0x08,0x64,0x62}, /* '%' */
    {0x36,0x49,0x55,0x22,0x50}, /* '&' */
    {0x00,0x05,0x03,0x00,0x00}, /* '\'' */
    {0x00,0x1C,0x22,0x41,0x00}, /* '(' */
    {0x00,0x41,0x22,0x1C,0x00}, /* ')' */
    {0x14,0x08,0x3E,0x08,0x14}, /* '*' */
    {0x08,0x08,0x3E,0x08,0x08}, /* '+' */
    {0x00,0x50,0x30,0x00,0x00}, /* ',' */
    {0x08,0x08,0x08,0x08,0x08}, /* '-' */
    {0x00,0x60,0x60,0x00,0x00}, /* '.' */
    {0x20,0x10,0x08,0x04,0x02}, /* '/' */
    {0x3E,0x51,0x49,0x45,0x3E}, /* '0' */
    {0x00,0x42,0x7F,0x40,0x00}, /* '1' */
    {0x42,0x61,0x51,0x49,0x46}, /* '2' */
    {0x21,0x41,0x45,0x4B,0x31}, /* '3' */
    {0x18,0x14,0x12,0x7F,0x10}, /* '4' */
    {0x27,0x45,0x45,0x45,0x39}, /* '5' */
    {0x3C,0x4A,0x49,0x49,0x30}, /* '6' */
    {0x01,0x71,0x09,0x05,0x03}, /* '7' */
    {0x36,0x49,0x49,0x49,0x36}, /* '8' */
    {0x06,0x49,0x49,0x29,0x1E}, /* '9' */
    {0x00,0x36,0x36,0x00,0x00}, /* ':' */
    {0x00,0x56,0x36,0x00,0x00}, /* ';' */
    {0x08,0x14,0x22,0x41,0x00}, /* '<' */
    {0x14,0x14,0x14,0x14,0x14}, /* '=' */
    {0x00,0x41,0x22,0x14,0x08}, /* '>' */
    {0x02,0x01,0x51,0x09,0x06}, /* '?' */
    {0x32,0x49,0x79,0x41,0x3E}, /* '@' */
    {0x7E,0x11,0x11,0x11,0x7E}, /* 'A' */
    {0x7F,0x49,0x49,0x49,0x36}, /* 'B' */
    {0x3E,0x41,0x41,0x41,0x22}, /* 'C' */
    {0x7F,0x41,0x41,0x22,0x1C}, /* 'D' */
    {0x7F,0x49,0x49,0x49,0x41}, /* 'E' */
    {0x7F,0x09,0x09,0x09,0x01}, /* 'F' */
    {0x3E,0x41,0x49,0x49,0x7A}, /* 'G' */
    {0x7F,0x08,0x08,0x08,0x7F}, /* 'H' */
    {0x00,0x41,0x7F,0x41,0x00}, /* 'I' */
    {0x20,0x40,0x41,0x3F,0x01}, /* 'J' */
    {0x7F,0x08,0x14,0x22,0x41}, /* 'K' */
    {0x7F,0x40,0x40,0x40,0x40}, /* 'L' */
    {0x7F,0x02,0x0C,0x02,0x7F}, /* 'M' */
    {0x7F,0x04,0x08,0x10,0x7F}, /* 'N' */
    {0x3E,0x41,0x41,0x41,0x3E}, /* 'O' */
    {0x7F,0x09,0x09,0x09,0x06}, /* 'P' */
    {0x3E,0x41,0x51,0x21,0x5E}, /* 'Q' */
    {0x7F,0x09,0x19,0x29,0x46}, /* 'R' */
    {0x46,0x49,0x49,0x49,0x31}, /* 'S' */
    {0x01,0x01,0x7F,0x01,0x01}, /* 'T' */
    {0x3F,0x40,0x40,0x40,0x3F}, /* 'U' */
    {0x1F,0x20,0x40,0x20,0x1F}, /* 'V' */
    {0x3F,0x40,0x38,0x40,0x3F}, /* 'W' */
    {0x63,0x14,0x08,0x14,0x63}, /* 'X' */
    {0x07,0x08,0x70,0x08,0x07}, /* 'Y' */
    {0x61,0x51,0x49,0x45,0x43}, /* 'Z' */
    {0x00,0x7F,0x41,0x41,0x00}, /* '[' */
    {0x02,0x04,0x08,0x10,0x20}, /* '\\' */
    {0x00,0x41,0x41,0x7F,0x00}, /* ']' */
    {0x04,0x02,0x01,0x02,0x04}, /* '^' */
    {0x40,0x40,0x40,0x40,0x40}  /* '_' */
};

bool miradita_fb_init(
    miradita_eink_fb_t *fb,
    uint8_t *storage,
    size_t storage_len,
    uint16_t width,
    uint16_t height
) {
    if (fb == NULL || storage == NULL || width == 0U || height == 0U) {
        return false;
    }
    if (width > MIRADITA_EINK_MAX_WIDTH || height > MIRADITA_EINK_MAX_HEIGHT) {
        return false;
    }
    size_t stride = MIRADITA_EINK_FB_STRIDE(width);
    size_t needed = stride * (size_t)height;
    if (storage_len < needed) {
        return false;
    }
    fb->width = width;
    fb->height = height;
    fb->stride = stride;
    fb->byte_len = needed;
    fb->pixels = storage;
    memset(fb->pixels, 0, needed);
    return true;
}

void miradita_fb_clear(miradita_eink_fb_t *fb, bool ink) {
    if (fb == NULL || fb->pixels == NULL) {
        return;
    }
    memset(fb->pixels, ink ? 0xFF : 0x00, fb->byte_len);
}

void miradita_fb_set_pixel(miradita_eink_fb_t *fb, int32_t x, int32_t y, bool ink) {
    if (fb == NULL || fb->pixels == NULL) {
        return;
    }
    if (x < 0 || y < 0 || x >= (int32_t)fb->width || y >= (int32_t)fb->height) {
        return;
    }
    size_t idx = (size_t)y * fb->stride + ((size_t)x >> 3U);
    uint8_t mask = (uint8_t)(0x80U >> ((uint32_t)x & 7U));
    if (ink) {
        fb->pixels[idx] |= mask;
    } else {
        fb->pixels[idx] &= (uint8_t)(~mask);
    }
}

bool miradita_fb_get_pixel(const miradita_eink_fb_t *fb, int32_t x, int32_t y) {
    if (fb == NULL || fb->pixels == NULL) {
        return false;
    }
    if (x < 0 || y < 0 || x >= (int32_t)fb->width || y >= (int32_t)fb->height) {
        return false;
    }
    size_t idx = (size_t)y * fb->stride + ((size_t)x >> 3U);
    uint8_t mask = (uint8_t)(0x80U >> ((uint32_t)x & 7U));
    return (fb->pixels[idx] & mask) != 0U;
}

void miradita_fb_hline(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t len, bool ink) {
    for (int32_t i = 0; i < len; i++) {
        miradita_fb_set_pixel(fb, x + i, y, ink);
    }
}

void miradita_fb_vline(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t len, bool ink) {
    for (int32_t i = 0; i < len; i++) {
        miradita_fb_set_pixel(fb, x, y + i, ink);
    }
}

void miradita_fb_rect(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t w, int32_t h, bool ink) {
    if (w <= 0 || h <= 0) {
        return;
    }
    miradita_fb_hline(fb, x, y, w, ink);
    miradita_fb_hline(fb, x, y + h - 1, w, ink);
    miradita_fb_vline(fb, x, y, h, ink);
    miradita_fb_vline(fb, x + w - 1, y, h, ink);
}

void miradita_fb_fill_rect(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t w, int32_t h, bool ink) {
    if (w <= 0 || h <= 0) {
        return;
    }
    for (int32_t row = 0; row < h; row++) {
        miradita_fb_hline(fb, x, y + row, w, ink);
    }
}

void miradita_fb_draw_char(miradita_eink_fb_t *fb, int32_t x, int32_t y, char ch, bool ink) {
    unsigned char uc = (unsigned char)ch;
    if (uc >= 'a' && uc <= 'z') {
        uc = (unsigned char)(uc - ('a' - 'A'));
    }
    if (uc < 0x20U || uc > 0x5FU) {
        uc = '?';
    }
    const uint8_t *glyph = FONT_5X7[uc - 0x20U];
    for (int32_t col = 0; col < 5; col++) {
        uint8_t bits = glyph[col];
        for (int32_t row = 0; row < 7; row++) {
            if ((bits & (uint8_t)(1U << (uint32_t)row)) != 0U) {
                miradita_fb_set_pixel(fb, x + col, y + row, ink);
            }
        }
    }
}

void miradita_fb_draw_text(miradita_eink_fb_t *fb, int32_t x, int32_t y, const char *text, bool ink) {
    if (fb == NULL || text == NULL) {
        return;
    }
    int32_t cx = x;
    for (size_t i = 0; text[i] != '\0'; i++) {
        if (cx >= (int32_t)fb->width) {
            break;
        }
        miradita_fb_draw_char(fb, cx, y, text[i], ink);
        cx += 6;
    }
}

void miradita_fb_draw_bar(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t w, int32_t h, int16_t pct_x10) {
    if (w < 4 || h < 3) {
        return;
    }
    miradita_fb_rect(fb, x, y, w, h, true);
    int32_t clamped = (int32_t)pct_x10;
    if (clamped < 0) clamped = 0;
    if (clamped > 1000) clamped = 1000;
    int32_t inner_w = w - 2;
    int32_t fill_w = (inner_w * clamped + 500) / 1000;
    if (fill_w > 0) {
        miradita_fb_fill_rect(fb, x + 1, y + 1, fill_w, h - 2, true);
    }
}

size_t miradita_fb_count_ink_pixels(const miradita_eink_fb_t *fb) {
    if (fb == NULL || fb->pixels == NULL) {
        return 0U;
    }
    size_t count = 0U;
    for (uint16_t y = 0U; y < fb->height; y++) {
        for (uint16_t x = 0U; x < fb->width; x++) {
            if (miradita_fb_get_pixel(fb, (int32_t)x, (int32_t)y)) {
                count++;
            }
        }
    }
    return count;
}

static int32_t round_tenths_to_int(int16_t x10) {
    if (x10 >= 0) {
        return ((int32_t)x10 + 5) / 10;
    }
    return ((int32_t)x10 - 5) / 10;
}

static void format_metric_pct(bool has_val, int16_t val_x10, char *buf, size_t cap) {
    if (!has_val || val_x10 == MIRADITA_METRIC_NA) {
        (void)snprintf(buf, cap, "--");
    } else {
        (void)snprintf(buf, cap, "%d%%", (int)round_tenths_to_int(val_x10));
    }
}

static void format_metric_temp(bool has_val, int16_t val_x10, char *buf, size_t cap) {
    if (!has_val || val_x10 == MIRADITA_METRIC_NA) {
        (void)snprintf(buf, cap, "--");
    } else {
        (void)snprintf(buf, cap, "%dC", (int)round_tenths_to_int(val_x10));
    }
}

static void extract_hhmm(const char *iso, char out[6]) {
    if (iso != NULL && strlen(iso) >= 16U && iso[10] == 'T' && iso[13] == ':') {
        out[0] = iso[11];
        out[1] = iso[12];
        out[2] = ':';
        out[3] = iso[14];
        out[4] = iso[15];
        out[5] = '\0';
    } else {
        memcpy(out, "--:--", 6U);
    }
}

size_t miradita_eink_format_age(int32_t age_s, bool has_age, char *buf, size_t cap) {
    if (buf == NULL || cap == 0U) {
        return 0U;
    }
    if (!has_age || age_s < 0) {
        int n = snprintf(buf, cap, "--");
        return (n > 0) ? (size_t)n : 0U;
    }
    int n = 0;
    if (age_s < 60) {
        n = snprintf(buf, cap, "%dS", (int)age_s);
    } else if (age_s < 3600) {
        n = snprintf(buf, cap, "%dM", (int)(age_s / 60));
    } else {
        n = snprintf(buf, cap, "%dH", (int)(age_s / 3600));
    }
    if (n < 0) {
        buf[0] = '\0';
        return 0U;
    }
    size_t len = (size_t)n;
    return (len >= cap) ? (cap - 1U) : len;
}

size_t miradita_eink_format_header(const miradita_eink_snapshot_t *snap, char *buf, size_t cap) {
    if (buf == NULL || cap == 0U) {
        return 0U;
    }
    if (snap == NULL) {
        int n = snprintf(buf, cap, "MIRADITA [UNK] NO DATA");
        return (n > 0 && (size_t)n < cap) ? (size_t)n : strlen(buf);
    }
    const char *prov = miradita_eink_provenance_badge(snap->provenance);
    size_t up_count = 0U;
    for (size_t i = 0U; i < snap->host_count; i++) {
        if (snap->hosts[i].status == MIRADITA_HOST_UP) {
            up_count++;
        }
    }

    int n = 0;
    if (snap->state == MIRADITA_STATE_EMPTY || snap->host_count == 0U) {
        n = snprintf(buf, cap, "MIRADITA [%s] EMPTY", prov);
    } else if (miradita_eink_snapshot_is_stale(snap)) {
        char age_buf[12];
        (void)miradita_eink_format_age(snap->age_s, snap->has_age, age_buf, sizeof(age_buf));
        n = snprintf(buf, cap, "MIRADITA [%s] STALE %s", prov, age_buf);
    } else {
        n = snprintf(buf, cap, "MIRADITA [%s] %u/%u UP", prov, (unsigned)up_count, (unsigned)snap->host_count);
    }
    if (n < 0) {
        buf[0] = '\0';
        return 0U;
    }
    size_t len = (size_t)n;
    return (len >= cap) ? (cap - 1U) : len;
}

size_t miradita_eink_format_host_line(const miradita_eink_host_t *host, char *buf, size_t cap) {
    if (buf == NULL || cap == 0U) {
        return 0U;
    }
    if (host == NULL) {
        buf[0] = '\0';
        return 0U;
    }
    const char *st = (host->status == MIRADITA_HOST_UP) ? "UP" :
                     (host->status == MIRADITA_HOST_DOWN) ? "DN" : "??";
    const char *name = (host->name[0] != '\0') ? host->name : "HOST";
    char cpu_s[8], mem_s[8], dsk_s[8], tmp_s[8];
    format_metric_pct(host->has_cpu, host->cpu_x10, cpu_s, sizeof(cpu_s));
    format_metric_pct(host->has_mem, host->mem_x10, mem_s, sizeof(mem_s));
    format_metric_pct(host->has_disk, host->disk_x10, dsk_s, sizeof(dsk_s));
    format_metric_temp(host->has_temp, host->temp_x10, tmp_s, sizeof(tmp_s));

    int n = snprintf(buf, cap, "%s %.14s C:%s M:%s D:%s %s", st, name, cpu_s, mem_s, dsk_s, tmp_s);
    if (n < 0) {
        buf[0] = '\0';
        return 0U;
    }
    size_t len = (size_t)n;
    return (len >= cap) ? (cap - 1U) : len;
}

void miradita_eink_render_snapshot(
    miradita_eink_fb_t *fb,
    const miradita_eink_snapshot_t *snap,
    uint32_t poll_interval_s
) {
    if (fb == NULL || fb->pixels == NULL) {
        return;
    }
    miradita_fb_clear(fb, false);

    /* Top inverted status header bar (14 px). */
    miradita_fb_fill_rect(fb, 0, 0, (int32_t)fb->width, 14, true);
    char header[64];
    (void)miradita_eink_format_header(snap, header, sizeof(header));
    miradita_fb_draw_text(fb, 4, 3, header, false);

    char hhmm[6];
    const char *clock_src = (snap != NULL && snap->has_updated) ? snap->updated :
                            (snap != NULL ? snap->ts : NULL);
    extract_hhmm(clock_src, hhmm);
    int32_t clock_x = (int32_t)fb->width - (5 * 6) - 4;
    if (clock_x > 160) {
        miradita_fb_draw_text(fb, clock_x, 3, hhmm, false);
    }

    int32_t y = 18;
    int32_t footer_y = (int32_t)fb->height - 11;

    if (snap == NULL || snap->state == MIRADITA_STATE_EMPTY || snap->host_count == 0U) {
        int32_t box_h = 36;
        int32_t box_y = y + ((footer_y - y - box_h) / 2);
        if (box_y < y) box_y = y;
        miradita_fb_rect(fb, 10, box_y, (int32_t)fb->width - 20, box_h, true);
        miradita_fb_draw_text(fb, 20, box_y + 8, "NO HOSTS REPORTED", true);
        miradita_fb_draw_text(fb, 20, box_y + 20, "CHECK BESZEL OR WORKER SOURCE", true);
    } else {
        bool stale = miradita_eink_snapshot_is_stale(snap);
        if (stale) {
            miradita_fb_rect(fb, 4, y, (int32_t)fb->width - 8, 12, true);
            char age_buf[12];
            char banner[48];
            (void)miradita_eink_format_age(snap->age_s, snap->has_age, age_buf, sizeof(age_buf));
            (void)snprintf(banner, sizeof(banner), "! STALE SNAPSHOT (AGE %s)", age_buf);
            miradita_fb_draw_text(fb, 8, y + 3, banner, true);
            y += 15;
        }

        int32_t row_h = (fb->height >= 200U) ? 28 : 24;
        size_t rendered = 0U;
        for (size_t i = 0U; i < snap->host_count; i++) {
            if (y + row_h > footer_y - 2) {
                break;
            }
            const miradita_eink_host_t *h = &snap->hosts[i];

            /* Status badge: solid black for UP, outlined box for DOWN. */
            if (h->status == MIRADITA_HOST_UP) {
                miradita_fb_fill_rect(fb, 4, y, 18, 11, true);
                miradita_fb_draw_text(fb, 7, y + 2, "UP", false);
            } else {
                miradita_fb_rect(fb, 4, y, 18, 11, true);
                miradita_fb_draw_text(fb, 7, y + 2, "DN", true);
            }

            /* Host name (upper line) + CPU bar on right. */
            char name_trunc[24];
            (void)snprintf(name_trunc, sizeof(name_trunc), "%.20s", (h->name[0] != '\0') ? h->name : "HOST");
            miradita_fb_draw_text(fb, 26, y + 2, name_trunc, true);

            int32_t bar_w = (fb->width >= 360U) ? 90 : 56;
            int32_t bar_x = (int32_t)fb->width - bar_w - 4;
            if (bar_x > 140) {
                miradita_fb_draw_bar(fb, bar_x, y + 2, bar_w, 8, h->has_cpu ? h->cpu_x10 : 0);
            }

            /* Compact metrics row below name. */
            char cpu_s[8], mem_s[8], dsk_s[8], tmp_s[8], metrics[64];
            format_metric_pct(h->has_cpu, h->cpu_x10, cpu_s, sizeof(cpu_s));
            format_metric_pct(h->has_mem, h->mem_x10, mem_s, sizeof(mem_s));
            format_metric_pct(h->has_disk, h->disk_x10, dsk_s, sizeof(dsk_s));
            format_metric_temp(h->has_temp, h->temp_x10, tmp_s, sizeof(tmp_s));
            (void)snprintf(metrics, sizeof(metrics), "CPU %s  MEM %s  DSK %s  TMP %s", cpu_s, mem_s, dsk_s, tmp_s);
            miradita_fb_draw_text(fb, 26, y + 13, metrics, true);

            miradita_fb_hline(fb, 4, y + row_h - 2, (int32_t)fb->width - 8, true);
            y += row_h;
            rendered++;
        }

        /* Footer line with cadence & overflow count. */
        miradita_fb_hline(fb, 0, footer_y - 2, (int32_t)fb->width, true);
        char footer[64];
        size_t hidden = (snap->host_count > rendered) ? (snap->host_count - rendered) : 0U;
        if (hidden > 0U || snap->truncated) {
            (void)snprintf(
                footer,
                sizeof(footer),
                "POLL %uS  SHOW %u/%u (+%u MORE)",
                (unsigned)poll_interval_s,
                (unsigned)rendered,
                (unsigned)snap->host_count,
                (unsigned)hidden
            );
        } else {
            (void)snprintf(
                footer,
                sizeof(footer),
                "POLL %uS  %s  %u HOSTS",
                (unsigned)poll_interval_s,
                miradita_eink_provenance_badge(snap->provenance),
                (unsigned)snap->host_count
            );
        }
        miradita_fb_draw_text(fb, 4, footer_y + 1, footer, true);
        return;
    }

    miradita_fb_hline(fb, 0, footer_y - 2, (int32_t)fb->width, true);
    char footer[48];
    (void)snprintf(footer, sizeof(footer), "POLL %uS  MIRADITA E-INK", (unsigned)poll_interval_s);
    miradita_fb_draw_text(fb, 4, footer_y + 1, footer, true);
}

void miradita_eink_render_error(
    miradita_eink_fb_t *fb,
    const char *code,
    const char *detail,
    uint32_t retry_s
) {
    if (fb == NULL || fb->pixels == NULL) {
        return;
    }
    miradita_fb_clear(fb, false);

    miradita_fb_fill_rect(fb, 0, 0, (int32_t)fb->width, 14, true);
    char header[48];
    (void)snprintf(header, sizeof(header), "MIRADITA [ERR] %s", (code != NULL && code[0] != '\0') ? code : "ERROR");
    miradita_fb_draw_text(fb, 4, 3, header, false);

    int32_t footer_y = (int32_t)fb->height - 11;
    int32_t box_h = 44;
    int32_t box_y = 18 + ((footer_y - 18 - box_h) / 2);
    if (box_y < 18) box_y = 18;

    miradita_fb_rect(fb, 8, box_y, (int32_t)fb->width - 16, box_h, true);
    miradita_fb_rect(fb, 10, box_y + 2, (int32_t)fb->width - 20, box_h - 4, true);
    miradita_fb_draw_text(fb, 18, box_y + 10, (code != NULL) ? code : "SYNC ERROR", true);
    miradita_fb_draw_text(fb, 18, box_y + 24, (detail != NULL) ? detail : "UNABLE TO POLL SNAPSHOT", true);

    miradita_fb_hline(fb, 0, footer_y - 2, (int32_t)fb->width, true);
    char footer[48];
    (void)snprintf(footer, sizeof(footer), "SLEEPING - RETRY IN %uS", (unsigned)retry_s);
    miradita_fb_draw_text(fb, 4, footer_y + 1, footer, true);
}
