#include "miradita_eink_snapshot.h"

#include <ctype.h>
#include <string.h>

#define MAX_JSON_DEPTH 8

typedef struct {
    const char *src;
    size_t len;
    size_t pos;
    int depth;
} json_reader_t;

static void skip_ws(json_reader_t *r) {
    while (r->pos < r->len) {
        unsigned char c = (unsigned char)r->src[r->pos];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
            r->pos++;
        } else {
            break;
        }
    }
}

static bool match_char(json_reader_t *r, char expected) {
    skip_ws(r);
    if (r->pos < r->len && r->src[r->pos] == expected) {
        r->pos++;
        return true;
    }
    return false;
}

static bool match_literal(json_reader_t *r, const char *lit) {
    size_t n = strlen(lit);
    skip_ws(r);
    if (r->pos + n <= r->len && memcmp(r->src + r->pos, lit, n) == 0) {
        r->pos += n;
        return true;
    }
    return false;
}

static int hex_val(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return 10 + (c - 'a');
    if (c >= 'A' && c <= 'F') return 10 + (c - 'A');
    return -1;
}

static bool parse_string(json_reader_t *r, char *out, size_t out_cap) {
    skip_ws(r);
    if (r->pos >= r->len || r->src[r->pos] != '"') {
        return false;
    }
    r->pos++;

    size_t written = 0;
    while (r->pos < r->len) {
        unsigned char c = (unsigned char)r->src[r->pos++];
        if (c == '"') {
            if (out != NULL && out_cap > 0U) {
                out[written] = '\0';
            }
            return true;
        }
        if (c < 0x20U) {
            return false;
        }
        char decoded = (char)c;
        if (c == '\\') {
            if (r->pos >= r->len) {
                return false;
            }
            char esc = r->src[r->pos++];
            switch (esc) {
                case '"':  decoded = '"';  break;
                case '\\': decoded = '\\'; break;
                case '/':  decoded = '/';  break;
                case 'b':  decoded = '\b'; break;
                case 'f':  decoded = '\f'; break;
                case 'n':  decoded = '\n'; break;
                case 'r':  decoded = '\r'; break;
                case 't':  decoded = '\t'; break;
                case 'u': {
                    if (r->pos + 4U > r->len) {
                        return false;
                    }
                    int h0 = hex_val(r->src[r->pos]);
                    int h1 = hex_val(r->src[r->pos + 1U]);
                    int h2 = hex_val(r->src[r->pos + 2U]);
                    int h3 = hex_val(r->src[r->pos + 3U]);
                    if (h0 < 0 || h1 < 0 || h2 < 0 || h3 < 0) {
                        return false;
                    }
                    r->pos += 4U;
                    int codepoint = (h0 << 12) | (h1 << 8) | (h2 << 4) | h3;
                    decoded = (codepoint >= 0x20 && codepoint <= 0x7E) ? (char)codepoint : '?';
                    break;
                }
                default:
                    return false;
            }
        }
        if (out != NULL && out_cap > 1U && written + 1U < out_cap) {
            out[written++] = decoded;
        }
    }
    return false;
}

static bool parse_bool(json_reader_t *r, bool *out) {
    if (match_literal(r, "true")) {
        if (out != NULL) *out = true;
        return true;
    }
    if (match_literal(r, "false")) {
        if (out != NULL) *out = false;
        return true;
    }
    return false;
}

