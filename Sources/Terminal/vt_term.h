#ifndef VT_TERM_H
#define VT_TERM_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define VT_COLOR_KIND_MASK   0xFF000000u
#define VT_COLOR_DEFAULT     0x00000000u
#define VT_COLOR_INDEXED     0x01000000u
#define VT_COLOR_RGB         0x02000000u

#define VT_COLOR_MAKE_INDEX(idx) (VT_COLOR_INDEXED | ((uint32_t)((idx) & 0xFF)))
#define VT_COLOR_MAKE_RGB(r, g, b) \
    (VT_COLOR_RGB | (((uint32_t)((r) & 0xFF)) << 16) | \
     (((uint32_t)((g) & 0xFF)) << 8) | ((uint32_t)((b) & 0xFF)))

#define VT_COLOR_KIND(c)   ((c) & VT_COLOR_KIND_MASK)
#define VT_COLOR_INDEX(c)  ((uint8_t)((c) & 0xFF))
#define VT_COLOR_R(c)      ((uint8_t)(((c) >> 16) & 0xFF))
#define VT_COLOR_G(c)      ((uint8_t)(((c) >> 8) & 0xFF))
#define VT_COLOR_B(c)      ((uint8_t)((c) & 0xFF))

#define VT_ATTR_BOLD          (1u << 0)
#define VT_ATTR_DIM           (1u << 1)
#define VT_ATTR_ITALIC        (1u << 2)
#define VT_ATTR_UNDERLINE     (1u << 3)
#define VT_ATTR_BLINK         (1u << 4)
#define VT_ATTR_INVERSE       (1u << 5)
#define VT_ATTR_INVISIBLE     (1u << 6)
#define VT_ATTR_STRIKE        (1u << 7)
#define VT_ATTR_WIDE          (1u << 8)
#define VT_ATTR_WIDE_CONT     (1u << 9)
#define VT_ATTR_PROTECTED      (1u << 10)
#define VT_ATTR_UNDERLINE_DBL  (1u << 11)
#define VT_ATTR_UNDERLINE_CURL (1u << 12)
#define VT_ATTR_UNDERLINE_DOT  (1u << 13)
#define VT_ATTR_UNDERLINE_DASH (1u << 14)

#define VT_MARK_PROMPT (1u << 0) /* OSC 133;A */
#define VT_MARK_CMD    (1u << 1) /* OSC 133;B */
#define VT_MARK_OUTPUT (1u << 2) /* OSC 133;C */
#define VT_MARK_DONE   (1u << 3) /* OSC 133;D */

#define VT_ATTR_UNDERLINE_MASK \
    (VT_ATTR_UNDERLINE | VT_ATTR_UNDERLINE_DBL | VT_ATTR_UNDERLINE_CURL | \
     VT_ATTR_UNDERLINE_DOT | VT_ATTR_UNDERLINE_DASH)

typedef enum {
    VT_CURSOR_BLOCK = 0,
    VT_CURSOR_UNDERLINE = 1,
    VT_CURSOR_BAR = 2,
} vt_cursor_style_t;

typedef enum {
    VT_MOUSE_NONE = 0,
    VT_MOUSE_X10 = 9,
    VT_MOUSE_NORMAL = 1000,
    VT_MOUSE_BUTTON = 1002,
    VT_MOUSE_ANY = 1003,
} vt_mouse_mode_t;

typedef enum {
    VT_KEY_NONE = 0,
    VT_KEY_UP,
    VT_KEY_DOWN,
    VT_KEY_RIGHT,
    VT_KEY_LEFT,
    VT_KEY_HOME,
    VT_KEY_END,
    VT_KEY_PAGE_UP,
    VT_KEY_PAGE_DOWN,
    VT_KEY_INSERT,
    VT_KEY_DELETE,
    VT_KEY_BACKSPACE,
    VT_KEY_ENTER,
    VT_KEY_TAB,
    VT_KEY_BACKTAB,
    VT_KEY_ESCAPE,
    VT_KEY_F1,
    VT_KEY_F2,
    VT_KEY_F3,
    VT_KEY_F4,
    VT_KEY_F5,
    VT_KEY_F6,
    VT_KEY_F7,
    VT_KEY_F8,
    VT_KEY_F9,
    VT_KEY_F10,
    VT_KEY_F11,
    VT_KEY_F12,
} vt_key_t;

#define VT_MOD_SHIFT (1u << 0)
#define VT_MOD_ALT   (1u << 1)
#define VT_MOD_CTRL  (1u << 2)

typedef enum {
    VT_MOUSE_PRESS = 0,
    VT_MOUSE_RELEASE = 1,
    VT_MOUSE_DRAG = 2,
    VT_MOUSE_MOVE = 3,
    VT_MOUSE_WHEEL_UP = 4,
    VT_MOUSE_WHEEL_DOWN = 5,
} vt_mouse_event_t;

