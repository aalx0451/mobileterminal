/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#ifndef FD_UTILS_H
#define FD_UTILS_H

#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <unistd.h>

static inline void set_cloexec(int fd) {
    if (fd < 0) return;
    int fl = fcntl(fd, F_GETFD);
    if (fl >= 0) fcntl(fd, F_SETFD, fl | FD_CLOEXEC);
}

static inline void set_nonblock(int fd) {
    if (fd < 0) return;
    int fl = fcntl(fd, F_GETFL);
    if (fl >= 0) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
}

static inline void write_all(int fd, const void *buf, size_t len) {
    if (fd < 0 || !buf || len == 0) return;
    const unsigned char *p = (const unsigned char *)buf;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = write(fd, p + sent, len - sent);
        if (n > 0) {
            sent += (size_t)n;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            break;
        }
    }
}

#endif /* FD_UTILS_H */
