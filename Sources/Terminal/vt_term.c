#include "vt_term.h"

#include <ctype.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define VT_MAX_PARAMS     32
#define VT_MAX_SUBPARAMS  16
#define VT_MAX_INT        4
#define VT_OSC_MAX        4096

typedef enum {
    ST_GROUND = 0,
    ST_ESC,
    ST_ESC_INT,
    ST_CSI_ENTRY,
    ST_CSI_PARAM,
    ST_CSI_INT,
    ST_CSI_IGNORE,
    ST_OSC_STRING,
    ST_SOS_PM_APC,
} vt_state_t;

typedef struct {
    vt_cell_t *cells;
    bool wrapped;
    bool dirty;
} vt_line_t;

typedef struct {
    int vals[VT_MAX_SUBPARAMS];
    bool has_val[VT_MAX_SUBPARAMS];
    int count;
} vt_param_t;

typedef struct {
    int x;
    int y;
    uint32_t fg;
    uint32_t bg;
    uint16_t attrs;
    int gl;
    char charsets[4];
    bool origin_mode;
    bool auto_wrap;
    bool pending_wrap;
} vt_saved_cursor_t;

struct vt_term {
    pthread_mutex_t lock;
    vt_callbacks_t cb;

    int cols;
    int rows;

    vt_line_t *pri_lines;
    vt_line_t *alt_lines;
    vt_line_t *active;
    bool on_alt;

    vt_line_t *sb_lines;
    int sb_max;
    int sb_head;
    int sb_count;
    int sb_offset;

    int scroll_top;
    int scroll_bot;

    bool *tabs;

    int cur_x;
    int cur_y;
    bool pending_wrap;
    uint32_t cur_fg;
    uint32_t cur_bg;
    uint16_t cur_attrs;
    uint32_t last_cp;

    vt_saved_cursor_t saved_pri;
    vt_saved_cursor_t saved_alt;

    char charsets[4];
    int gl;
    int single_shift;

    bool auto_wrap;
    bool origin_mode;
    bool insert_mode;
    bool newline_mode;
    bool cursor_visible;
    bool cursor_blink;
    vt_cursor_style_t cursor_style;
    bool reverse_video;
    bool app_cursor_keys;
    bool bracketed_paste;
    bool sync_output;
    vt_mouse_mode_t mouse_mode;
    bool mouse_sgr;
    bool all_dirty;
    bool any_dirty;

    vt_state_t state;
    char intermediates[VT_MAX_INT];
    int n_int;
    vt_param_t params[VT_MAX_PARAMS];
    int n_params;

    char osc_buf[VT_OSC_MAX];
    size_t osc_len;
    bool osc_esc;

    bool dcs_esc;

    uint32_t utf8_cp;
    int utf8_rem;

    char title[512];
    char icon_title[512];
};

static int b64_val(unsigned char c) {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
}

static size_t b64_decode(const char *src, size_t len, char *dst, size_t dst_cap) {
    size_t out = 0;
    uint32_t acc = 0;
    int bits = 0;
    for (size_t i = 0; i < len; i++) {
        unsigned char c = (unsigned char)src[i];
        if (c == '=') break;
        int v = b64_val(c);
        if (v < 0) continue;
        acc = (acc << 6) | (uint32_t)v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            if (out < dst_cap)
                dst[out++] = (char)((acc >> bits) & 0xFF);
        }
    }
    return out;
}

static bool is_combining(uint32_t cp) {
    return (cp >= 0x0300 && cp <= 0x036F) ||
           (cp >= 0x0483 && cp <= 0x0489) ||
           (cp >= 0x0591 && cp <= 0x05BD) ||
           (cp == 0x05BF || cp == 0x05C1 || cp == 0x05C2 || cp == 0x05C4 || cp == 0x05C5 || cp == 0x05C7) ||
           (cp >= 0x0610 && cp <= 0x061A) ||
           (cp >= 0x064B && cp <= 0x065F) ||
           (cp == 0x0670) ||
           (cp >= 0x06D6 && cp <= 0x06DC) ||
           (cp >= 0x06DF && cp <= 0x06E4) ||
           (cp >= 0x06E7 && cp <= 0x06E8) ||
           (cp >= 0x06EA && cp <= 0x06ED) ||
           (cp >= 0x1AB0 && cp <= 0x1AFF) ||
           (cp >= 0x1DC0 && cp <= 0x1DFF) ||
           (cp >= 0x200B && cp <= 0x200F) ||
           (cp >= 0x20D0 && cp <= 0x20FF) ||
           (cp >= 0xFE00 && cp <= 0xFE0F) ||
           (cp >= 0xFE20 && cp <= 0xFE2F) ||
           (cp == 0xFEFF);
}

static bool is_wide(uint32_t cp) {
    return (cp >= 0x1100 && cp <= 0x115F) ||
           (cp == 0x2329 || cp == 0x232A) ||
           (cp >= 0x2E80 && cp <= 0x303E) ||
           (cp >= 0x3040 && cp <= 0xA4CF) ||
           (cp >= 0xAC00 && cp <= 0xD7A3) ||
           (cp >= 0xF900 && cp <= 0xFAFF) ||
           (cp >= 0xFE10 && cp <= 0xFE19) ||
           (cp >= 0xFE30 && cp <= 0xFE6F) ||
           (cp >= 0xFF00 && cp <= 0xFF60) ||
           (cp >= 0xFFE0 && cp <= 0xFFE6) ||
           (cp >= 0x1F300 && cp <= 0x1F64F) ||
           (cp >= 0x1F680 && cp <= 0x1F6FF) ||
           (cp >= 0x1F900 && cp <= 0x1F9FF) ||
           (cp >= 0x20000 && cp <= 0x2FFFD) ||
           (cp >= 0x30000 && cp <= 0x3FFFD);
}

int vt_wcwidth(uint32_t cp) {
    if (cp == 0) return 0;
    if (cp < 0x20 || (cp >= 0x7F && cp < 0xA0)) return 0;
    if (is_combining(cp)) return 0;
    if (is_wide(cp)) return 2;
    return 1;
}

static uint32_t map_dec_special(uint32_t cp) {
    static const uint32_t tbl[32] = {
        0x00A0, 0x25C6, 0x2592, 0x2409, 0x240C, 0x240D, 0x240A, 0x00B0, /* `_abcdef */
        0x00B1, 0x2424, 0x240B, 0x2518, 0x2510, 0x250C, 0x2514, 0x253C, /* ghijklmno */
        0x23BA, 0x23BB, 0x2500, 0x23BC, 0x23BD, 0x251C, 0x2524, 0x2534, /* pqrstuvw */
        0x252C, 0x2502, 0x2264, 0x2265, 0x03C0, 0x2260, 0x00A3, 0x00B7, /* xyz{|}~  */
    };
    if (cp >= 0x5F && cp <= 0x7E)
        return tbl[cp - 0x5F];
    return cp;
}

static inline vt_cell_t blank_cell(uint32_t fg, uint32_t bg) {
    vt_cell_t c = { 0, fg, bg, 0, { 0, 0 } };
    return c;
}

static inline void clear_line_range(vt_line_t *ln, int start, int end, int cols,
                                    uint32_t fg, uint32_t bg, bool preserve_protected) {
    if (start < 0) start = 0;
    if (end > cols) end = cols;
    if (start >= end) return;
    if (!preserve_protected && fg == 0 && bg == 0) {
        memset(ln->cells + start, 0, (size_t)(end - start) * sizeof(vt_cell_t));
    } else {
        vt_cell_t blank = blank_cell(fg, bg);
        for (int x = start; x < end; x++) {
            if (preserve_protected && (ln->cells[x].attrs & VT_ATTR_PROTECTED))
                continue;
            ln->cells[x] = blank;
        }
    }
    ln->dirty = true;
}

static void free_line_cells(vt_line_t *lines, int count) {
    if (!lines) return;
    for (int i = 0; i < count; i++)
        free(lines[i].cells);
    free(lines);
}

static vt_line_t *alloc_lines(int rows, int cols, uint32_t fg, uint32_t bg) {
    vt_line_t *lines = (vt_line_t *)calloc((size_t)rows, sizeof(vt_line_t));
    if (!lines) return NULL;
    for (int r = 0; r < rows; r++) {
        lines[r].cells = (vt_cell_t *)calloc((size_t)cols, sizeof(vt_cell_t));
        if (!lines[r].cells) {
            free_line_cells(lines, rows);
            return NULL;
        }
        clear_line_range(&lines[r], 0, cols, cols, fg, bg, false);
    }
    return lines;
}

static void init_tabs(vt_term_t *t) {
    for (int x = 0; x < t->cols; x++)
        t->tabs[x] = (x > 0 && (x % 8) == 0);
}

static void mark_row_dirty(vt_term_t *t, int y) {
    if (y >= 0 && y < t->rows) {
        t->active[y].dirty = true;
        t->any_dirty = true;
    }
}

void vt_term_mark_all_dirty(vt_term_t *t) {
    for (int y = 0; y < t->rows; y++)
        t->active[y].dirty = true;
    t->all_dirty = true;
    t->any_dirty = true;
}

static void write_pty(vt_term_t *t, const char *data, size_t len) {
    if (t->cb.write_pty && len > 0)
        t->cb.write_pty(t->cb.ctx, data, len);
}

static void write_pty_str(vt_term_t *t, const char *s) {
    write_pty(t, s, strlen(s));
}

static void save_cursor(vt_term_t *t, vt_saved_cursor_t *s) {
    s->x = t->cur_x;
    s->y = t->cur_y;
    s->fg = t->cur_fg;
    s->bg = t->cur_bg;
    s->attrs = t->cur_attrs;
    s->gl = t->gl;
    memcpy(s->charsets, t->charsets, sizeof(t->charsets));
    s->origin_mode = t->origin_mode;
    s->auto_wrap = t->auto_wrap;
    s->pending_wrap = t->pending_wrap;
}