static bool parse_int32(json_reader_t *r, int32_t *out) {
    skip_ws(r);
    if (r->pos >= r->len) {
        return false;
    }
    bool neg = false;
    if (r->src[r->pos] == '-') {
        neg = true;
        r->pos++;
    }
    if (r->pos >= r->len || !isdigit((unsigned char)r->src[r->pos])) {
        return false;
    }
    if (r->src[r->pos] == '0' && r->pos + 1U < r->len && isdigit((unsigned char)r->src[r->pos + 1U])) {
        return false;
    }
    int64_t val = 0;
    while (r->pos < r->len && isdigit((unsigned char)r->src[r->pos])) {
        int digit = r->src[r->pos++] - '0';
        if (val < 100000000LL) {
            val = val * 10LL + digit;
        }
    }
    if (r->pos < r->len && (r->src[r->pos] == '.' || r->src[r->pos] == 'e' || r->src[r->pos] == 'E')) {
        return false;
    }
    if (neg) {
        val = -val;
    }
    if (val > 2147483647LL) val = 2147483647LL;
    if (val < -2147483647LL) val = -2147483647LL;
    if (out != NULL) {
        *out = (int32_t)val;
    }
    return true;
}

static bool parse_tenths_number(json_reader_t *r, int16_t min_val, int16_t max_val, int16_t *out) {
    skip_ws(r);
    if (r->pos >= r->len) {
        return false;
    }
    bool neg = false;
    if (r->src[r->pos] == '-') {
        neg = true;
        r->pos++;
    }
    if (r->pos >= r->len || !isdigit((unsigned char)r->src[r->pos])) {
        return false;
    }
    if (r->src[r->pos] == '0' && r->pos + 1U < r->len && isdigit((unsigned char)r->src[r->pos + 1U])) {
        return false;
    }

    int32_t whole = 0;
    while (r->pos < r->len && isdigit((unsigned char)r->src[r->pos])) {
        int digit = r->src[r->pos++] - '0';
        if (whole < 100000) {
            whole = whole * 10 + digit;
        }
    }

    int32_t frac_tenths = 0;
    int32_t round_up = 0;
    if (r->pos < r->len && r->src[r->pos] == '.') {
        r->pos++;
        if (r->pos >= r->len || !isdigit((unsigned char)r->src[r->pos])) {
            return false;
        }
        size_t frac_idx = 0;
        while (r->pos < r->len && isdigit((unsigned char)r->src[r->pos])) {
            int digit = r->src[r->pos++] - '0';
            if (frac_idx == 0U) {
                frac_tenths = digit;
            } else if (frac_idx == 1U && digit >= 5) {
                round_up = 1;
            }
            frac_idx++;
        }
    }

    if (r->pos < r->len && (r->src[r->pos] == 'e' || r->src[r->pos] == 'E')) {
        return false;
    }

    int32_t total = whole * 10 + frac_tenths + round_up;
    if (neg) {
        total = -total;
    }
    if (total < (int32_t)min_val) total = (int32_t)min_val;
    if (total > (int32_t)max_val) total = (int32_t)max_val;
    *out = (int16_t)total;
    return true;
}

static bool parse_nullable_metric(
    json_reader_t *r,
    int16_t min_val,
    int16_t max_val,
    int16_t *out,
    bool *has_out
) {
    if (match_literal(r, "null")) {
        *out = MIRADITA_METRIC_NA;
        *has_out = false;
        return true;
    }
    int16_t parsed = 0;
    if (!parse_tenths_number(r, min_val, max_val, &parsed)) {
        return false;
    }
    *out = parsed;
    *has_out = true;
    return true;
}

static bool skip_number(json_reader_t *r) {
    skip_ws(r);
    if (r->pos < r->len && r->src[r->pos] == '-') {
        r->pos++;
    }
    if (r->pos >= r->len || !isdigit((unsigned char)r->src[r->pos])) {
        return false;
    }
    if (r->src[r->pos] == '0' && r->pos + 1U < r->len && isdigit((unsigned char)r->src[r->pos + 1U])) {
        return false;
    }
    while (r->pos < r->len && isdigit((unsigned char)r->src[r->pos])) {
        r->pos++;
    }
    if (r->pos < r->len && r->src[r->pos] == '.') {
        r->pos++;
        if (r->pos >= r->len || !isdigit((unsigned char)r->src[r->pos])) {
            return false;
        }
        while (r->pos < r->len && isdigit((unsigned char)r->src[r->pos])) {
            r->pos++;
        }
    }
    if (r->pos < r->len && (r->src[r->pos] == 'e' || r->src[r->pos] == 'E')) {
        r->pos++;
        if (r->pos < r->len && (r->src[r->pos] == '+' || r->src[r->pos] == '-')) {
            r->pos++;
        }
        if (r->pos >= r->len || !isdigit((unsigned char)r->src[r->pos])) {
            return false;
        }
        while (r->pos < r->len && isdigit((unsigned char)r->src[r->pos])) {
            r->pos++;
        }
    }
    return true;
}

