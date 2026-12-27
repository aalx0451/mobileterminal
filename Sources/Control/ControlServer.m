/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import "ControlServer.h"
#include "FdUtils.h"
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

@interface ControlServerIOContext : NSObject
@property (nonatomic, assign) int listenFd;
@property (nonatomic, assign) int wakeReadFd;
@property (nonatomic, assign) uint32_t gen;
@end

@implementation ControlServerIOContext
@end

@interface ControlServer ()
{
    int _listenFd;
    int _wakeWriteFd;
    volatile uint32_t _ioGen;
    volatile BOOL _running;
    NSString *_socketPath;
}
@end

@implementation ControlServer

- (instancetype)init {
    self = [super init];
    if (self) {
        _listenFd = -1;
        _wakeWriteFd = -1;
    }
    return self;
}

- (BOOL)running { return _running; }

- (BOOL)startAtPath:(NSString *)socketPath {
    if (_running) return YES;
    _socketPath = [socketPath copy];
    const char *cpath = [socketPath UTF8String];
    if (!cpath) return NO;

    unlink(cpath);

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return NO;
    set_cloexec(fd);

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(cpath) >= sizeof(addr.sun_path)) {
        close(fd);
        return NO;
    }
    strncpy(addr.sun_path, cpath, sizeof(addr.sun_path) - 1);

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        close(fd);
        return NO;
    }
    chmod(cpath, 0600);
    if (listen(fd, 8) < 0) {
        close(fd);
        unlink(cpath);
        return NO;
    }

    int wake[2] = { -1, -1 };
    if (pipe(wake) == 0) {
        set_cloexec(wake[0]);
        set_cloexec(wake[1]);
        set_nonblock(wake[0]);
        set_nonblock(wake[1]);
    } else {
        wake[0] = -1;
        wake[1] = -1;
    }

    uint32_t gen = __sync_add_and_fetch(&_ioGen, 1);
    _wakeWriteFd = wake[1];
    _listenFd = fd;
    _running = YES;
    ControlServerIOContext *ctx = [[ControlServerIOContext alloc] init];
    ctx.listenFd = fd;
    ctx.wakeReadFd = wake[0];
    ctx.gen = gen;
    [NSThread detachNewThreadSelector:@selector(acceptLoop:) toTarget:self withObject:ctx];
    return YES;
}

- (void)stop {
    if (!_running && _listenFd < 0 && _wakeWriteFd < 0) return;
    _running = NO;
    __sync_add_and_fetch(&_ioGen, 1);
    self.delegate = nil;
    _listenFd = -1;

    int wwrite = _wakeWriteFd;
    _wakeWriteFd = -1;
    if (wwrite >= 0) {
        char b = 1;
        (void)write(wwrite, &b, 1);
        close(wwrite);
    }
    if (_socketPath) {
        unlink([_socketPath UTF8String]);
    }
}

- (void)dealloc {
    [self stop];
    if (_wakeWriteFd >= 0) { close(_wakeWriteFd); _wakeWriteFd = -1; }
}

- (void)acceptLoop:(ControlServerIOContext *)ctx {
    @autoreleasepool {
        int lfd = ctx.listenFd;
        int wfd = ctx.wakeReadFd;
        uint32_t gen = ctx.gen;

        while (_running && _ioGen == gen && lfd >= 0) {
            struct pollfd fds[2];
            nfds_t nfds = 0;
            fds[nfds].fd = lfd;
            fds[nfds].events = POLLIN;
            fds[nfds].revents = 0;
            nfds++;
            if (wfd >= 0) {
                fds[nfds].fd = wfd;
                fds[nfds].events = POLLIN;
                fds[nfds].revents = 0;
                nfds++;
            }

            int rc = poll(fds, nfds, 250);
            if (rc < 0) {
                if (errno == EINTR) continue;
                break;
            }
            if (!_running || _ioGen != gen) break;
            if (rc == 0) continue;
            if (nfds > 1 && (fds[1].revents & (POLLIN | POLLHUP | POLLERR))) {
                break;
            }
            if (!(fds[0].revents & POLLIN)) {
                if (fds[0].revents & (POLLHUP | POLLERR | POLLNVAL)) break;
                continue;
            }

            int cfd = accept(lfd, NULL, NULL);
            if (cfd < 0) {
                if (errno == EINTR || errno == EAGAIN) continue;
                break;
            }
            if (!_running || _ioGen != gen) {
                close(cfd);
                break;
            }
            set_cloexec(cfd);
            int one = 1;
            setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
            @autoreleasepool {
                [self handleClient:cfd gen:gen];
            }
            close(cfd);
        }

        if (wfd >= 0) close(wfd);
        if (lfd >= 0) {
            shutdown(lfd, SHUT_RDWR);
            close(lfd);
        }
        if (_ioGen == gen) (void)__sync_bool_compare_and_swap(&_listenFd, lfd, -1);
    }
}

- (void)handleClient:(int)cfd gen:(uint32_t)gen {
    NSMutableData *buf = [NSMutableData data];
    char tmp[4096];
    while ([buf length] < 1024 * 1024) {
        if (!_running || _ioGen != gen) return;
        struct pollfd pfd;
        pfd.fd = cfd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, 2000);
        if (pr <= 0) break;
        ssize_t n = read(cfd, tmp, sizeof(tmp));
        if (n <= 0) break;
        [buf appendBytes:tmp length:(NSUInteger)n];
        if (memchr(tmp, '\n', (size_t)n) != NULL) break;
    }
    if ([buf length] == 0 || !_running || _ioGen != gen) return;

    NSData *trimmed = buf;
    const char *bytes = (const char *)[buf bytes];
    const char *nl = memchr(bytes, '\n', [buf length]);
    if (nl) trimmed = [NSData dataWithBytes:bytes length:(NSUInteger)(nl - bytes)];

    id obj = [NSJSONSerialization JSONObjectWithData:trimmed options:0 error:nil];
    __block NSDictionary *resp = nil;
    if (![obj isKindOfClass:[NSDictionary class]]) {
        resp = @{ @"ok": @NO, @"error": @"invalid json" };
    } else if (_running && _ioGen == gen) {
        dispatch_sync(dispatch_get_main_queue(), ^{
            id<ControlServerDelegate> del = self.delegate;
            if (self->_running && self->_ioGen == gen && del) {
                resp = [del controlHandleCommand:(NSDictionary *)obj];
            } else {
                resp = @{ @"ok": @NO, @"error": @"closing" };
            }
        });
    }
    if (!resp) resp = @{ @"ok": @NO, @"error": @"empty response" };

    NSData *out = [NSJSONSerialization dataWithJSONObject:resp options:0 error:nil];
    if (out) {
        write_all(cfd, [out bytes], [out length]);
        write_all(cfd, "\n", 1);
    }
}

@end