static void restore_cursor(vt_term_t *t, const vt_saved_cursor_t *s) {
    t->cur_x = s->x;
    t->cur_y = s->y;
    if (t->cur_x < 0) t->cur_x = 0;
    if (t->cur_x >= t->cols) t->cur_x = t->cols - 1;
    if (t->cur_y < 0) t->cur_y = 0;
    if (t->cur_y >= t->rows) t->cur_y = t->rows - 1;
    t->cur_fg = s->fg;
    t->cur_bg = s->bg;
    t->cur_attrs = s->attrs;
    t->gl = s->gl;
    memcpy(t->charsets, s->charsets, sizeof(t->charsets));
    t->origin_mode = s->origin_mode;
    t->auto_wrap = s->auto_wrap;
    t->pending_wrap = s->pending_wrap;
    t->single_shift = 0;
}

/* Steals src->cells if dst already has a slot or src is owned; returns recycled buffer. */
static vt_cell_t *push_scrollback_swap(vt_term_t *t, vt_cell_t *src_cells, bool wrapped) {
    vt_line_t *dst = &t->sb_lines[t->sb_head];
    vt_cell_t *recycled = dst->cells;
    dst->cells = src_cells;
    dst->wrapped = wrapped;
    dst->dirty = true;
    if (!recycled) {
        recycled = (vt_cell_t *)malloc((size_t)t->cols * sizeof(vt_cell_t));
    }
    t->sb_head = (t->sb_head + 1) % t->sb_max;
    if (t->sb_count < t->sb_max)
        t->sb_count++;
    if (t->sb_offset > 0 && t->sb_offset < t->sb_count)
        t->sb_offset++;
    return recycled;
}

static void push_scrollback_copy(vt_term_t *t, const vt_cell_t *cells, int copy_cols, bool wrapped) {
    if (t->sb_max <= 0 || t->on_alt) return;
    vt_line_t *dst = &t->sb_lines[t->sb_head];
    if (!dst->cells) {
        dst->cells = (vt_cell_t *)malloc((size_t)t->cols * sizeof(vt_cell_t));
    }
    if (dst->cells) {
        if (copy_cols < t->cols) {
            memset(dst->cells + copy_cols, 0, (size_t)(t->cols - copy_cols) * sizeof(vt_cell_t));
        }
        memcpy(dst->cells, cells, (size_t)copy_cols * sizeof(vt_cell_t));
        dst->wrapped = wrapped;
        dst->dirty = true;
    }
    t->sb_head = (t->sb_head + 1) % t->sb_max;
    if (t->sb_count < t->sb_max)
        t->sb_count++;
    if (t->sb_offset > 0 && t->sb_offset < t->sb_count)
        t->sb_offset++;
}

static bool line_is_empty(const vt_line_t *ln, int cols) {
    for (int x = 0; x < cols; x++) {
        if (ln->cells[x].cp != 0 && ln->cells[x].cp != ' ')
            return false;
    }
    return true;
}

static void push_screen_to_scrollback(vt_term_t *t) {
    if (t->on_alt || t->sb_max <= 0) return;
    int last = -1;
    for (int r = t->rows - 1; r >= 0; r--) {
        if (!line_is_empty(&t->active[r], t->cols)) {
            last = r;
            break;
        }
    }
    for (int r = 0; r <= last; r++) {
        push_scrollback_copy(t, t->active[r].cells, t->cols, t->active[r].wrapped);
    }
}

static void scroll_up_region(vt_term_t *t, int top, int bot, int n) {
    if (top < 0) top = 0;
    if (bot >= t->rows) bot = t->rows - 1;
    if (top > bot || n <= 0) return;
    int height = bot - top + 1;
    if (n > height) n = height;

    bool to_sb = (!t->on_alt && t->sb_max > 0 && top == 0 && bot == t->rows - 1);
    for (int i = 0; i < n; i++) {
        vt_cell_t *recycled = t->active[top].cells;
        if (to_sb) {
            recycled = push_scrollback_swap(t, recycled, t->active[top].wrapped);
        }
        for (int r = top; r < bot; r++) {
            t->active[r] = t->active[r + 1];
            t->active[r].dirty = true;
        }
        t->active[bot].cells = recycled;
        t->active[bot].wrapped = false;
        if (recycled) {
            clear_line_range(&t->active[bot], 0, t->cols, t->cols, VT_COLOR_DEFAULT, t->cur_bg, false);
        }
    }
    t->any_dirty = true;
}

static void scroll_down_region(vt_term_t *t, int top, int bot, int n) {
    if (top < 0) top = 0;
    if (bot >= t->rows) bot = t->rows - 1;
    if (top > bot || n <= 0) return;
    int height = bot - top + 1;
    if (n > height) n = height;

    for (int i = 0; i < n; i++) {
        vt_cell_t *recycled = t->active[bot].cells;
        for (int r = bot; r > top; r--) {
            t->active[r] = t->active[r - 1];
            t->active[r].dirty = true;
        }
        t->active[top].cells = recycled;
        t->active[top].wrapped = false;
        clear_line_range(&t->active[top], 0, t->cols, t->cols, VT_COLOR_DEFAULT, t->cur_bg, false);
    }
    t->any_dirty = true;
}

static void linefeed(vt_term_t *t) {
    t->pending_wrap = false;
    if (t->cur_y == t->scroll_bot) {
        scroll_up_region(t, t->scroll_top, t->scroll_bot, 1);
    } else if (t->cur_y < t->rows - 1) {
        t->cur_y++;
    }
}

static void reverse_index(vt_term_t *t) {
    t->pending_wrap = false;
    if (t->cur_y == t->scroll_top) {
        scroll_down_region(t, t->scroll_top, t->scroll_bot, 1);
    } else if (t->cur_y > 0) {
        t->cur_y--;
    }
}

static void move_cursor(vt_term_t *t, int x, int y) {
    t->pending_wrap = false;
    int min_y = t->origin_mode ? t->scroll_top : 0;
    int max_y = t->origin_mode ? t->scroll_bot : (t->rows - 1);
    if (x < 0) x = 0;
    if (x >= t->cols) x = t->cols - 1;
    if (y < min_y) y = min_y;
    if (y > max_y) y = max_y;
    t->cur_x = x;
    t->cur_y = y;
}

static void switch_alt_screen(vt_term_t *t, bool to_alt, bool clear_alt) {
    if (to_alt && !t->on_alt) {
        t->on_alt = true;
        t->active = t->alt_lines;
        t->sb_offset = 0;
        if (clear_alt) {
            for (int r = 0; r < t->rows; r++) {
                t->active[r].wrapped = false;
                clear_line_range(&t->active[r], 0, t->cols, t->cols,
                                 VT_COLOR_DEFAULT, VT_COLOR_DEFAULT, false);
            }
        }
        vt_term_mark_all_dirty(t);
    } else if (!to_alt && t->on_alt) {
        t->on_alt = false;
        t->active = t->pri_lines;
        vt_term_mark_all_dirty(t);
    }
}

static void clear_params(vt_term_t *t) {
    t->n_params = 0;
    t->n_int = 0;
    memset(&t->params[0], 0, sizeof(t->params[0]));
}

static int param_val(const vt_term_t *t, int idx, int def) {
    if (idx >= t->n_params) return def;
    if (!t->params[idx].has_val[0] || t->params[idx].vals[0] == 0) return def;
    return t->params[idx].vals[0];
}

static int param_raw(const vt_term_t *t, int idx, int def) {
    if (idx >= t->n_params) return def;
    if (!t->params[idx].has_val[0]) return def;
    return t->params[idx].vals[0];
}

static void parse_extended_color(const vt_term_t *t, int *i, bool is_fg) {
    const vt_param_t *p = &t->params[*i];
    uint32_t color = VT_COLOR_DEFAULT;
    bool got = false;

    if (p->count >= 2 && p->vals[1] == 5) {
        /* Colon form: 38:5:N */
        if (p->count >= 3 && p->has_val[2]) {
            color = VT_COLOR_MAKE_INDEX(p->vals[2]);
            got = true;
        }
    } else if (p->count >= 2 && p->vals[1] == 2) {
        /* Colon form: 38:2::R:G:B or 38:2:R:G:B */
        int base = (p->count >= 6) ? 3 : 2;
        if (p->count >= base + 3) {
            int r = p->has_val[base] ? p->vals[base] : 0;
            int g = p->has_val[base + 1] ? p->vals[base + 1] : 0;
            int b = p->has_val[base + 2] ? p->vals[base + 2] : 0;
            if (r > 255) r = 255;
            if (g > 255) g = 255;
            if (b > 255) b = 255;
            color = VT_COLOR_MAKE_RGB(r, g, b);
            got = true;
        }
    } else if (*i + 1 < t->n_params) {
        /* Semicolon form */
        int mode = param_raw(t, *i + 1, -1);
        if (mode == 5 && *i + 2 < t->n_params) {
            int idx = param_raw(t, *i + 2, 0);
            color = VT_COLOR_MAKE_INDEX(idx);
            *i += 2;
            got = true;
        } else if (mode == 2 && *i + 4 < t->n_params) {
            int r = param_raw(t, *i + 2, 0);
            int g = param_raw(t, *i + 3, 0);
            int b = param_raw(t, *i + 4, 0);
            if (r < 0) r = 0;
            if (r > 255) r = 255;
            if (g < 0) g = 0;
            if (g > 255) g = 255;
            if (b < 0) b = 0;
            if (b > 255) b = 255;
            color = VT_COLOR_MAKE_RGB(r, g, b);
            *i += 4;
            got = true;
        }
    }

    if (got) {
        if (is_fg)
            ((vt_term_t *)t)->cur_fg = color;
        else
            ((vt_term_t *)t)->cur_bg = color;
    }
}