static bool skip_value(json_reader_t *r) {
    skip_ws(r);
    if (r->pos >= r->len) {
        return false;
    }
    char c = r->src[r->pos];
    if (c == '"') {
        return parse_string(r, NULL, 0U);
    }
    if (c == '{') {
        if (r->depth >= MAX_JSON_DEPTH) {
            return false;
        }
        r->depth++;
        r->pos++;
        if (match_char(r, '}')) {
            r->depth--;
            return true;
        }
        for (;;) {
            if (!parse_string(r, NULL, 0U) || !match_char(r, ':') || !skip_value(r)) {
                return false;
            }
            if (match_char(r, ',')) {
                continue;
            }
            if (match_char(r, '}')) {
                r->depth--;
                return true;
            }
            return false;
        }
    }
    if (c == '[') {
        if (r->depth >= MAX_JSON_DEPTH) {
            return false;
        }
        r->depth++;
        r->pos++;
        if (match_char(r, ']')) {
            r->depth--;
            return true;
        }
        for (;;) {
            if (!skip_value(r)) {
                return false;
            }
            if (match_char(r, ',')) {
                continue;
            }
            if (match_char(r, ']')) {
                r->depth--;
                return true;
            }
            return false;
        }
    }
    if (match_literal(r, "true") || match_literal(r, "false") || match_literal(r, "null")) {
        return true;
    }
    return skip_number(r);
}

static bool parse_host(json_reader_t *r, miradita_eink_host_t *host) {
    memset(host, 0, sizeof(*host));
    host->cpu_x10 = MIRADITA_METRIC_NA;
    host->mem_x10 = MIRADITA_METRIC_NA;
    host->disk_x10 = MIRADITA_METRIC_NA;
    host->temp_x10 = MIRADITA_METRIC_NA;

    if (!match_char(r, '{')) {
        return false;
    }
    if (r->depth >= MAX_JSON_DEPTH) {
        return false;
    }
    r->depth++;

    if (match_char(r, '}')) {
        r->depth--;
        return true;
    }

    for (;;) {
        char key[24];
        if (!parse_string(r, key, sizeof(key)) || !match_char(r, ':')) {
            return false;
        }

        if (strcmp(key, "id") == 0) {
            if (!parse_string(r, host->id, sizeof(host->id))) return false;
        } else if (strcmp(key, "name") == 0) {
            if (!parse_string(r, host->name, sizeof(host->name))) return false;
        } else if (strcmp(key, "status") == 0) {
            char status_buf[16];
            if (!parse_string(r, status_buf, sizeof(status_buf))) return false;
            if (strcmp(status_buf, "up") == 0) {
                host->status = MIRADITA_HOST_UP;
            } else if (strcmp(status_buf, "down") == 0) {
                host->status = MIRADITA_HOST_DOWN;
            } else {
                host->status = MIRADITA_HOST_UNKNOWN;
            }
        } else if (strcmp(key, "cpu") == 0) {
            if (!parse_nullable_metric(r, 0, 1000, &host->cpu_x10, &host->has_cpu)) return false;
        } else if (strcmp(key, "mem") == 0) {
            if (!parse_nullable_metric(r, 0, 1000, &host->mem_x10, &host->has_mem)) return false;
        } else if (strcmp(key, "disk") == 0) {
            if (!parse_nullable_metric(r, 0, 1000, &host->disk_x10, &host->has_disk)) return false;
        } else if (strcmp(key, "temp") == 0) {
            if (!parse_nullable_metric(r, -500, 1500, &host->temp_x10, &host->has_temp)) return false;
        } else {
            if (!skip_value(r)) return false;
        }

        if (match_char(r, ',')) {
            continue;
        }
        if (match_char(r, '}')) {
            r->depth--;
            return true;
        }
        return false;
    }
}

