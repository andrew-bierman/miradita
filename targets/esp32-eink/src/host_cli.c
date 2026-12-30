#include <stdio.h>
#include <string.h>

#include "miradita_eink_cycle.h"
#include "miradita_eink_renderer.h"
#include "miradita_eink_snapshot.h"

static void dump_ascii(const miradita_eink_fb_t *fb) {
    for (uint16_t y = 0U; y < fb->height; y += 2U) {
        for (uint16_t x = 0U; x < fb->width; x += 2U) {
            bool ink = miradita_fb_get_pixel(fb, (int32_t)x, (int32_t)y);
            putchar(ink ? '#' : ' ');
        }
        putchar('\n');
    }
}

int main(int argc, char **argv) {
    bool show_ascii = (argc > 1 && strcmp(argv[1], "--ascii") == 0);
    char input[MIRADITA_EINK_MAX_JSON_BYTES + 2U];
    size_t len = fread(input, 1U, MIRADITA_EINK_MAX_JSON_BYTES + 1U, stdin);
    if (len > MIRADITA_EINK_MAX_JSON_BYTES) {
        fprintf(stderr, "error: payload exceeded %u bytes\n", (unsigned)MIRADITA_EINK_MAX_JSON_BYTES);
        return 2;
    }
    input[len] = '\0';

    miradita_eink_snapshot_t snap;
    miradita_parse_error_t err = miradita_eink_parse_snapshot(input, len, &snap);
    if (err != MIRADITA_PARSE_OK) {
        fprintf(stderr, "parse error: %s\n", miradita_eink_parse_error_str(err));
        return 1;
    }

    uint8_t storage[MIRADITA_EINK_FB_BYTES(MIRADITA_EINK_DEFAULT_WIDTH, MIRADITA_EINK_DEFAULT_HEIGHT)];
    miradita_eink_fb_t fb;
    if (!miradita_fb_init(&fb, storage, sizeof(storage), MIRADITA_EINK_DEFAULT_WIDTH, MIRADITA_EINK_DEFAULT_HEIGHT)) {
        fprintf(stderr, "framebuffer init failed\n");
        return 3;
    }

    miradita_eink_render_snapshot(&fb, &snap, MIRADITA_EINK_DEFAULT_POLL_INTERVAL_S);
    char header[64];
    (void)miradita_eink_format_header(&snap, header, sizeof(header));
    printf(
        "OK prov=%s stale=%d hosts=%u ink=%u header=\"%s\"\n",
        miradita_eink_provenance_badge(snap.provenance),
        miradita_eink_snapshot_is_stale(&snap) ? 1 : 0,
        (unsigned)snap.host_count,
        (unsigned)miradita_fb_count_ink_pixels(&fb),
        header
    );

    for (size_t i = 0U; i < snap.host_count; i++) {
        char line[96];
        (void)miradita_eink_format_host_line(&snap.hosts[i], line, sizeof(line));
        printf("HOST[%u]: %s\n", (unsigned)i, line);
    }

    if (show_ascii) {
        dump_ascii(&fb);
    }
    return 0;
}