static void handle_sgr(vt_term_t *t) {
    if (t->n_params == 0) {
        t->cur_fg = VT_COLOR_DEFAULT;
        t->cur_bg = VT_COLOR_DEFAULT;
        t->cur_attrs = 0;
        return;
    }

    for (int i = 0; i < t->n_params; i++) {
        int v = t->params[i].has_val[0] ? t->params[i].vals[0] : 0;
        switch (v) {
            case 0:
                t->cur_fg = VT_COLOR_DEFAULT;
                t->cur_bg = VT_COLOR_DEFAULT;
                t->cur_attrs = 0;
                break;
            case 1: t->cur_attrs |= VT_ATTR_BOLD; break;
            case 2: t->cur_attrs |= VT_ATTR_DIM; break;
            case 3: t->cur_attrs |= VT_ATTR_ITALIC; break;
            case 4:
                if (t->params[i].count >= 2) {
                    int st = t->params[i].vals[1];
                    t->cur_attrs &= (uint16_t)~(VT_ATTR_UNDERLINE | VT_ATTR_UNDERLINE_DBL);
                    if (st == 2) t->cur_attrs |= VT_ATTR_UNDERLINE_DBL;
                    else if (st != 0) t->cur_attrs |= VT_ATTR_UNDERLINE;
                } else {
                    t->cur_attrs = (uint16_t)((t->cur_attrs & ~VT_ATTR_UNDERLINE_DBL) | VT_ATTR_UNDERLINE);
                }
                break;
            case 5:
            case 6: t->cur_attrs |= VT_ATTR_BLINK; break;
            case 7: t->cur_attrs |= VT_ATTR_INVERSE; break;
            case 8: t->cur_attrs |= VT_ATTR_INVISIBLE; break;
            case 9: t->cur_attrs |= VT_ATTR_STRIKE; break;
            case 21: t->cur_attrs |= VT_ATTR_UNDERLINE_DBL; break;
            case 22: t->cur_attrs &= (uint16_t)~(VT_ATTR_BOLD | VT_ATTR_DIM); break;
            case 23: t->cur_attrs &= (uint16_t)~VT_ATTR_ITALIC; break;
            case 24: t->cur_attrs &= (uint16_t)~(VT_ATTR_UNDERLINE | VT_ATTR_UNDERLINE_DBL); break;
            case 25: t->cur_attrs &= (uint16_t)~VT_ATTR_BLINK; break;
            case 27: t->cur_attrs &= (uint16_t)~VT_ATTR_INVERSE; break;
            case 28: t->cur_attrs &= (uint16_t)~VT_ATTR_INVISIBLE; break;
            case 29: t->cur_attrs &= (uint16_t)~VT_ATTR_STRIKE; break;
            case 30: case 31: case 32: case 33:
            case 34: case 35: case 36: case 37:
                t->cur_fg = VT_COLOR_MAKE_INDEX(v - 30);
                break;
            case 38:
                parse_extended_color(t, &i, true);
                break;
            case 39:
                t->cur_fg = VT_COLOR_DEFAULT;
                break;
            case 40: case 41: case 42: case 43:
            case 44: case 45: case 46: case 47:
                t->cur_bg = VT_COLOR_MAKE_INDEX(v - 40);
                break;
            case 48:
                parse_extended_color(t, &i, false);
                break;
            case 49:
                t->cur_bg = VT_COLOR_DEFAULT;
                break;
            case 90: case 91: case 92: case 93:
            case 94: case 95: case 96: case 97:
                t->cur_fg = VT_COLOR_MAKE_INDEX((v - 90) + 8);
                break;
            case 100: case 101: case 102: case 103:
            case 104: case 105: case 106: case 107:
                t->cur_bg = VT_COLOR_MAKE_INDEX((v - 100) + 8);
                break;
            default:
                break;
        }
    }
}

static void set_dec_mode(vt_term_t *t, int mode, bool on) {
    switch (mode) {
        case 1: t->app_cursor_keys = on; break;
        case 3:
            /* DECCOLM: clear screen and reset margins */
            for (int r = 0; r < t->rows; r++) {
                t->active[r].wrapped = false;
                clear_line_range(&t->active[r], 0, t->cols, t->cols,
                                 VT_COLOR_DEFAULT, t->cur_bg, false);
            }
            t->scroll_top = 0;
            t->scroll_bot = t->rows - 1;
            move_cursor(t, 0, 0);
            t->any_dirty = true;
            break;
        case 5:
            if (t->reverse_video != on) {
                t->reverse_video = on;
                vt_term_mark_all_dirty(t);
            }
            break;
        case 6:
            t->origin_mode = on;
            move_cursor(t, 0, on ? t->scroll_top : 0);
            break;
        case 7: t->auto_wrap = on; break;
        case 12: t->cursor_blink = on; break;
        case 25:
            if (t->cursor_visible != on) {
                t->cursor_visible = on;
                mark_row_dirty(t, t->cur_y);
            }
            break;
        case 47:
            switch_alt_screen(t, on, false);
            break;
        case 66: break;
        case 1000:
            t->mouse_mode = on ? VT_MOUSE_NORMAL : VT_MOUSE_NONE;
            break;
        case 1002:
            t->mouse_mode = on ? VT_MOUSE_BUTTON : VT_MOUSE_NONE;
            break;
        case 1003:
            t->mouse_mode = on ? VT_MOUSE_ANY : VT_MOUSE_NONE;
            break;
        case 1006: t->mouse_sgr = on; break;
        case 1047:
            if (on) switch_alt_screen(t, true, false);
            else {
                for (int r = 0; r < t->rows; r++)
                    clear_line_range(&t->active[r], 0, t->cols, t->cols,
                                     VT_COLOR_DEFAULT, VT_COLOR_DEFAULT, false);
                switch_alt_screen(t, false, false);
            }
            break;
        case 1048:
            if (on) save_cursor(t, t->on_alt ? &t->saved_alt : &t->saved_pri);
            else restore_cursor(t, t->on_alt ? &t->saved_alt : &t->saved_pri);
            break;
        case 1049:
            if (on) {
                save_cursor(t, &t->saved_pri);
                switch_alt_screen(t, true, true);
                move_cursor(t, 0, 0);
            } else {
                switch_alt_screen(t, false, false);
                restore_cursor(t, &t->saved_pri);
            }
            break;
        case 2004: t->bracketed_paste = on; break;
        case 2026:
            t->sync_output = on;
            if (!on) t->any_dirty = true;
            break;
        default:
            break;
    }
}

static void handle_print(vt_term_t *t, uint32_t cp);