static bool parse_hosts_array(json_reader_t *r, miradita_eink_snapshot_t *out) {
    if (!match_char(r, '[')) {
        return false;
    }
    if (r->depth >= MAX_JSON_DEPTH) {
        return false;
    }
    r->depth++;

    if (match_char(r, ']')) {
        r->depth--;
        return true;
    }

    for (;;) {
        miradita_eink_host_t host;
        if (!parse_host(r, &host)) {
            return false;
        }
        if (out->host_count < MIRADITA_EINK_MAX_HOSTS) {
            out->hosts[out->host_count++] = host;
        } else {
            out->truncated = true;
        }

        if (match_char(r, ',')) {
            continue;
        }
        if (match_char(r, ']')) {
            r->depth--;
            return true;
        }
        return false;
    }
}

miradita_parse_error_t miradita_eink_parse_snapshot(
    const char *json,
    size_t len,
    miradita_eink_snapshot_t *out
) {
    if (out == NULL) {
        return MIRADITA_PARSE_ERR_SCHEMA;
    }
    memset(out, 0, sizeof(*out));
    out->stale_after_s = (int32_t)MIRADITA_EINK_DEFAULT_STALE_AFTER_S;

    if (json == NULL || len == 0U) {
        return MIRADITA_PARSE_ERR_EMPTY;
    }
    if (len > MIRADITA_EINK_MAX_JSON_BYTES) {
        return MIRADITA_PARSE_ERR_TOO_LARGE;
    }

    json_reader_t r = { .src = json, .len = len, .pos = 0U, .depth = 0 };
    if (!match_char(&r, '{')) {
        return MIRADITA_PARSE_ERR_SYNTAX;
    }
    r.depth++;

    bool saw_hosts = false;
    bool saw_provenance = false;

    if (!match_char(&r, '}')) {
        for (;;) {
            char key[24];
            if (!parse_string(&r, key, sizeof(key)) || !match_char(&r, ':')) {
                return MIRADITA_PARSE_ERR_SYNTAX;
            }

            if (strcmp(key, "v") == 0) {
                if (!parse_int32(&r, &out->version)) return MIRADITA_PARSE_ERR_SYNTAX;
            } else if (strcmp(key, "provenance") == 0) {
                char prov[16];
                if (!parse_string(&r, prov, sizeof(prov))) return MIRADITA_PARSE_ERR_SYNTAX;
                saw_provenance = true;
                if (strcmp(prov, "synthetic") == 0) {
                    out->provenance = MIRADITA_PROVENANCE_SYNTHETIC;
                    out->synthetic = true;
                } else if (strcmp(prov, "live") == 0) {
                    out->provenance = MIRADITA_PROVENANCE_LIVE;
                    out->synthetic = false;
                } else {
                    out->provenance = MIRADITA_PROVENANCE_UNKNOWN;
                }
            } else if (strcmp(key, "synthetic") == 0) {
                bool syn = false;
                if (!parse_bool(&r, &syn)) return MIRADITA_PARSE_ERR_SYNTAX;
                out->synthetic = syn;
                if (!saw_provenance && syn) {
                    out->provenance = MIRADITA_PROVENANCE_SYNTHETIC;
                }
            } else if (strcmp(key, "state") == 0) {
                char st[16];
                if (!parse_string(&r, st, sizeof(st))) return MIRADITA_PARSE_ERR_SYNTAX;
                if (strcmp(st, "fresh") == 0) {
                    out->state = MIRADITA_STATE_FRESH;
                } else if (strcmp(st, "stale") == 0) {
                    out->state = MIRADITA_STATE_STALE;
                } else if (strcmp(st, "empty") == 0) {
                    out->state = MIRADITA_STATE_EMPTY;
                } else {
                    out->state = MIRADITA_STATE_UNKNOWN;
                }
            } else if (strcmp(key, "ts") == 0) {
                if (!parse_string(&r, out->ts, sizeof(out->ts))) return MIRADITA_PARSE_ERR_SYNTAX;
            } else if (strcmp(key, "updated") == 0) {
                if (match_literal(&r, "null")) {
                    out->has_updated = false;
                    out->updated[0] = '\0';
                } else if (parse_string(&r, out->updated, sizeof(out->updated))) {
                    out->has_updated = (out->updated[0] != '\0');
                } else {
                    return MIRADITA_PARSE_ERR_SYNTAX;
                }
            } else if (strcmp(key, "age_s") == 0) {
                if (match_literal(&r, "null")) {
                    out->has_age = false;
                    out->age_s = 0;
                } else if (parse_int32(&r, &out->age_s)) {
                    out->has_age = true;
                } else {
                    return MIRADITA_PARSE_ERR_SYNTAX;
                }
            } else if (strcmp(key, "stale_after_s") == 0) {
                int32_t stale_s = 0;
                if (!parse_int32(&r, &stale_s)) return MIRADITA_PARSE_ERR_SYNTAX;
                if (stale_s > 0) {
                    out->stale_after_s = stale_s;
                }
            } else if (strcmp(key, "truncated") == 0) {
                if (!parse_bool(&r, &out->truncated)) return MIRADITA_PARSE_ERR_SYNTAX;
            } else if (strcmp(key, "hosts") == 0) {
                if (!parse_hosts_array(&r, out)) return MIRADITA_PARSE_ERR_SYNTAX;
                saw_hosts = true;
            } else {
                if (!skip_value(&r)) return MIRADITA_PARSE_ERR_SYNTAX;
            }

            if (match_char(&r, ',')) {
                continue;
            }
            if (match_char(&r, '}')) {
                break;
            }
            return MIRADITA_PARSE_ERR_SYNTAX;
        }
    }

    skip_ws(&r);
    if (r.pos != r.len) {
        return MIRADITA_PARSE_ERR_SYNTAX;
    }
    if (!saw_hosts) {
        return MIRADITA_PARSE_ERR_SCHEMA;
    }
    if (out->state == MIRADITA_STATE_UNKNOWN && out->host_count == 0U) {
        out->state = MIRADITA_STATE_EMPTY;
    }
    return MIRADITA_PARSE_OK;
}

