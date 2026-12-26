#import "ControlServer.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

@interface ControlServer ()
{
    int _listenFd;
    int _wakePipe[2];
    volatile BOOL _running;
    NSString *_socketPath;
}
@end

static void set_cloexec(int fd) {
    if (fd < 0) return;
    int fl = fcntl(fd, F_GETFD);
    if (fl >= 0) fcntl(fd, F_SETFD, fl | FD_CLOEXEC);
}

static void set_nonblock(int fd) {
    if (fd < 0) return;
    int fl = fcntl(fd, F_GETFL);
    if (fl >= 0) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
}

@implementation ControlServer

- (instancetype)init {
    self = [super init];
    if (self) {
        _listenFd = -1;
        _wakePipe[0] = -1;
        _wakePipe[1] = -1;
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

    if (pipe(_wakePipe) == 0) {
        set_cloexec(_wakePipe[0]);
        set_cloexec(_wakePipe[1]);
        set_nonblock(_wakePipe[0]);
        set_nonblock(_wakePipe[1]);
    } else {
        _wakePipe[0] = -1;
        _wakePipe[1] = -1;
    }

    _listenFd = fd;
    _running = YES;
    [NSThread detachNewThreadSelector:@selector(acceptLoop) toTarget:self withObject:nil];
    return YES;
}

- (void)stop {
    if (!_running && _listenFd < 0) return;
    _running = NO;
    if (_wakePipe[1] >= 0) {
        char b = 1;
        (void)write(_wakePipe[1], &b, 1);
    }
    int fd = _listenFd;
    _listenFd = -1;
    if (fd >= 0) {
        shutdown(fd, SHUT_RDWR);
        close(fd);
    }
    if (_socketPath) {
        unlink([_socketPath UTF8String]);
    }
}

- (void)dealloc {
    [self stop];
    if (_wakePipe[0] >= 0) { close(_wakePipe[0]); _wakePipe[0] = -1; }
    if (_wakePipe[1] >= 0) { close(_wakePipe[1]); _wakePipe[1] = -1; }
}

- (void)acceptLoop {
    @autoreleasepool {
        while (_running) {
            int lfd = _listenFd;
            if (lfd < 0) break;

            struct pollfd fds[2];
            nfds_t nfds = 0;
            fds[nfds].fd = lfd;
            fds[nfds].events = POLLIN;
            fds[nfds].revents = 0;
            nfds++;
            if (_wakePipe[0] >= 0) {
                fds[nfds].fd = _wakePipe[0];
                fds[nfds].events = POLLIN;
                fds[nfds].revents = 0;
                nfds++;
            }

            int rc = poll(fds, nfds, 250);
            if (rc < 0) {
                if (errno == EINTR) continue;
                break;
            }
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
            set_cloexec(cfd);
            int one = 1;
            setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
            @autoreleasepool {
                [self handleClient:cfd];
            }
            close(cfd);
        }
    }
}

- (void)handleClient:(int)cfd {
    NSMutableData *buf = [NSMutableData data];
    char tmp[4096];
    while ([buf length] < 1024 * 1024) {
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
    if ([buf length] == 0) return;

    NSData *trimmed = buf;
    const char *bytes = (const char *)[buf bytes];
    const char *nl = memchr(bytes, '\n', [buf length]);
    if (nl) trimmed = [NSData dataWithBytes:bytes length:(NSUInteger)(nl - bytes)];

    id obj = [NSJSONSerialization JSONObjectWithData:trimmed options:0 error:nil];
    __block NSDictionary *resp = nil;
    if (![obj isKindOfClass:[NSDictionary class]]) {
        resp = @{ @"ok": @NO, @"error": @"invalid json" };
    } else if (_running) {
        dispatch_sync(dispatch_get_main_queue(), ^{
            if (self->_running && self.delegate) {
                resp = [self.delegate controlHandleCommand:(NSDictionary *)obj];
            } else {
                resp = @{ @"ok": @NO, @"error": @"closing" };
            }
        });
    }
    if (!resp) resp = @{ @"ok": @NO, @"error": @"empty response" };

    NSData *out = [NSJSONSerialization dataWithJSONObject:resp options:0 error:nil];
    if (out) {
        (void)write(cfd, [out bytes], [out length]);
        (void)write(cfd, "\n", 1);
    }
}

@end