static void handle_csi(vt_term_t *t, unsigned char final) {
    bool is_priv = (t->n_int == 1 && t->intermediates[0] == '?');
    bool is_gt   = (t->n_int == 1 && t->intermediates[0] == '>');
    bool is_sp   = (t->n_int == 1 && t->intermediates[0] == ' ');
    bool is_bang = (t->n_int == 1 && t->intermediates[0] == '!');

    if (is_sp && final == 'q') {
        int style = param_raw(t, 0, 0);
        switch (style) {
            case 0: t->cursor_style = VT_CURSOR_BLOCK; t->cursor_blink = true; break;
            case 1: t->cursor_style = VT_CURSOR_BLOCK; t->cursor_blink = true; break;
            case 2: t->cursor_style = VT_CURSOR_BLOCK; t->cursor_blink = false; break;
            case 3: t->cursor_style = VT_CURSOR_UNDERLINE; t->cursor_blink = true; break;
            case 4: t->cursor_style = VT_CURSOR_UNDERLINE; t->cursor_blink = false; break;
            case 5: t->cursor_style = VT_CURSOR_BAR; t->cursor_blink = true; break;
            case 6: t->cursor_style = VT_CURSOR_BAR; t->cursor_blink = false; break;
            default: break;
        }
        mark_row_dirty(t, t->cur_y);
        return;
    }

    if (is_bang && final == 'p') {
        vt_term_reset(t, false);
        return;
    }

    if (is_gt && final == 'c') {
        /* DA2: VT220/xterm */
        write_pty_str(t, "\x1b[>1;279;0c");
        return;
    }

    if (is_priv) {
        if (final == 'h' || final == 'l') {
            bool on = (final == 'h');
            for (int i = 0; i < t->n_params; i++)
                set_dec_mode(t, param_raw(t, i, 0), on);
        }
        return;
    }

    if (t->n_int != 0)
        return;

    int n;
    switch (final) {
        case '@': /* ICH */
            n = param_val(t, 0, 1);
            if (n > t->cols - t->cur_x) n = t->cols - t->cur_x;
            for (int x = t->cols - 1; x >= t->cur_x + n; x--)
                t->active[t->cur_y].cells[x] = t->active[t->cur_y].cells[x - n];
            clear_line_range(&t->active[t->cur_y], t->cur_x, t->cur_x + n, t->cols,
                             VT_COLOR_DEFAULT, t->cur_bg, false);
            t->pending_wrap = false;
            mark_row_dirty(t, t->cur_y);
            break;
        case 'A': /* CUU */
            n = param_val(t, 0, 1);
            t->pending_wrap = false;
            {
                int old_y = t->cur_y;
                t->cur_y -= n;
                int limit = (old_y >= t->scroll_top) ? t->scroll_top : 0;
                if (t->cur_y < limit) t->cur_y = limit;
            }
            break;
        case 'B': /* CUD */
            n = param_val(t, 0, 1);
            t->pending_wrap = false;
            {
                int old_y = t->cur_y;
                t->cur_y += n;
                int limit = (old_y <= t->scroll_bot) ? t->scroll_bot : (t->rows - 1);
                if (t->cur_y > limit) t->cur_y = limit;
            }
            break;
        case 'C': /* CUF */
        case 'a': /* HPR */
            n = param_val(t, 0, 1);
            t->pending_wrap = false;
            t->cur_x += n;
            if (t->cur_x >= t->cols) t->cur_x = t->cols - 1;
            break;
        case 'D': /* CUB */
            n = param_val(t, 0, 1);
            t->pending_wrap = false;
            t->cur_x -= n;
            if (t->cur_x < 0) t->cur_x = 0;
            break;
        case 'E': /* CNL */
            n = param_val(t, 0, 1);
            t->pending_wrap = false;
            t->cur_x = 0;
            t->cur_y += n;
            if (t->cur_y >= t->rows) t->cur_y = t->rows - 1;
            break;
        case 'F': /* CPL */
            n = param_val(t, 0, 1);
            t->pending_wrap = false;
            t->cur_x = 0;
            t->cur_y -= n;
            if (t->cur_y < 0) t->cur_y = 0;
            break;
        case 'G': /* CHA */
        case '`': /* HPA */
            n = param_val(t, 0, 1);
            move_cursor(t, n - 1, t->cur_y);
            break;
        case 'H': /* CUP */
        case 'f': /* HVP */
        {
            int r = param_val(t, 0, 1) - 1;
            int c = param_val(t, 1, 1) - 1;
            if (t->origin_mode) r += t->scroll_top;
            move_cursor(t, c, r);
            break;
        }
        case 'I': /* CHT */
            n = param_val(t, 0, 1);
            t->pending_wrap = false;
            while (n-- > 0 && t->cur_x < t->cols - 1) {
                t->cur_x++;
                while (t->cur_x < t->cols - 1 && !t->tabs[t->cur_x])
                    t->cur_x++;
            }
            break;
        case 'J': /* ED */
        {
            int mode = param_raw(t, 0, 0);
            t->pending_wrap = false;
            if (mode == 0) {
                clear_line_range(&t->active[t->cur_y], t->cur_x, t->cols, t->cols,
                                 VT_COLOR_DEFAULT, t->cur_bg, false);
                for (int r = t->cur_y + 1; r < t->rows; r++) {
                    t->active[r].wrapped = false;
                    clear_line_range(&t->active[r], 0, t->cols, t->cols,
                                     VT_COLOR_DEFAULT, t->cur_bg, false);
                }
            } else if (mode == 1) {
                for (int r = 0; r < t->cur_y; r++) {
                    t->active[r].wrapped = false;
                    clear_line_range(&t->active[r], 0, t->cols, t->cols,
                                     VT_COLOR_DEFAULT, t->cur_bg, false);
                }
                clear_line_range(&t->active[t->cur_y], 0, t->cur_x + 1, t->cols,
                                 VT_COLOR_DEFAULT, t->cur_bg, false);
            } else if (mode == 2) {
                /* Save visible lines into scrollback on primary screen (clear -x / Ctrl-L) */
                push_screen_to_scrollback(t);
                for (int r = 0; r < t->rows; r++) {
                    t->active[r].wrapped = false;
                    clear_line_range(&t->active[r], 0, t->cols, t->cols,
                                     VT_COLOR_DEFAULT, t->cur_bg, false);
                }
            } else if (mode == 3) {
                vt_term_clear_scrollback(t);
            }
            t->any_dirty = true;
            break;
        }
        case 'K': /* EL */
        {
            int mode = param_raw(t, 0, 0);
            t->pending_wrap = false;
            if (mode == 0)
                clear_line_range(&t->active[t->cur_y], t->cur_x, t->cols, t->cols,
                                 VT_COLOR_DEFAULT, t->cur_bg, false);
            else if (mode == 1)
                clear_line_range(&t->active[t->cur_y], 0, t->cur_x + 1, t->cols,
                                 VT_COLOR_DEFAULT, t->cur_bg, false);
            else if (mode == 2)
                clear_line_range(&t->active[t->cur_y], 0, t->cols, t->cols,
                                 VT_COLOR_DEFAULT, t->cur_bg, false);
            mark_row_dirty(t, t->cur_y);
            break;
        }
        case 'L': /* IL */
            if (t->cur_y >= t->scroll_top && t->cur_y <= t->scroll_bot) {
                scroll_down_region(t, t->cur_y, t->scroll_bot, param_val(t, 0, 1));
                t->pending_wrap = false;
            }
            break;
        case 'M': /* DL */
            if (t->cur_y >= t->scroll_top && t->cur_y <= t->scroll_bot) {
                scroll_up_region(t, t->cur_y, t->scroll_bot, param_val(t, 0, 1));
                t->pending_wrap = false;
            }
            break;
        case 'P': /* DCH */
            n = param_val(t, 0, 1);
            if (n > t->cols - t->cur_x) n = t->cols - t->cur_x;
            for (int x = t->cur_x; x < t->cols - n; x++)
                t->active[t->cur_y].cells[x] = t->active[t->cur_y].cells[x + n];
            clear_line_range(&t->active[t->cur_y], t->cols - n, t->cols, t->cols,
                             VT_COLOR_DEFAULT, t->cur_bg, false);
            t->pending_wrap = false;
            mark_row_dirty(t, t->cur_y);
            break;
        case 'S': /* SU */
            scroll_up_region(t, t->scroll_top, t->scroll_bot, param_val(t, 0, 1));
            break;
        case 'T': /* SD */
            scroll_down_region(t, t->scroll_top, t->scroll_bot, param_val(t, 0, 1));
            break;
        case 'X': /* ECH */
            n = param_val(t, 0, 1);
            clear_line_range(&t->active[t->cur_y], t->cur_x, t->cur_x + n, t->cols,
                             VT_COLOR_DEFAULT, t->cur_bg, false);
            t->pending_wrap = false;
            mark_row_dirty(t, t->cur_y);
            break;
        case 'Z': /* CBT */
            n = param_val(t, 0, 1);
            t->pending_wrap = false;
            while (n-- > 0 && t->cur_x > 0) {
                t->cur_x--;
                while (t->cur_x > 0 && !t->tabs[t->cur_x])
                    t->cur_x--;
            }
            break;
        case 'b': /* REP */
            n = param_val(t, 0, 1);
            if (n > 10000) n = 10000;
            if (t->last_cp >= 0x20) {
                for (int i = 0; i < n; i++)
                    handle_print(t, t->last_cp);
            }
            break;
        case 'c': /* DA1 */
            if (param_raw(t, 0, 0) == 0)
                write_pty_str(t, "\x1b[?62;22c");
            break;
        case 'd': /* VPA */
            n = param_val(t, 0, 1) - 1;
            if (t->origin_mode) n += t->scroll_top;
            move_cursor(t, t->cur_x, n);
            break;
        case 'e': /* VPR */
            n = param_val(t, 0, 1);
            move_cursor(t, t->cur_x, t->cur_y + n);
            break;
        case 'g': /* TBC */
        {
            int mode = param_raw(t, 0, 0);
            if (mode == 0) t->tabs[t->cur_x] = false;
            else if (mode == 3) memset(t->tabs, 0, (size_t)t->cols * sizeof(bool));
            break;
        }
        case 'h': /* SM */
        case 'l': /* RM */
        {
            bool on = (final == 'h');
            for (int i = 0; i < t->n_params; i++) {
                int m = param_raw(t, i, 0);
                if (m == 4) t->insert_mode = on;
                else if (m == 20) t->newline_mode = on;
            }
            break;
        }
        case 'm': /* SGR */
            handle_sgr(t);
            break;
        case 'n': /* DSR */
        {
            int mode = param_raw(t, 0, 0);
            if (mode == 5) {
                write_pty_str(t, "\x1b[0n");
            } else if (mode == 6) {
                char resp[64];
                int ry = t->origin_mode ? (t->cur_y - t->scroll_top + 1) : (t->cur_y + 1);
                int rx = t->cur_x + 1;
                int len = snprintf(resp, sizeof(resp), "\x1b[%d;%dR", ry, rx);
                if (len > 0) write_pty(t, resp, (size_t)len);
            }
            break;
        }
        case 'r': /* DECSTBM */
        {
            int top = param_val(t, 0, 1) - 1;
            int bot = param_val(t, 1, t->rows) - 1;
            if (top < 0) top = 0;
            if (bot >= t->rows) bot = t->rows - 1;
            if (top < bot) {
                t->scroll_top = top;
                t->scroll_bot = bot;
                move_cursor(t, 0, t->origin_mode ? top : 0);
            }
            break;
        }
        case 's':
            save_cursor(t, t->on_alt ? &t->saved_alt : &t->saved_pri);
            break;
        case 'u':
            restore_cursor(t, t->on_alt ? &t->saved_alt : &t->saved_pri);
            break;
        default:
            break;
    }
}

static bool parse_hex_color(const char *s, uint8_t *r, uint8_t *g, uint8_t *b) {
    if (strncmp(s, "rgb:", 4) == 0) {
        const char *p = s + 4;
        unsigned rv = 0, gv = 0, bv = 0;
        int rl = 0, gl = 0, bl = 0;
        while (isxdigit((unsigned char)*p)) { rv = (rv << 4) | (unsigned)(isdigit((unsigned char)*p) ? *p - '0' : (tolower((unsigned char)*p) - 'a' + 10)); rl++; p++; }
        if (*p++ != '/') return false;
        while (isxdigit((unsigned char)*p)) { gv = (gv << 4) | (unsigned)(isdigit((unsigned char)*p) ? *p - '0' : (tolower((unsigned char)*p) - 'a' + 10)); gl++; p++; }
        if (*p++ != '/') return false;
        while (isxdigit((unsigned char)*p)) { bv = (bv << 4) | (unsigned)(isdigit((unsigned char)*p) ? *p - '0' : (tolower((unsigned char)*p) - 'a' + 10)); bl++; p++; }
        if (rl == 0 || gl == 0 || bl == 0) return false;
        *r = (uint8_t)(rl == 1 ? rv * 17 : rl == 2 ? rv : rl == 3 ? (rv >> 4) : (rv >> 8));
        *g = (uint8_t)(gl == 1 ? gv * 17 : gl == 2 ? gv : gl == 3 ? (gv >> 4) : (gv >> 8));
        *b = (uint8_t)(bl == 1 ? bv * 17 : bl == 2 ? bv : bl == 3 ? (bv >> 4) : (bv >> 8));
        return true;
    }
    if (s[0] == '#' && strlen(s + 1) == 6) {
        unsigned v = 0;
        if (sscanf(s + 1, "%6x", &v) == 1) {
            *r = (uint8_t)((v >> 16) & 0xFF);
            *g = (uint8_t)((v >> 8) & 0xFF);
            *b = (uint8_t)(v & 0xFF);
            return true;
        }
    }
    return false;
}

