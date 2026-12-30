#ifndef MIRADITA_EINK_RENDERER_H
#define MIRADITA_EINK_RENDERER_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "miradita_eink_snapshot.h"

#ifdef __cplusplus
extern "C" {
#endif

#define MIRADITA_EINK_FB_STRIDE(w) (((size_t)(w) + 7U) / 8U)
#define MIRADITA_EINK_FB_BYTES(w, h) (MIRADITA_EINK_FB_STRIDE(w) * (size_t)(h))

/* 1-bit monochrome framebuffer: 0 = white (paper), 1 = black (ink), MSB first. */
typedef struct {
    uint16_t width;
    uint16_t height;
    size_t stride;
    size_t byte_len;
    uint8_t *pixels;
} miradita_eink_fb_t;

bool miradita_fb_init(
    miradita_eink_fb_t *fb,
    uint8_t *storage,
    size_t storage_len,
    uint16_t width,
    uint16_t height
);
void miradita_fb_clear(miradita_eink_fb_t *fb, bool ink);
void miradita_fb_set_pixel(miradita_eink_fb_t *fb, int32_t x, int32_t y, bool ink);
bool miradita_fb_get_pixel(const miradita_eink_fb_t *fb, int32_t x, int32_t y);
void miradita_fb_hline(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t len, bool ink);
void miradita_fb_vline(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t len, bool ink);
void miradita_fb_rect(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t w, int32_t h, bool ink);
void miradita_fb_fill_rect(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t w, int32_t h, bool ink);
void miradita_fb_draw_char(miradita_eink_fb_t *fb, int32_t x, int32_t y, char ch, bool ink);
void miradita_fb_draw_text(miradita_eink_fb_t *fb, int32_t x, int32_t y, const char *text, bool ink);
void miradita_fb_draw_bar(miradita_eink_fb_t *fb, int32_t x, int32_t y, int32_t w, int32_t h, int16_t pct_x10);
size_t miradita_fb_count_ink_pixels(const miradita_eink_fb_t *fb);

size_t miradita_eink_format_age(int32_t age_s, bool has_age, char *buf, size_t cap);
size_t miradita_eink_format_header(const miradita_eink_snapshot_t *snap, char *buf, size_t cap);
size_t miradita_eink_format_host_line(const miradita_eink_host_t *host, char *buf, size_t cap);

void miradita_eink_render_snapshot(
    miradita_eink_fb_t *fb,
    const miradita_eink_snapshot_t *snap,
    uint32_t poll_interval_s
);
void miradita_eink_render_error(
    miradita_eink_fb_t *fb,
    const char *code,
    const char *detail,
    uint32_t retry_s
);

#ifdef __cplusplus
}
#endif

#endif /* MIRADITA_EINK_RENDERER_H */
