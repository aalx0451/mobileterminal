/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#define DEFAULT_SOCKET  "/var/mobileterm/control.sock"
#define FALLBACK_SOCKET "/var/mobile/Library/MobileTerminal/control.sock"

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} sbuf_t;

static void sb_init(sbuf_t *b) {
    b->cap = 256;
    b->len = 0;
    b->data = (char *)malloc(b->cap);
    if (b->data) b->data[0] = '\0';
}

static int sb_reserve(sbuf_t *b, size_t extra) {
    if (!b->data) return 0;
    size_t need = b->len + extra + 1;
    if (need <= b->len) {
        free(b->data);
        b->data = NULL;
        b->len = 0;
        b->cap = 0;
        return 0;
    }
    if (need <= b->cap) return 1;
    size_t ncap = b->cap ? b->cap : 256;
    while (ncap < need) {
        if (ncap > ((size_t)-1) / 2) { ncap = need; break; }
        ncap *= 2;
    }
    char *nd = (char *)realloc(b->data, ncap);
    if (!nd) {
        free(b->data);
        b->data = NULL;
        b->len = 0;
        b->cap = 0;
        return 0;
    }
    b->data = nd;
    b->cap = ncap;
    return 1;
}

static void sb_putc(sbuf_t *b, char c) {
    if (!sb_reserve(b, 1)) return;
    b->data[b->len++] = c;
    b->data[b->len] = '\0';
}

static void sb_puts(sbuf_t *b, const char *s) {
    size_t n = strlen(s);
    if (!sb_reserve(b, n)) return;
    memcpy(b->data + b->len, s, n);
    b->len += n;
    b->data[b->len] = '\0';
}

static void sb_put_int(sbuf_t *b, int v) {
    char tmp[32];
    snprintf(tmp, sizeof(tmp), "%d", v);
    sb_puts(b, tmp);
}

static void sb_json_str(sbuf_t *b, const char *s) {
    sb_putc(b, '"');
    for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
        switch (*p) {
            case '"':  sb_puts(b, "\\\""); break;
            case '\\': sb_puts(b, "\\\\"); break;
            case '\b': sb_puts(b, "\\b"); break;
            case '\f': sb_puts(b, "\\f"); break;
            case '\n': sb_puts(b, "\\n"); break;
            case '\r': sb_puts(b, "\\r"); break;
            case '\t': sb_puts(b, "\\t"); break;
            default:
                if (*p < 0x20) {
                    char esc[8];
                    snprintf(esc, sizeof(esc), "\\u%04x", *p);
                    sb_puts(b, esc);
                } else {
                    sb_putc(b, (char)*p);
                }
                break;
        }
    }
    sb_putc(b, '"');
}

static char *read_stdin_all(void) {
    size_t cap = 4096, len = 0;
    char *buf = (char *)malloc(cap);
    if (!buf) return NULL;
    ssize_t n;
    while ((n = read(STDIN_FILENO, buf + len, cap - len - 1)) > 0) {
        len += (size_t)n;
        if (cap - len < 1024) {
            cap *= 2;
            char *nb = (char *)realloc(buf, cap);
            if (!nb) { free(buf); return NULL; }
            buf = nb;
        }
    }
    buf[len] = '\0';
    return buf;
}