static void handle_osc(vt_term_t *t) {
    t->osc_buf[t->osc_len] = '\0';
    char *sep = strchr(t->osc_buf, ';');
    if (!sep) return;
    *sep = '\0';
    int code = atoi(t->osc_buf);
    const char *arg = sep + 1;

    switch (code) {
        case 0:
            strncpy(t->title, arg, sizeof(t->title) - 1);
            t->title[sizeof(t->title) - 1] = '\0';
            strncpy(t->icon_title, arg, sizeof(t->icon_title) - 1);
            t->icon_title[sizeof(t->icon_title) - 1] = '\0';
            if (t->cb.set_title) t->cb.set_title(t->cb.ctx, t->title);
            if (t->cb.set_icon_title) t->cb.set_icon_title(t->cb.ctx, t->icon_title);
            break;
        case 1:
            strncpy(t->icon_title, arg, sizeof(t->icon_title) - 1);
            t->icon_title[sizeof(t->icon_title) - 1] = '\0';
            if (t->cb.set_icon_title) t->cb.set_icon_title(t->cb.ctx, t->icon_title);
            break;
        case 2:
            strncpy(t->title, arg, sizeof(t->title) - 1);
            t->title[sizeof(t->title) - 1] = '\0';
            if (t->cb.set_title) t->cb.set_title(t->cb.ctx, t->title);
            break;
        case 4: {
            char *p = (char *)arg;
            while (p && *p) {
                char *idx_end = strchr(p, ';');
                if (!idx_end) break;
                *idx_end = '\0';
                int idx = atoi(p);
                p = idx_end + 1;
                char *val_end = strchr(p, ';');
                if (val_end) *val_end = '\0';
                if (idx >= 0 && idx < 256) {
                    if (strcmp(p, "?") == 0) {
                        uint8_t r = 0, g = 0, b = 0;
                        if (t->cb.query_color && t->cb.query_color(t->cb.ctx, 4, idx, &r, &g, &b)) {
                            char resp[64];
                            int len = snprintf(resp, sizeof(resp), "\x1b]4;%d;rgb:%02x%02x/%02x%02x/%02x%02x\x1b\\",
                                               idx, r, r, g, g, b, b);
                            if (len > 0) write_pty(t, resp, (size_t)len);
                        }
                    } else {
                        uint8_t r = 0, g = 0, b = 0;
                        if (parse_hex_color(p, &r, &g, &b) && t->cb.palette_changed) {
                            t->cb.palette_changed(t->cb.ctx, idx, VT_COLOR_MAKE_RGB(r, g, b), false);
                            vt_term_mark_all_dirty(t);
                        }
                    }
                }
                p = val_end ? val_end + 1 : NULL;
            }
            break;
        }
        case 7:
            if (t->cb.set_cwd) t->cb.set_cwd(t->cb.ctx, arg);
            break;
        case 10:
        case 11:
        case 12:
            if (strcmp(arg, "?") == 0) {
                uint8_t r = 0, g = 0, b = 0;
                if (t->cb.query_color && t->cb.query_color(t->cb.ctx, code, 0, &r, &g, &b)) {
                    char resp[64];
                    int len = snprintf(resp, sizeof(resp), "\x1b]%d;rgb:%02x%02x/%02x%02x/%02x%02x\x1b\\",
                                       code, r, r, g, g, b, b);
                    if (len > 0) write_pty(t, resp, (size_t)len);
                }
            } else {
                uint8_t r = 0, g = 0, b = 0;
                if (parse_hex_color(arg, &r, &g, &b) && t->cb.default_color_changed) {
                    t->cb.default_color_changed(t->cb.ctx, code, VT_COLOR_MAKE_RGB(r, g, b), false);
                    vt_term_mark_all_dirty(t);
                }
            }
            break;
        case 52: {
            const char *data = strchr(arg, ';');
            if (!data) break;
            char sel = (data > arg && arg[0]) ? arg[0] : 'c';
            data++;
            if (strcmp(data, "?") == 0) {
                if (t->cb.read_clipboard)
                    t->cb.read_clipboard(t->cb.ctx, sel);
                break;
            }
            size_t dlen = strlen(data);
            char *decoded = (char *)malloc(dlen + 1);
            if (decoded) {
                size_t out = b64_decode(data, dlen, decoded, dlen);
                decoded[out] = '\0';
                if (t->cb.copy_clipboard && out > 0)
                    t->cb.copy_clipboard(t->cb.ctx, decoded, out);
                free(decoded);
            }
            break;
        }
        case 104:
            if (*arg == '\0') {
                if (t->cb.palette_changed) {
                    t->cb.palette_changed(t->cb.ctx, -1, 0, true);
                    vt_term_mark_all_dirty(t);
                }
            } else {
                char *p = (char *)arg;
                while (*p) {
                    char *end = NULL;
                    long idx = strtol(p, &end, 10);
                    if (end == p) break;
                    if (idx >= 0 && idx < 256 && t->cb.palette_changed) {
                        t->cb.palette_changed(t->cb.ctx, (int)idx, 0, true);
                        vt_term_mark_all_dirty(t);
                    }
                    p = (*end == ';') ? end + 1 : end;
                }
            }
            break;
        case 110:
        case 111:
        case 112:
            if (t->cb.default_color_changed) {
                t->cb.default_color_changed(t->cb.ctx, code - 100, 0, true);
                vt_term_mark_all_dirty(t);
            }
            break;
        default:
            break;
    }
}

static void handle_control(vt_term_t *t, unsigned char c) {
    switch (c) {
        case 0x07: /* BEL */
            if (t->cb.bell) t->cb.bell(t->cb.ctx);
            break;
        case 0x08: /* BS */
            t->pending_wrap = false;
            if (t->cur_x > 0) t->cur_x--;
            break;
        case 0x09: /* HT */
            t->pending_wrap = false;
            if (t->cur_x < t->cols - 1) {
                t->cur_x++;
                while (t->cur_x < t->cols - 1 && !t->tabs[t->cur_x])
                    t->cur_x++;
            }
            break;
        case 0x0A: /* LF */
        case 0x0B: /* VT */
        case 0x0C: /* FF */
            linefeed(t);
            if (t->newline_mode) t->cur_x = 0;
            break;
        case 0x0D: /* CR */
            t->pending_wrap = false;
            t->cur_x = 0;
            break;
        case 0x0E: /* SO -> G1 */
            t->gl = 1;
            break;
        case 0x0F: /* SI -> G0 */
            t->gl = 0;
            break;
        default:
            break;
    }
}

static void handle_print(vt_term_t *t, uint32_t cp) {
    int slot = t->single_shift ? t->single_shift : t->gl;
    t->single_shift = 0;
    if (t->charsets[slot] == '0')
        cp = map_dec_special(cp);

    int w = vt_wcwidth(cp);
    if (w == 0) {
        /* Combining mark: attach to previous character cell */
        int tx = t->cur_x;
        if (!t->pending_wrap && tx > 0) tx--;
        vt_cell_t *cell = &t->active[t->cur_y].cells[tx];
        if (cell->attrs & VT_ATTR_WIDE_CONT && tx > 0)
            cell = &t->active[t->cur_y].cells[tx - 1];
        if (cp <= 0xFFFF && cell->cp != 0) {
            if (cell->comb[0] == 0) cell->comb[0] = (uint16_t)cp;
            else if (cell->comb[1] == 0) cell->comb[1] = (uint16_t)cp;
            mark_row_dirty(t, t->cur_y);
        }
        return;
    }

    if (t->pending_wrap) {
        t->active[t->cur_y].wrapped = true;
        t->cur_x = 0;
        linefeed(t);
    }

    if (w == 2 && t->cur_x == t->cols - 1 && t->cols >= 2) {
        if (t->auto_wrap) {
            t->active[t->cur_y].cells[t->cur_x] = blank_cell(t->cur_fg, t->cur_bg);
            t->active[t->cur_y].wrapped = true;
            t->cur_x = 0;
            linefeed(t);
        } else {
            return;
        }
    }

    if (t->insert_mode) {
        for (int x = t->cols - 1; x >= t->cur_x + w; x--)
            t->active[t->cur_y].cells[x] = t->active[t->cur_y].cells[x - w];
    }

    /* Clean up overwritten wide char halves */
    vt_cell_t *cur = &t->active[t->cur_y].cells[t->cur_x];
    if ((cur->attrs & VT_ATTR_WIDE_CONT) && t->cur_x > 0) {
        t->active[t->cur_y].cells[t->cur_x - 1] = blank_cell(t->cur_fg, t->cur_bg);
    } else if ((cur->attrs & VT_ATTR_WIDE) && t->cur_x + 1 < t->cols) {
        t->active[t->cur_y].cells[t->cur_x + 1] = blank_cell(t->cur_fg, t->cur_bg);
    }

    cur->cp = cp;
    cur->fg = t->cur_fg;
    cur->bg = t->cur_bg;
    cur->attrs = t->cur_attrs | (w == 2 ? VT_ATTR_WIDE : 0);
    cur->comb[0] = 0;
    cur->comb[1] = 0;

    if (w == 2 && t->cur_x + 1 < t->cols) {
        vt_cell_t *cont = &t->active[t->cur_y].cells[t->cur_x + 1];
        if ((cont->attrs & VT_ATTR_WIDE) && t->cur_x + 2 < t->cols)
            t->active[t->cur_y].cells[t->cur_x + 2] = blank_cell(t->cur_fg, t->cur_bg);
        *cont = blank_cell(t->cur_fg, t->cur_bg);
        cont->attrs = VT_ATTR_WIDE_CONT;
    }

    t->last_cp = cp;
    mark_row_dirty(t, t->cur_y);

    if (t->cur_x + w >= t->cols) {
        if (t->auto_wrap) {
            t->cur_x = t->cols - 1;
            t->pending_wrap = true;
        }
    } else {
        t->cur_x += w;
    }
}