typedef struct {
    uint32_t cp;
    uint32_t fg;
    uint32_t bg;
    uint32_t ul_color;
    uint16_t attrs;
    uint16_t link_id;
    uint16_t comb[2];
} vt_cell_t;

typedef struct {
    void (*write_pty)(void *ctx, const char *data, size_t len);
    void (*set_title)(void *ctx, const char *title);
    void (*set_icon_title)(void *ctx, const char *title);
    void (*set_cwd)(void *ctx, const char *uri);
    void (*bell)(void *ctx);
    void (*copy_clipboard)(void *ctx, const char *utf8, size_t len);
    void (*read_clipboard)(void *ctx, char selection);
    void (*palette_changed)(void *ctx, int index, uint32_t rgb, bool reset);
    void (*default_color_changed)(void *ctx, int which, uint32_t rgb, bool reset);
    /* which: 4=palette(index), 10=fg, 11=bg, 12=cursor */
    bool (*query_color)(void *ctx, int which, int index, uint8_t *r, uint8_t *g, uint8_t *b);
    void (*command_finished)(void *ctx, int exit_code, bool has_code);
    /* state: 0=hidden, 1=normal, 2=error, 3=indeterminate, 4=paused */
    void (*progress_changed)(void *ctx, int state, int progress);
    void *ctx;
} vt_callbacks_t;

typedef struct vt_term vt_term_t;

vt_term_t *vt_term_new(int cols, int rows, int scrollback_max, const vt_callbacks_t *cb);
void vt_term_free(vt_term_t *t);
void vt_term_reset(vt_term_t *t, bool hard);
void vt_term_resize(vt_term_t *t, int cols, int rows);
void vt_term_set_cell_pixels(vt_term_t *t, int px_w, int px_h);
void vt_term_set_scrollback_max(vt_term_t *t, int scrollback_max);

void vt_term_lock(vt_term_t *t);
void vt_term_unlock(vt_term_t *t);

void vt_term_feed(vt_term_t *t, const char *data, size_t len);

int vt_term_cols(const vt_term_t *t);
int vt_term_rows(const vt_term_t *t);
int vt_term_scrollback_count(const vt_term_t *t);
int vt_term_scrollback_offset(const vt_term_t *t);
void vt_term_set_scrollback_offset(vt_term_t *t, int offset);
void vt_term_clear_scrollback(vt_term_t *t);

/* row < 0 addresses scrollback (-scrollback_count..-1); row >= 0 addresses active screen */
const vt_cell_t *vt_term_row(const vt_term_t *t, int row, bool *out_wrapped);
uint8_t vt_term_row_mark(const vt_term_t *t, int row);
int vt_term_prev_prompt_offset(const vt_term_t *t, int cur_offset);
int vt_term_next_prompt_offset(const vt_term_t *t, int cur_offset);
bool vt_term_command_output_range(const vt_term_t *t, int row, int *out_start_row, int *out_end_row);

bool vt_term_all_dirty(const vt_term_t *t);
bool vt_term_row_dirty(const vt_term_t *t, int row);
bool vt_term_row_has_blink(const vt_term_t *t, int row);
void vt_term_clear_dirty(vt_term_t *t);
void vt_term_mark_all_dirty(vt_term_t *t);
bool vt_term_sync_output(vt_term_t *t);

const char *vt_term_link_uri(const vt_term_t *t, uint16_t link_id);

int vt_term_cursor_x(const vt_term_t *t);
int vt_term_cursor_y(const vt_term_t *t);
bool vt_term_cursor_visible(const vt_term_t *t);
bool vt_term_cursor_blink(const vt_term_t *t);
vt_cursor_style_t vt_term_cursor_style(const vt_term_t *t);
bool vt_term_alt_screen(const vt_term_t *t);
bool vt_term_reverse_video(const vt_term_t *t);
bool vt_term_app_cursor_keys(const vt_term_t *t);
bool vt_term_bracketed_paste(const vt_term_t *t);
bool vt_term_focus_reporting(const vt_term_t *t);
vt_mouse_mode_t vt_term_mouse_mode(const vt_term_t *t);

size_t vt_term_encode_key(const vt_term_t *t, vt_key_t key, unsigned mods,
                          bool backspace_is_del, char *buf, size_t bufsize);
size_t vt_term_encode_mouse(const vt_term_t *t, vt_mouse_event_t ev, int button,
                            int col, int row, unsigned mods, char *buf, size_t bufsize);

int vt_wcwidth(uint32_t cp);

#ifdef __cplusplus
}
#endif

#endif /* VT_TERM_H */