static int send_request(const char *json, char **out_resp) {
    const char *env_sock = getenv("MTERM_SOCKET");
    const char *candidates[3];
    int ncand = 0;
    if (env_sock && env_sock[0]) candidates[ncand++] = env_sock;
    candidates[ncand++] = DEFAULT_SOCKET;
    candidates[ncand++] = FALLBACK_SOCKET;

    int fd = -1;
    const char *used = DEFAULT_SOCKET;
    for (int i = 0; i < ncand; i++) {
        const char *sp = candidates[i];
        int s = socket(AF_UNIX, SOCK_STREAM, 0);
        if (s < 0) { perror("socket"); return 1; }
        struct sockaddr_un addr;
        memset(&addr, 0, sizeof(addr));
        addr.sun_family = AF_UNIX;
        strncpy(addr.sun_path, sp, sizeof(addr.sun_path) - 1);
        if (connect(s, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
            fd = s;
            used = sp;
            break;
        }
        close(s);
        used = sp;
    }
    if (fd < 0) {
        fprintf(stderr, "mterm: cannot connect to %s (%s)\n", used, strerror(errno));
        return 1;
    }

    size_t len = strlen(json), sent = 0;
    while (sent < len) {
        ssize_t n = write(fd, json + sent, len - sent);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { close(fd); return 1; }
        sent += (size_t)n;
    }
    for (;;) {
        ssize_t n = write(fd, "\n", 1);
        if (n == 1) break;
        if (n < 0 && errno == EINTR) continue;
        close(fd);
        return 1;
    }

    size_t cap = 4096, rlen = 0;
    char *resp = (char *)malloc(cap);
    if (!resp) { close(fd); return 1; }
    ssize_t n;
    while ((n = read(fd, resp + rlen, cap - rlen - 1)) > 0) {
        rlen += (size_t)n;
        if (cap - rlen < 1024) {
            cap *= 2;
            char *nb = (char *)realloc(resp, cap);
            if (!nb) { free(resp); close(fd); return 1; }
            resp = nb;
        }
    }
    resp[rlen] = '\0';
    close(fd);
    *out_resp = resp;
    return 0;
}

static void usage(void) {
    puts("Usage: mterm <command> [args]\n"
         "\n"
         "Commands:\n"
         "  ping                              Check connection to MobileTerminal\n"
         "  list | ls                         List open tabs\n"
         "  open [--cmd C] [--title T] [--cwd D] [--theme N]\n"
         "                                    Open a new tab\n"
         "  man [section] <page>              Open man page in a new tab\n"
         "  clear [--tab ID]                  Clear tab scrollback buffer\n"
         "  close [tab-id]                    Close tab (default: current)\n"
         "  focus <tab-id>                    Switch to tab\n"
         "  title [--tab ID] <text>           Set tab title (empty resets auto title)\n"
         "  send [--tab ID] <text>            Write text to tab PTY\n"
         "  copy [text]                       Copy text or stdin to iOS clipboard\n"
         "  paste                             Print iOS clipboard\n"
         "  notify <title> [message]          Show HUD notification\n"
         "  theme [name]                      List themes or switch active theme\n"
         "  font <name> [size]                Set font family and optional size\n"
         "  reload                            Reload /var/mobileterm config, themes & fonts\n"
         "  screen [--all] [--tab ID]         Print visible screen or full scrollback\n"
         "  help                              Show this help");
}

static int current_tab_id(void) {
    const char *e = getenv("MTERM_TAB_ID");
    return (e && e[0]) ? atoi(e) : -1;
}

int main(int argc, char **argv) {
    if (argc < 2 || strcmp(argv[1], "help") == 0 || strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0) {
        usage();
        return argc < 2 ? 1 : 0;
    }

    const char *cmd = argv[1];
    sbuf_t b;
    sb_init(&b);

    if (strcmp(cmd, "ping") == 0 || strcmp(cmd, "reload") == 0 || strcmp(cmd, "paste") == 0) {
        sb_puts(&b, "{\"cmd\":"); sb_json_str(&b, cmd); sb_putc(&b, '}');
    } else if (strcmp(cmd, "list") == 0 || strcmp(cmd, "ls") == 0) {
        sb_puts(&b, "{\"cmd\":\"list\"}");
    } else if (strcmp(cmd, "open") == 0) {
        const char *ocmd = NULL, *title = NULL, *cwd = NULL, *theme = NULL;
        for (int i = 2; i < argc; i++) {
            const char *arg = argv[i];
            if (strcmp(arg, "--cmd") == 0 || strcmp(arg, "--title") == 0 ||
                strcmp(arg, "--cwd") == 0 || strcmp(arg, "--theme") == 0) {
                if (i + 1 >= argc) {
                    free(b.data);
                    fprintf(stderr, "mterm: option '%s' requires an argument\n", arg);
                    return 1;
                }
                const char *val = argv[++i];
                if (strcmp(arg, "--cmd") == 0) ocmd = val;
                else if (strcmp(arg, "--title") == 0) title = val;
                else if (strcmp(arg, "--cwd") == 0) cwd = val;
                else theme = val;
            } else {
                free(b.data);
                fprintf(stderr, "mterm: unknown option '%s'\n", arg);
                return 1;
            }
        }
        sb_puts(&b, "{\"cmd\":\"open\"");
        if (ocmd)  { sb_puts(&b, ",\"command\":"); sb_json_str(&b, ocmd); }
        if (title) { sb_puts(&b, ",\"title\":"); sb_json_str(&b, title); }
        if (cwd)   { sb_puts(&b, ",\"cwd\":"); sb_json_str(&b, cwd); }
        if (theme) { sb_puts(&b, ",\"theme\":"); sb_json_str(&b, theme); }
        sb_putc(&b, '}');
    } else if (strcmp(cmd, "clear") == 0) {
        int id = current_tab_id();
        for (int i = 2; i < argc; i++) {
            if (strcmp(argv[i], "--tab") == 0 && i + 1 < argc) id = atoi(argv[++i]);
        }
        sb_puts(&b, "{\"cmd\":\"clear\",\"tab\":"); sb_put_int(&b, id); sb_putc(&b, '}');
    } else if (strcmp(cmd, "man") == 0 && argc >= 3) {
        const char *sec = (argc >= 4) ? argv[2] : NULL;
        const char *page = (argc >= 4) ? argv[3] : argv[2];
        sb_puts(&b, "{\"cmd\":\"man\",\"page\":"); sb_json_str(&b, page);
        if (sec) { sb_puts(&b, ",\"section\":"); sb_json_str(&b, sec); }
        sb_putc(&b, '}');
    } else if (strcmp(cmd, "close") == 0) {
        int id = (argc >= 3) ? atoi(argv[2]) : current_tab_id();
        sb_puts(&b, "{\"cmd\":\"close\",\"tab\":"); sb_put_int(&b, id); sb_putc(&b, '}');
    } else if (strcmp(cmd, "focus") == 0 && argc >= 3) {
        sb_puts(&b, "{\"cmd\":\"focus\",\"tab\":"); sb_put_int(&b, atoi(argv[2])); sb_putc(&b, '}');
    } else if (strcmp(cmd, "title") == 0) {
        int id = current_tab_id(), i = 2;
        if (i + 1 < argc && strcmp(argv[i], "--tab") == 0) { id = atoi(argv[i + 1]); i += 2; }
        sb_puts(&b, "{\"cmd\":\"title\",\"tab\":"); sb_put_int(&b, id);
        sb_puts(&b, ",\"text\":"); sb_json_str(&b, i < argc ? argv[i] : "");
        sb_putc(&b, '}');
    } else if (strcmp(cmd, "send") == 0) {
        int id = current_tab_id(), i = 2;
        if (i + 1 < argc && strcmp(argv[i], "--tab") == 0) { id = atoi(argv[i + 1]); i += 2; }
        sb_puts(&b, "{\"cmd\":\"send\",\"tab\":"); sb_put_int(&b, id);
        sb_puts(&b, ",\"text\":");
        if (i < argc) sb_json_str(&b, argv[i]);
        else { char *in = read_stdin_all(); sb_json_str(&b, in ? in : ""); free(in); }
        sb_putc(&b, '}');
    } else if (strcmp(cmd, "copy") == 0) {
        sb_puts(&b, "{\"cmd\":\"copy\",\"text\":");
        if (argc >= 3) sb_json_str(&b, argv[2]);
        else { char *in = read_stdin_all(); sb_json_str(&b, in ? in : ""); free(in); }
        sb_putc(&b, '}');
    } else if (strcmp(cmd, "notify") == 0 && argc >= 3) {
        sb_puts(&b, "{\"cmd\":\"notify\",\"title\":"); sb_json_str(&b, argv[2]);
        if (argc >= 4) { sb_puts(&b, ",\"message\":"); sb_json_str(&b, argv[3]); }
        sb_putc(&b, '}');
    } else if (strcmp(cmd, "theme") == 0) {
        sb_puts(&b, "{\"cmd\":\"theme\"");
        if (argc >= 3) { sb_puts(&b, ",\"name\":"); sb_json_str(&b, argv[2]); }
        sb_putc(&b, '}');
    } else if (strcmp(cmd, "font") == 0 && argc >= 3) {
        sb_puts(&b, "{\"cmd\":\"font\",\"name\":"); sb_json_str(&b, argv[2]);
        if (argc >= 4) {
            char *end = NULL;
            errno = 0;
            double sz = strtod(argv[3], &end);
            if (errno != 0 || end == argv[3] || *end != '\0' || !(sz > 0.0 && sz <= 1024.0)) {
                free(b.data);
                fprintf(stderr, "mterm: invalid font size '%s'\n", argv[3]);
                return 1;
            }
            char num[32];
            snprintf(num, sizeof(num), "%.2f", sz);
            sb_puts(&b, ",\"size\":"); sb_puts(&b, num);
        }
        sb_putc(&b, '}');
    } else if (strcmp(cmd, "screen") == 0) {
        int id = current_tab_id(), all = 0;
        for (int i = 2; i < argc; i++) {
            if (strcmp(argv[i], "--all") == 0) all = 1;
            else if (strcmp(argv[i], "--tab") == 0 && i + 1 < argc) id = atoi(argv[++i]);
        }
        sb_puts(&b, "{\"cmd\":\"screen\",\"tab\":"); sb_put_int(&b, id);
        sb_puts(&b, ",\"all\":"); sb_puts(&b, all ? "true}" : "false}");
    } else {
        free(b.data);
        usage();
        return 1;
    }

    if (!b.data) {
        fputs("mterm: out of memory\n", stderr);
        return 1;
    }

    char *resp = NULL;
    int rc = send_request(b.data, &resp);
    free(b.data);
    if (rc != 0) return rc;

    if (resp && resp[0]) {
        fputs(resp, stdout);
        if (resp[strlen(resp) - 1] != '\n') putchar('\n');
    }
    free(resp);
    return 0;
}