static void feed_byte(vt_term_t *t, unsigned char c) {
    if (t->state == ST_OSC_STRING) {
        if (t->osc_esc) {
            t->osc_esc = false;
            if (c == '\\') {
                handle_osc(t);
                t->state = ST_GROUND;
                return;
            }
            if (t->osc_len + 2 < sizeof(t->osc_buf)) {
                t->osc_buf[t->osc_len++] = 0x1B;
                t->osc_buf[t->osc_len++] = (char)c;
            }
            return;
        }
        if (c == 0x07 || c == 0x9C) {
            handle_osc(t);
            t->state = ST_GROUND;
            return;
        }
        if (c == 0x1B) {
            t->osc_esc = true;
            return;
        }
        if (c == 0x18 || c == 0x1A) {
            t->state = ST_GROUND;
            return;
        }
        if (t->osc_len + 1 < sizeof(t->osc_buf))
            t->osc_buf[t->osc_len++] = (char)c;
        return;
    }

    if (t->state == ST_SOS_PM_APC) {
        if (t->dcs_esc) {
            t->dcs_esc = false;
            if (c == '\\') {
                t->state = ST_GROUND;
                return;
            }
        }
        if (c == 0x1B) {
            t->dcs_esc = true;
            return;
        }
        if (c == 0x9C || c == 0x18 || c == 0x1A) {
            t->state = ST_GROUND;
        }
        return;
    }

    if (c < 0x80 && t->utf8_rem > 0) {
        t->utf8_rem = 0;
        handle_print(t, 0xFFFD);
    }

    if (c == 0x1B) {
        t->state = ST_ESC;
        t->n_int = 0;
        return;
    }
    if (c == 0x18 || c == 0x1A) {
        t->state = ST_GROUND;
        return;
    }

    if (c < 0x20) {
        handle_control(t, c);
        return;
    }

    switch (t->state) {
        case ST_GROUND:
            if (c == 0x7F) return;
            if (c < 0x80) {
                handle_print(t, c);
            } else if ((c & 0xE0) == 0xC0) {
                t->utf8_cp = c & 0x1F;
                t->utf8_rem = 1;
            } else if ((c & 0xF0) == 0xE0) {
                t->utf8_cp = c & 0x0F;
                t->utf8_rem = 2;
            } else if ((c & 0xF8) == 0xF0) {
                t->utf8_cp = c & 0x07;
                t->utf8_rem = 3;
            } else if ((c & 0xC0) == 0x80 && t->utf8_rem > 0) {
                t->utf8_cp = (t->utf8_cp << 6) | (c & 0x3F);
                t->utf8_rem--;
                if (t->utf8_rem == 0) {
                    uint32_t cp = t->utf8_cp;
                    if (cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF))
                        cp = 0xFFFD;
                    handle_print(t, cp);
                }
            } else {
                t->utf8_rem = 0;
                handle_print(t, 0xFFFD);
            }
            break;

        case ST_ESC:
            if (c >= 0x20 && c <= 0x2F) {
                if (t->n_int < VT_MAX_INT)
                    t->intermediates[t->n_int++] = (char)c;
                t->state = ST_ESC_INT;
            } else {
                switch (c) {
                    case '[':
                        clear_params(t);
                        t->state = ST_CSI_ENTRY;
                        break;
                    case ']':
                        t->osc_len = 0;
                        t->osc_esc = false;
                        t->state = ST_OSC_STRING;
                        break;
                    case 'P':
                    case '_':
                    case '^':
                    case 'X':
                        t->dcs_esc = false;
                        t->state = ST_SOS_PM_APC;
                        break;
                    case '7':
                        save_cursor(t, t->on_alt ? &t->saved_alt : &t->saved_pri);
                        t->state = ST_GROUND;
                        break;
                    case '8':
                        restore_cursor(t, t->on_alt ? &t->saved_alt : &t->saved_pri);
                        t->state = ST_GROUND;
                        break;
                    case 'D':
                        linefeed(t);
                        t->state = ST_GROUND;
                        break;
                    case 'E':
                        t->cur_x = 0;
                        linefeed(t);
                        t->state = ST_GROUND;
                        break;
                    case 'H':
                        t->tabs[t->cur_x] = true;
                        t->state = ST_GROUND;
                        break;
                    case 'M':
                        reverse_index(t);
                        t->state = ST_GROUND;
                        break;
                    case 'N':
                        t->single_shift = 2;
                        t->state = ST_GROUND;
                        break;
                    case 'O':
                        t->single_shift = 3;
                        t->state = ST_GROUND;
                        break;
                    case 'Z':
                        write_pty_str(t, "\x1b[?62;22c");
                        t->state = ST_GROUND;
                        break;
                    case '=':
                    case '>':
                        t->state = ST_GROUND;
                        break;
                    case 'c':
                        vt_term_reset(t, true);
                        break;
                    default:
                        t->state = ST_GROUND;
                        break;
                }
            }
            break;

        case ST_ESC_INT:
            if (c >= 0x20 && c <= 0x2F) {
                if (t->n_int < VT_MAX_INT)
                    t->intermediates[t->n_int++] = (char)c;
            } else {
                if (t->n_int == 1) {
                    char inter = t->intermediates[0];
                    if (inter == '(') t->charsets[0] = (char)c;
                    else if (inter == ')') t->charsets[1] = (char)c;
                    else if (inter == '*') t->charsets[2] = (char)c;
                    else if (inter == '+') t->charsets[3] = (char)c;
                    else if (inter == '#' && c == '8') {
                        /* DECALN: fill screen with 'E' */
                        for (int r = 0; r < t->rows; r++) {
                            for (int x = 0; x < t->cols; x++) {
                                t->active[r].cells[x] = blank_cell(VT_COLOR_DEFAULT, VT_COLOR_DEFAULT);
                                t->active[r].cells[x].cp = 'E';
                            }
                            t->active[r].dirty = true;
                        }
                        t->any_dirty = true;
                    }
                }
                t->state = ST_GROUND;
            }
            break;

        case ST_CSI_ENTRY:
        case ST_CSI_PARAM:
            if (c >= '0' && c <= '9') {
                if (t->n_params == 0) t->n_params = 1;
                vt_param_t *p = &t->params[t->n_params - 1];
                int si = p->count == 0 ? 0 : p->count - 1;
                if (p->count == 0) p->count = 1;
                p->has_val[si] = true;
                int v = p->vals[si];
                if (v < 1000000) p->vals[si] = v * 10 + (c - '0');
                t->state = ST_CSI_PARAM;
            } else if (c == ':') {
                if (t->n_params == 0) {
                    t->n_params = 1;
                    t->params[0].count = 1;
                }
                vt_param_t *p = &t->params[t->n_params - 1];
                if (p->count < VT_MAX_SUBPARAMS) {
                    p->count++;
                    int si = p->count - 1;
                    p->vals[si] = 0;
                    p->has_val[si] = false;
                }
                t->state = ST_CSI_PARAM;
            } else if (c == ';') {
                if (t->n_params == 0) t->n_params = 1;
                if (t->n_params < VT_MAX_PARAMS) {
                    memset(&t->params[t->n_params], 0, sizeof(vt_param_t));
                    t->n_params++;
                }
                t->state = ST_CSI_PARAM;
            } else if (c >= 0x3C && c <= 0x3F && t->state == ST_CSI_ENTRY) {
                if (t->n_int < VT_MAX_INT)
                    t->intermediates[t->n_int++] = (char)c;
                t->state = ST_CSI_PARAM;
            } else if (c >= 0x20 && c <= 0x2F) {
                if (t->n_int < VT_MAX_INT)
                    t->intermediates[t->n_int++] = (char)c;
                t->state = ST_CSI_INT;
            } else if (c >= 0x40 && c <= 0x7E) {
                handle_csi(t, c);
                t->state = ST_GROUND;
            } else {
                t->state = ST_CSI_IGNORE;
            }
            break;

        case ST_CSI_INT:
            if (c >= 0x20 && c <= 0x2F) {
                if (t->n_int < VT_MAX_INT)
                    t->intermediates[t->n_int++] = (char)c;
            } else if (c >= 0x40 && c <= 0x7E) {
                handle_csi(t, c);
                t->state = ST_GROUND;
            } else {
                t->state = ST_CSI_IGNORE;
            }
            break;

        case ST_CSI_IGNORE:
            if (c >= 0x40 && c <= 0x7E)
                t->state = ST_GROUND;
            break;

        default:
            t->state = ST_GROUND;
            break;
    }
}

vt_term_t *vt_term_new(int cols, int rows, int scrollback_max, const vt_callbacks_t *cb) {
    if (cols < 2) cols = 2;
    if (rows < 1) rows = 1;
    if (scrollback_max < 0) scrollback_max = 0;

    vt_term_t *t = (vt_term_t *)calloc(1, sizeof(vt_term_t));
    if (!t) return NULL;
    pthread_mutex_init(&t->lock, NULL);
    if (cb) t->cb = *cb;

    t->cols = cols;
    t->rows = rows;
    t->sb_max = scrollback_max;
    t->pri_lines = alloc_lines(rows, cols, VT_COLOR_DEFAULT, VT_COLOR_DEFAULT);
    t->alt_lines = alloc_lines(rows, cols, VT_COLOR_DEFAULT, VT_COLOR_DEFAULT);
    t->sb_lines = scrollback_max > 0 ? (vt_line_t *)calloc((size_t)scrollback_max, sizeof(vt_line_t)) : NULL;
    t->tabs = (bool *)calloc((size_t)cols, sizeof(bool));
    t->active = t->pri_lines;

    vt_term_reset(t, true);
    return t;
}

void vt_term_free(vt_term_t *t) {
    if (!t) return;
    free_line_cells(t->pri_lines, t->rows);
    free_line_cells(t->alt_lines, t->rows);
    free_line_cells(t->sb_lines, t->sb_max);
    free(t->tabs);
    pthread_mutex_destroy(&t->lock);
    free(t);
}