bool miradita_eink_snapshot_is_stale(const miradita_eink_snapshot_t *snap) {
    if (snap == NULL) {
        return true;
    }
    if (snap->state == MIRADITA_STATE_STALE) {
        return true;
    }
    if (snap->has_age && snap->stale_after_s > 0 && snap->age_s > snap->stale_after_s) {
        return true;
    }
    return false;
}

const char *miradita_eink_provenance_badge(miradita_provenance_t prov) {
    switch (prov) {
        case MIRADITA_PROVENANCE_SYNTHETIC: return "SYN";
        case MIRADITA_PROVENANCE_LIVE:      return "LIVE";
        case MIRADITA_PROVENANCE_UNKNOWN:
        default:                            return "UNK";
    }
}

const char *miradita_eink_parse_error_str(miradita_parse_error_t err) {
    switch (err) {
        case MIRADITA_PARSE_OK:            return "OK";
        case MIRADITA_PARSE_ERR_EMPTY:     return "EMPTY BODY";
        case MIRADITA_PARSE_ERR_TOO_LARGE: return "BODY TOO LARGE";
        case MIRADITA_PARSE_ERR_SYNTAX:    return "INVALID JSON";
        case MIRADITA_PARSE_ERR_SCHEMA:    return "MISSING HOSTS";
        default:                           return "PARSE ERROR";
    }
}