void vt_term_reset(vt_term_t *t, bool hard) {
    t->scroll_top = 0;
    t->scroll_bot = t->rows - 1;
    t->cur_fg = VT_COLOR_DEFAULT;
    t->cur_bg = VT_COLOR_DEFAULT;
    t->cur_attrs = 0;
    t->auto_wrap = true;
    t->origin_mode = false;
    t->insert_mode = false;
    t->newline_mode = false;
    t->cursor_visible = true;
    t->cursor_blink = true;
    t->cursor_style = VT_CURSOR_BLOCK;
    t->reverse_video = false;
    t->app_cursor_keys = false;
    t->bracketed_paste = false;
    t->sync_output = false;
    t->mouse_mode = VT_MOUSE_NONE;
    t->mouse_sgr = false;
    t->pending_wrap = false;
    t->last_cp = 0;
    t->gl = 0;
    t->single_shift = 0;
    t->charsets[0] = 'B';
    t->charsets[1] = 'B';
    t->charsets[2] = 'B';
    t->charsets[3] = 'B';
    t->state = ST_GROUND;
    t->utf8_rem = 0;
    t->osc_len = 0;
    t->osc_esc = false;
    t->dcs_esc = false;
    clear_params(t);
    init_tabs(t);

    if (hard) {
        t->on_alt = false;
        t->active = t->pri_lines;
        t->cur_x = 0;
        t->cur_y = 0;
        t->sb_offset = 0;
        for (int r = 0; r < t->rows; r++) {
            t->pri_lines[r].wrapped = false;
            clear_line_range(&t->pri_lines[r], 0, t->cols, t->cols,
                             VT_COLOR_DEFAULT, VT_COLOR_DEFAULT, false);
            t->alt_lines[r].wrapped = false;
            clear_line_range(&t->alt_lines[r], 0, t->cols, t->cols,
                             VT_COLOR_DEFAULT, VT_COLOR_DEFAULT, false);
        }
        vt_term_clear_scrollback(t);
        save_cursor(t, &t->saved_pri);
        save_cursor(t, &t->saved_alt);
        t->title[0] = '\0';
        t->icon_title[0] = '\0';
    }
    vt_term_mark_all_dirty(t);
}

static vt_line_t *resize_buffer(vt_line_t *old_lines, int old_rows, int old_cols,
                                int new_rows, int new_cols, int *cur_y,
                                vt_term_t *sb_term, int *out_sb_delta) {
    vt_line_t *nl = alloc_lines(new_rows, new_cols, VT_COLOR_DEFAULT, VT_COLOR_DEFAULT);
    if (!nl) return old_lines;

    int copy_cols = old_cols < new_cols ? old_cols : new_cols;
    int sb_delta = 0;

    if (old_rows < new_rows && sb_term && sb_term->sb_lines && sb_term->sb_count > 0) {
        /* Growing primary screen: pull newest lines back from scrollback (Terminal.app behavior) */
        int grow = new_rows - old_rows;
        int pull = sb_term->sb_count < grow ? sb_term->sb_count : grow;
        int first_slot = (sb_term->sb_head - pull + sb_term->sb_max) % sb_term->sb_max;
        for (int i = 0; i < pull; i++) {
            int slot = (first_slot + i) % sb_term->sb_max;
            if (sb_term->sb_lines[slot].cells) {
                memcpy(nl[i].cells, sb_term->sb_lines[slot].cells, (size_t)new_cols * sizeof(vt_cell_t));
                nl[i].wrapped = sb_term->sb_lines[slot].wrapped;
                free(sb_term->sb_lines[slot].cells);
                sb_term->sb_lines[slot].cells = NULL;
                sb_term->sb_lines[slot].wrapped = false;
            }
            nl[i].dirty = true;
        }
        sb_term->sb_head = first_slot;
        sb_term->sb_count -= pull;
        sb_delta = -pull;

        for (int r = 0; r < old_rows; r++) {
            memcpy(nl[pull + r].cells, old_lines[r].cells, (size_t)copy_cols * sizeof(vt_cell_t));
            nl[pull + r].wrapped = old_lines[r].wrapped;
            nl[pull + r].dirty = true;
        }
        if (cur_y) {
            *cur_y += pull;
            if (*cur_y >= new_rows) *cur_y = new_rows - 1;
        }
    } else {
        int start_old = 0;
        if (old_rows > new_rows) {
            /* Consume trailing empty lines below cursor first before pushing top lines to scrollback */
            int drop = old_rows - new_rows;
            int last_used = cur_y ? *cur_y : (old_rows - 1);
            for (int r = old_rows - 1; r > last_used; r--) {
                if (!line_is_empty(&old_lines[r], old_cols)) {
                    last_used = r;
                    break;
                }
            }
            int trailing_empty = (old_rows - 1) - last_used;
            int push_count = drop - trailing_empty;
            if (push_count < 0) push_count = 0;
            if (cur_y && push_count > *cur_y) push_count = *cur_y;
            start_old = push_count;
            if (sb_term && start_old > 0) {
                for (int r = 0; r < start_old; r++) {
                    push_scrollback_copy(sb_term, old_lines[r].cells, copy_cols, old_lines[r].wrapped);
                }
                sb_delta = start_old;
            }
        }

        int copy_rows = old_rows - start_old;
        if (copy_rows > new_rows) copy_rows = new_rows;
        for (int r = 0; r < copy_rows; r++) {
            memcpy(nl[r].cells, old_lines[start_old + r].cells, (size_t)copy_cols * sizeof(vt_cell_t));
            nl[r].wrapped = old_lines[start_old + r].wrapped;
            nl[r].dirty = true;
        }
        if (cur_y) {
            *cur_y -= start_old;
            if (*cur_y < 0) *cur_y = 0;
            if (*cur_y >= new_rows) *cur_y = new_rows - 1;
        }
    }

    if (out_sb_delta) *out_sb_delta = sb_delta;
    free_line_cells(old_lines, old_rows);
    return nl;
}

void vt_term_resize(vt_term_t *t, int cols, int rows) {
    if (cols < 2) cols = 2;
    if (rows < 1) rows = 1;
    if (cols == t->cols && rows == t->rows) return;

    int old_cols = t->cols;
    int old_rows = t->rows;

    if (t->sb_lines && cols != old_cols) {
        int copy_cols = old_cols < cols ? old_cols : cols;
        for (int i = 0; i < t->sb_max; i++) {
            if (!t->sb_lines[i].cells) continue;
            vt_cell_t *nc = (vt_cell_t *)calloc((size_t)cols, sizeof(vt_cell_t));
            if (nc) {
                memcpy(nc, t->sb_lines[i].cells, (size_t)copy_cols * sizeof(vt_cell_t));
                free(t->sb_lines[i].cells);
                t->sb_lines[i].cells = nc;
            }
        }
    }

    t->cols = cols;
    t->rows = rows;

    int sb_delta = 0;
    t->pri_lines = resize_buffer(t->pri_lines, old_rows, old_cols, rows, cols,
                                 t->on_alt ? NULL : &t->cur_y,
                                 t->on_alt ? NULL : t, &sb_delta);
    t->alt_lines = resize_buffer(t->alt_lines, old_rows, old_cols, rows, cols,
                                 t->on_alt ? &t->cur_y : NULL, NULL, NULL);
    t->active = t->on_alt ? t->alt_lines : t->pri_lines;

    if (!t->on_alt && t->sb_offset > 0) {
        if (sb_delta < 0) {
            t->sb_offset += sb_delta;
        }
        if (t->sb_offset < 0) t->sb_offset = 0;
        if (t->sb_offset > t->sb_count) t->sb_offset = t->sb_count;
    }

    free(t->tabs);
    t->tabs = (bool *)calloc((size_t)cols, sizeof(bool));
    init_tabs(t);

    t->scroll_top = 0;
    t->scroll_bot = rows - 1;
    if (t->cur_x >= cols) t->cur_x = cols - 1;
    if (t->cur_y >= rows) t->cur_y = rows - 1;
    if (t->saved_pri.x >= cols) t->saved_pri.x = cols - 1;
    if (t->saved_pri.y >= rows) t->saved_pri.y = rows - 1;
    if (t->saved_alt.x >= cols) t->saved_alt.x = cols - 1;
    if (t->saved_alt.y >= rows) t->saved_alt.y = rows - 1;
    t->pending_wrap = false;
    vt_term_mark_all_dirty(t);
}

void vt_term_set_scrollback_max(vt_term_t *t, int scrollback_max) {
    if (scrollback_max < 0) scrollback_max = 0;
    if (scrollback_max == t->sb_max) return;

    vt_line_t *new_lines = scrollback_max > 0 ? (vt_line_t *)calloc((size_t)scrollback_max, sizeof(vt_line_t)) : NULL;
    int keep = t->sb_count < scrollback_max ? t->sb_count : scrollback_max;
    if (new_lines && t->sb_lines && keep > 0) {
        int start = (t->sb_head - keep + t->sb_max) % t->sb_max;
        for (int i = 0; i < keep; i++) {
            int slot = (start + i) % t->sb_max;
            new_lines[i] = t->sb_lines[slot];
            t->sb_lines[slot].cells = NULL;
            t->sb_lines[slot].wrapped = false;
        }
    }
    free_line_cells(t->sb_lines, t->sb_max);
    t->sb_lines = new_lines;
    t->sb_max = scrollback_max;
    t->sb_count = keep;
    t->sb_head = scrollback_max > 0 ? (keep % scrollback_max) : 0;
    if (t->sb_offset > t->sb_count) t->sb_offset = t->sb_count;
}

void vt_term_lock(vt_term_t *t) { pthread_mutex_lock(&t->lock); }
void vt_term_unlock(vt_term_t *t) { pthread_mutex_unlock(&t->lock); }

void vt_term_feed(vt_term_t *t, const char *data, size_t len) {
    size_t i = 0;
    while (i < len) {
        if (t->state == ST_GROUND && t->utf8_rem == 0 && !t->pending_wrap &&
            !t->insert_mode && t->single_shift == 0 && t->charsets[t->gl] == 'B') {
            vt_line_t *ln = &t->active[t->cur_y];
            vt_cell_t *cells = ln->cells;
            int x = t->cur_x;
            int cols = t->cols;
            uint32_t fg = t->cur_fg;
            uint32_t bg = t->cur_bg;
            uint16_t attrs = t->cur_attrs;
            size_t start = i;
            while (i < len && x < cols - 1) {
                unsigned char c = (unsigned char)data[i];
                if (c < 0x20 || c >= 0x7F) break;
                vt_cell_t *cur = &cells[x];
                if (cur->attrs & (VT_ATTR_WIDE | VT_ATTR_WIDE_CONT)) break;
                cur->cp = c;
                cur->fg = fg;
                cur->bg = bg;
                cur->attrs = attrs;
                cur->comb[0] = 0;
                cur->comb[1] = 0;
                t->last_cp = c;
                x++;
                i++;
            }
            if (i > start) {
                t->cur_x = x;
                ln->dirty = true;
                t->any_dirty = true;
                continue;
            }
        }
        feed_byte(t, (unsigned char)data[i++]);
    }
}

int vt_term_cols(const vt_term_t *t) { return t->cols; }
int vt_term_rows(const vt_term_t *t) { return t->rows; }
int vt_term_scrollback_count(const vt_term_t *t) { return t->on_alt ? 0 : t->sb_count; }
int vt_term_scrollback_offset(const vt_term_t *t) { return t->on_alt ? 0 : t->sb_offset; }

void vt_term_set_scrollback_offset(vt_term_t *t, int offset) {
    if (t->on_alt) { t->sb_offset = 0; return; }
    if (offset < 0) offset = 0;
    if (offset > t->sb_count) offset = t->sb_count;
    if (t->sb_offset != offset) {
        t->sb_offset = offset;
        vt_term_mark_all_dirty(t);
    }
}

void vt_term_clear_scrollback(vt_term_t *t) {
    if (t->sb_lines) {
        for (int i = 0; i < t->sb_max; i++) {
            free(t->sb_lines[i].cells);
            t->sb_lines[i].cells = NULL;
            t->sb_lines[i].wrapped = false;
        }
    }
    t->sb_head = 0;
    t->sb_count = 0;
    t->sb_offset = 0;
    t->all_dirty = true;
    t->any_dirty = true;
}

const vt_cell_t *vt_term_row(const vt_term_t *t, int row, bool *out_wrapped) {
    if (row >= 0 && row < t->rows) {
        if (out_wrapped) *out_wrapped = t->active[row].wrapped;
        return t->active[row].cells;
    }
    if (row < 0 && !t->on_alt && t->sb_lines && t->sb_max > 0) {
        int idx = t->sb_count + row; /* 0 = oldest, sb_count-1 = newest */
        if (idx >= 0 && idx < t->sb_count) {
            int slot = (t->sb_head - t->sb_count + idx + t->sb_max) % t->sb_max;
            if (out_wrapped) *out_wrapped = t->sb_lines[slot].wrapped;
            return t->sb_lines[slot].cells;
        }
    }
    if (out_wrapped) *out_wrapped = false;
    return NULL;
}

bool vt_term_all_dirty(const vt_term_t *t) { return t->all_dirty; }
bool vt_term_row_dirty(const vt_term_t *t, int row) {
    if (t->all_dirty) return true;
    if (row < 0 || row >= t->rows) return false;
    return t->active[row].dirty;
}
void vt_term_clear_dirty(vt_term_t *t) {
    if (!t->any_dirty && !t->all_dirty) return;
    for (int r = 0; r < t->rows; r++)
        t->active[r].dirty = false;
    t->all_dirty = false;
    t->any_dirty = false;
}
bool vt_term_sync_output(const vt_term_t *t) { return t->sync_output; }

int vt_term_cursor_x(const vt_term_t *t) { return t->cur_x; }
int vt_term_cursor_y(const vt_term_t *t) { return t->cur_y; }
bool vt_term_cursor_visible(const vt_term_t *t) { return t->cursor_visible; }
bool vt_term_cursor_blink(const vt_term_t *t) { return t->cursor_blink; }
vt_cursor_style_t vt_term_cursor_style(const vt_term_t *t) { return t->cursor_style; }
bool vt_term_alt_screen(const vt_term_t *t) { return t->on_alt; }
bool vt_term_reverse_video(const vt_term_t *t) { return t->reverse_video; }
bool vt_term_app_cursor_keys(const vt_term_t *t) { return t->app_cursor_keys; }
bool vt_term_bracketed_paste(const vt_term_t *t) { return t->bracketed_paste; }
vt_mouse_mode_t vt_term_mouse_mode(const vt_term_t *t) { return t->mouse_mode; }

size_t vt_term_encode_key(const vt_term_t *t, vt_key_t key, unsigned mods,
                          bool backspace_is_del, char *buf, size_t bufsize) {
    if (!buf || bufsize < 8) return 0;
    int m = 1;
    if (mods & VT_MOD_SHIFT) m += 1;
    if (mods & VT_MOD_ALT)   m += 2;
    if (mods & VT_MOD_CTRL)  m += 4;
    bool has_mod = (m > 1);
    bool app = t ? t->app_cursor_keys : false;

    const char *simple = NULL;
    char letter = 0;
    int tilde = 0;
    bool ss3_f = false;

    switch (key) {
        case VT_KEY_UP:    letter = 'A'; break;
        case VT_KEY_DOWN:  letter = 'B'; break;
        case VT_KEY_RIGHT: letter = 'C'; break;
        case VT_KEY_LEFT:  letter = 'D'; break;
        case VT_KEY_HOME:  letter = 'H'; break;
        case VT_KEY_END:   letter = 'F'; break;
        case VT_KEY_INSERT:    tilde = 2; break;
        case VT_KEY_DELETE:    tilde = 3; break;
        case VT_KEY_PAGE_UP:   tilde = 5; break;
        case VT_KEY_PAGE_DOWN: tilde = 6; break;
        case VT_KEY_F1:  ss3_f = true; letter = 'P'; break;
        case VT_KEY_F2:  ss3_f = true; letter = 'Q'; break;
        case VT_KEY_F3:  ss3_f = true; letter = 'R'; break;
        case VT_KEY_F4:  ss3_f = true; letter = 'S'; break;
        case VT_KEY_F5:  tilde = 15; break;
        case VT_KEY_F6:  tilde = 17; break;
        case VT_KEY_F7:  tilde = 18; break;
        case VT_KEY_F8:  tilde = 19; break;
        case VT_KEY_F9:  tilde = 20; break;
        case VT_KEY_F10: tilde = 21; break;
        case VT_KEY_F11: tilde = 23; break;
        case VT_KEY_F12: tilde = 24; break;
        case VT_KEY_ENTER:
            simple = (t && t->newline_mode) ? "\r\n" : "\r";
            break;
        case VT_KEY_TAB:
            simple = (mods & VT_MOD_SHIFT) ? "\x1b[Z" : "\t";
            break;
        case VT_KEY_BACKTAB:
            simple = "\x1b[Z";
            break;
        case VT_KEY_ESCAPE:
            simple = "\x1b";
            break;
        case VT_KEY_BACKSPACE:
            simple = backspace_is_del ? "\x7f" : "\x08";
            break;
        default:
            return 0;
    }

    int len = 0;
    if (simple) {
        if ((mods & VT_MOD_ALT) && key != VT_KEY_ESCAPE && key != VT_KEY_BACKTAB) {
            buf[0] = '\x1b';
            len = 1 + snprintf(buf + 1, bufsize - 1, "%s", simple);
        } else {
            len = snprintf(buf, bufsize, "%s", simple);
        }
    } else if (ss3_f) {
        if (has_mod) len = snprintf(buf, bufsize, "\x1b[1;%d%c", m, letter);
        else         len = snprintf(buf, bufsize, "\x1bO%c", letter);
    } else if (letter) {
        if (has_mod) len = snprintf(buf, bufsize, "\x1b[1;%d%c", m, letter);
        else         len = snprintf(buf, bufsize, "%s%c", app ? "\x1bO" : "\x1b[", letter);
    } else if (tilde) {
        if (has_mod) len = snprintf(buf, bufsize, "\x1b[%d;%d~", tilde, m);
        else         len = snprintf(buf, bufsize, "\x1b[%d~", tilde);
    }
    return len > 0 ? (size_t)len : 0;
}

size_t vt_term_encode_mouse(const vt_term_t *t, vt_mouse_event_t ev, int button,
                            int col, int row, unsigned mods, char *buf, size_t bufsize) {
    if (!t || !buf || bufsize < 32 || t->mouse_mode == VT_MOUSE_NONE) return 0;
    if (ev == VT_MOUSE_MOVE && t->mouse_mode < VT_MOUSE_ANY) return 0;
    if (ev == VT_MOUSE_DRAG && t->mouse_mode < VT_MOUSE_BUTTON) return 0;
    if (ev == VT_MOUSE_RELEASE && t->mouse_mode == VT_MOUSE_X10) return 0;

    int cb = button & 3;
    if (ev == VT_MOUSE_WHEEL_UP) cb = 64;
    else if (ev == VT_MOUSE_WHEEL_DOWN) cb = 65;
    else if (ev == VT_MOUSE_DRAG || ev == VT_MOUSE_MOVE) cb |= 32;
    if (mods & VT_MOD_SHIFT) cb |= 4;
    if (mods & VT_MOD_ALT)   cb |= 8;
    if (mods & VT_MOD_CTRL)  cb |= 16;

    int cx = col + 1;
    int ry = row + 1;
    if (cx < 1) cx = 1;
    if (ry < 1) ry = 1;

    if (t->mouse_sgr) {
        char ch = (ev == VT_MOUSE_RELEASE) ? 'm' : 'M';
        int len = snprintf(buf, bufsize, "\x1b[<%d;%d;%d%c", cb, cx, ry, ch);
        return len > 0 ? (size_t)len : 0;
    }

    if (ev == VT_MOUSE_RELEASE) cb = (cb & ~3) | 3;
    if (cx > 223) cx = 223;
    if (ry > 223) ry = 223;
    buf[0] = '\x1b';
    buf[1] = '[';
    buf[2] = 'M';
    buf[3] = (char)(cb + 32);
    buf[4] = (char)(cx + 32);
    buf[5] = (char)(ry + 32);
    return 6;
}
