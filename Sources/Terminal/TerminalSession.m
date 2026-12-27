/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import "TerminalSession.h"
#import "Settings.h"
#import "Themes.h"
#include "FdUtils.h"

#include <poll.h>
#include <pwd.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>
#include <util.h>

@interface TerminalIOContext : NSObject
@property (nonatomic, assign) int masterFd;
@property (nonatomic, assign) int wakeReadFd;
@property (nonatomic, assign) uint32_t gen;
@end

@implementation TerminalIOContext
@end

@interface TerminalSession ()
{
    int _tabId;
    vt_term_t *_vt;
    int _masterFd;
    int _wakeWriteFd;
    pid_t _pid;
    volatile int _closed;
    volatile uint32_t _ioGen;
    volatile BOOL _running;
    volatile BOOL _hasExited;
    int _exitStatus;
    BOOL _hasUnreadBell;
    int _progressState;
    int _progressValue;
    volatile BOOL _redrawScheduled;
    int _cols;
    int _rows;
    int _pxW;
    int _pxH;
    NSString *_initialCommand;
    NSString *_initialCwd;
    NSString *_themeName;
    NSArray *_directArgv;
    BOOL _formatManOverstrike;
    BOOL _scrollToTopOnExit;
    uint32_t _paletteOvr[256];
    BOOL _hasPaletteOvr[256];
    uint32_t _fgOvr;
    BOOL _hasFgOvr;
    uint32_t _bgOvr;
    BOOL _hasBgOvr;
    uint32_t _cursorOvr;
    BOOL _hasCursorOvr;
    NSUInteger _paletteVersion;
    NSString *_oscTitle;
    NSString *_displayTitle;
    NSString *_fgProcess;
    NSString *_pendingFg;
    int _pendingFgCount;
    NSString *_cwd;
    NSString *_userHome;
}
- (void)handleWritePty:(const char *)data len:(size_t)len;
- (void)handleTitle:(const char *)title;
- (void)handleCwd:(const char *)uri;
- (void)handleBell;
- (void)handleCopyClipboard:(const char *)utf8 len:(size_t)len;
- (void)handleReadClipboard:(char)selection;
- (void)handlePaletteChanged:(int)index rgb:(uint32_t)rgb reset:(BOOL)reset;
- (void)handleDefaultColorChanged:(int)which rgb:(uint32_t)rgb reset:(BOOL)reset;
- (BOOL)handleQueryColor:(int)which index:(int)index r:(uint8_t *)r g:(uint8_t *)g b:(uint8_t *)b;
- (void)handleProgressChanged:(int)state progress:(int)progress;
@end

static void cb_write_pty(void *ctx, const char *data, size_t len) {
    [(__bridge TerminalSession *)ctx handleWritePty:data len:len];
}
static void cb_set_title(void *ctx, const char *title) {
    [(__bridge TerminalSession *)ctx handleTitle:title];
}
static void cb_set_cwd(void *ctx, const char *uri) {
    [(__bridge TerminalSession *)ctx handleCwd:uri];
}
static void cb_bell(void *ctx) {
    [(__bridge TerminalSession *)ctx handleBell];
}
static void cb_copy_clipboard(void *ctx, const char *utf8, size_t len) {
    [(__bridge TerminalSession *)ctx handleCopyClipboard:utf8 len:len];
}
static void cb_read_clipboard(void *ctx, char selection) {
    [(__bridge TerminalSession *)ctx handleReadClipboard:selection];
}
static void cb_palette_changed(void *ctx, int index, uint32_t rgb, bool reset) {
    [(__bridge TerminalSession *)ctx handlePaletteChanged:index rgb:rgb reset:reset];
}
static void cb_default_color_changed(void *ctx, int which, uint32_t rgb, bool reset) {
    [(__bridge TerminalSession *)ctx handleDefaultColorChanged:which rgb:rgb reset:reset];
}
static bool cb_query_color(void *ctx, int which, int index, uint8_t *r, uint8_t *g, uint8_t *b) {
    return [(__bridge TerminalSession *)ctx handleQueryColor:which index:index r:r g:g b:b];
}
static void cb_progress_changed(void *ctx, int state, int progress) {
    [(__bridge TerminalSession *)ctx handleProgressChanged:state progress:progress];
}

static BOOL IsShellName(NSString *name) {
    if (!name || [name length] == 0) return YES;
    NSString *n = [name lowercaseString];
    if ([n hasPrefix:@"-"]) n = [n substringFromIndex:1];
    return [n isEqualToString:@"sh"] ||
           [n isEqualToString:@"bash"] ||
           [n isEqualToString:@"zsh"] ||
           [n isEqualToString:@"dash"] ||
           [n isEqualToString:@"oksh"] ||
           [n isEqualToString:@"ksh"] ||
           [n isEqualToString:@"fish"] ||
           [n isEqualToString:@"csh"] ||
           [n isEqualToString:@"tcsh"] ||
           [n isEqualToString:@"login"];
}

static NSString *ShortenPath(NSString *path, NSString *home) {
    if (!path || [path length] == 0) return nil;
    if ([path hasPrefix:@"file://"]) {
        NSURL *u = [NSURL URLWithString:path];
        if (u && u.path) path = u.path;
    }
    if ([path hasSuffix:@"/"] && [path length] > 1) {
        path = [path substringToIndex:[path length] - 1];
    }
    if (home && [home length] > 1 && [path isEqualToString:home]) return @"~";
    if (home && [home length] > 1 && [path hasPrefix:[home stringByAppendingString:@"/"]]) {
        return [@"~" stringByAppendingString:[path substringFromIndex:[home length]]];
    }
    NSArray *parts = [path pathComponents];
    if ([parts count] > 4) {
        return [NSString stringWithFormat:@"\u2026/%@/%@",
                parts[[parts count] - 2], parts[[parts count] - 1]];
    }
    return path;
}

static NSString *LookupProcessName(pid_t pid) {
    if (pid <= 0) return nil;
    int mib[3] = { CTL_KERN, KERN_PROCARGS2, pid };
    size_t sz = 0;
    if (sysctl(mib, 3, NULL, &sz, NULL, 0) == 0 && sz > sizeof(int) && sz < 131072) {
        char *buf = (char *)malloc(sz);
        if (buf) {
            if (sysctl(mib, 3, buf, &sz, NULL, 0) == 0 && sz > sizeof(int)) {
                const char *execp = buf + sizeof(int);
                const char *end = buf + sz;
                const char *base = execp;
                for (const char *p = execp; p < end && *p != '\0'; p++) {
                    if (*p == '/') base = p + 1;
                }
                if (base < end && *base != '\0') {
                    NSString *res = [NSString stringWithUTF8String:base];
                    free(buf);
                    if ([res length] > 0) return res;
                }
            }
            free(buf);
        }
    }
    int pmib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, pid };
    struct kinfo_proc kp;
    memset(&kp, 0, sizeof(kp));
    sz = sizeof(kp);
    if (sysctl(pmib, 4, &kp, &sz, NULL, 0) == 0 && sz == sizeof(kp) && kp.kp_proc.p_comm[0] != '\0') {
        return [NSString stringWithUTF8String:kp.kp_proc.p_comm];
    }
    return nil;
}

static void close_inherited_fds(void) {
    int maxfd = getdtablesize();
    if (maxfd <= 0 || maxfd > 1024) maxfd = 1024;
    for (int fd = 3; fd < maxfd; fd++) {
        close(fd);
    }
}

typedef struct {
    BOOL userExists;
    BOOL hasDirectArgv;
    int directArgc;
    char directArgv[8][256];
    char directPath[512];
    uid_t myUid;
    uid_t targetUid;
    char user[128];
    char home[512];
    char shell[256];
    char cwd[1024];
    char envTerm[64];
    char envColorTerm[64];
    char envPath[256];
    char envSock[128];
    char envTab[32];
    char envHome[544];
    char envUser[160];
    char envLogname[160];
    char envShell[288];
} SpawnConfig;

static void exec_prepared_shell(const SpawnConfig *cfg) {
    close_inherited_fds();

    if (!cfg->userExists) {
        const char *msg = "\r\n\x1b[31mUser does not exist.\x1b[0m\r\n";
        (void)write(STDERR_FILENO, msg, strlen(msg));
        _exit(1);
    }

    const char *envp[16];
    int ei = 0;
    envp[ei++] = cfg->envTerm;
    envp[ei++] = cfg->envColorTerm;
    envp[ei++] = cfg->envPath;
    envp[ei++] = cfg->envSock;
    envp[ei++] = cfg->envTab;

    if (cfg->hasDirectArgv && cfg->directArgc > 0) {
        envp[ei++] = cfg->envHome;
        envp[ei++] = cfg->envUser;
        envp[ei++] = cfg->envLogname;
        envp[ei++] = cfg->envShell;
        envp[ei++] = "PAGER=cat";
        envp[ei++] = "MANPAGER=cat";
        envp[ei] = NULL;
        char *argv[9];
        for (int i = 0; i < cfg->directArgc; i++) argv[i] = (char *)cfg->directArgv[i];
        argv[cfg->directArgc] = NULL;
        (void)chdir(cfg->cwd[0] ? cfg->cwd : cfg->home);
        if (cfg->directPath[0]) {
            execve(cfg->directPath, argv, (char *const *)envp);
        }
        const char *pre = "\r\n\x1b[31m";
        const char *cmdName = argv[0] ? argv[0] : "command";
        const char *post = ": command unavailable.\x1b[0m\r\n";
        (void)write(STDERR_FILENO, pre, strlen(pre));
        (void)write(STDERR_FILENO, cmdName, strlen(cmdName));
        (void)write(STDERR_FILENO, post, strlen(post));
        _exit(127);
    }

    if (cfg->targetUid != cfg->myUid) {
        envp[ei] = NULL;
        char *const login_argv[] = { "login", (char *)cfg->user, NULL };
        char *const su_argv[]    = { "su", "-", (char *)cfg->user, NULL };
        if (access("/usr/bin/login", X_OK) == 0) execve("/usr/bin/login", login_argv, (char *const *)envp);
        if (access("/bin/login", X_OK) == 0)     execve("/bin/login", login_argv, (char *const *)envp);
        if (access("/usr/bin/su", X_OK) == 0)    execve("/usr/bin/su", su_argv, (char *const *)envp);
        const char *msg = "\r\n\x1b[31mlogin utility unavailable.\x1b[0m\r\n";
        (void)write(STDERR_FILENO, msg, strlen(msg));
        _exit(1);
    }

    envp[ei++] = cfg->envHome;
    envp[ei++] = cfg->envUser;
    envp[ei++] = cfg->envLogname;
    envp[ei++] = cfg->envShell;
    envp[ei] = NULL;

    (void)chdir(cfg->cwd[0] ? cfg->cwd : cfg->home);

    char *const login_argv[] = { "login", "-fp", (char *)cfg->user, NULL };
    if (access("/usr/bin/login", X_OK) == 0) execve("/usr/bin/login", login_argv, (char *const *)envp);
    if (access("/bin/login", X_OK) == 0)     execve("/bin/login", login_argv, (char *const *)envp);

    if (cfg->shell[0] && access(cfg->shell, X_OK) == 0) {
        char *const sh_argv[] = { (char *)cfg->shell, "-l", NULL };
        execve(cfg->shell, sh_argv, (char *const *)envp);
    }
    if (access("/usr/bin/bash", X_OK) == 0) {
        char *const bash_argv[] = { "-bash", NULL };
        execve("/usr/bin/bash", bash_argv, (char *const *)envp);
    }
    char *const sh_argv[] = { "-sh", NULL };
    execve("/bin/sh", sh_argv, (char *const *)envp);
    _exit(127);
}

typedef struct {
    unsigned char carry[64];
    size_t carryLen;
    int curAttr;
} OverstrikeFilter;

static size_t os_utf8_len(unsigned char b) {
    if (b < 0x80) return 1;
    if ((b & 0xE0) == 0xC0) return 2;
    if ((b & 0xF0) == 0xE0) return 3;
    if ((b & 0xF8) == 0xF0) return 4;
    return 1;
}

static void os_set_attr(OverstrikeFilter *f, vt_term_t *vt, int want) {
    if (f->curAttr == want) return;
    if (f->curAttr != 0) {
        static const char rst[] = "\x1b[0m";
        vt_term_feed(vt, rst, sizeof(rst) - 1);
    }
    if (want & 1) {
        static const char bld[] = "\x1b[1m";
        vt_term_feed(vt, bld, sizeof(bld) - 1);
    }
    if (want & 4) {
        static const char uln[] = "\x1b[4m";
        vt_term_feed(vt, uln, sizeof(uln) - 1);
    }
    f->curAttr = want;
}

static void os_feed(OverstrikeFilter *f, vt_term_t *vt, const unsigned char *in, size_t inLen, BOOL flushAll) {
    size_t total = f->carryLen + inLen;
    if (total == 0) return;

    unsigned char stackBuf[16384 + 64];
    unsigned char *buf = stackBuf;
    if (total > sizeof(stackBuf)) {
        buf = (unsigned char *)malloc(total);
        if (!buf) return;
    }
    if (f->carryLen > 0) memcpy(buf, f->carry, f->carryLen);
    if (inLen > 0) memcpy(buf + f->carryLen, in, inLen);
    f->carryLen = 0;

    size_t i = 0;
    while (i < total) {
        unsigned char b = buf[i];
        if (b == '\r' || b == '\n' || b == '\x1b' || b < 0x20) {
            if (b != 0x08) os_set_attr(f, vt, 0);
            vt_term_feed(vt, (const char *)&buf[i], 1);
            i++;
            continue;
        }

        if (b >= 0x20 && b < 0x7F) {
            size_t runEnd = i + 1;
            while (runEnd < total && buf[runEnd] >= 0x20 && buf[runEnd] < 0x7F) {
                runEnd++;
            }
            if ((runEnd < total && buf[runEnd] == 0x08) || (!flushAll && runEnd == total)) {
                runEnd--;
            }
            if (runEnd > i) {
                os_set_attr(f, vt, 0);
                vt_term_feed(vt, (const char *)&buf[i], runEnd - i);
                i = runEnd;
                continue;
            }
        }

        size_t len1 = os_utf8_len(b);
        if (i + len1 > total) break;
        if (!flushAll && i + len1 == total) break;

        size_t pos = i + len1;
        const unsigned char *outCh = &buf[i];
        size_t outLen = len1;
        int wantAttr = 0;
        BOOL incomplete = NO;

        while (pos < total && buf[pos] == 0x08) {
            if (pos + 1 >= total) {
                if (!flushAll) { incomplete = YES; break; }
                pos++;
                break;
            }
            size_t len2 = os_utf8_len(buf[pos + 1]);
            if (pos + 1 + len2 > total) {
                if (!flushAll) { incomplete = YES; break; }
                break;
            }
            const unsigned char *c2 = &buf[pos + 1];
            BOOL outIsUs = (outLen == 1 && outCh[0] == '_');
            BOOL c2IsUs = (len2 == 1 && c2[0] == '_');
            if (outIsUs && !c2IsUs) {
                wantAttr |= 4;
                outCh = c2;
                outLen = len2;
            } else if (c2IsUs && !outIsUs) {
                wantAttr |= 4;
            } else if (outLen == len2 && memcmp(outCh, c2, len2) == 0) {
                wantAttr |= (outIsUs ? 4 : 1);
            } else if (outLen == 1 && len2 == 1 &&
                       ((outCh[0] == '+' && c2[0] == 'o') || (outCh[0] == 'o' && c2[0] == '+'))) {
                outCh = (const unsigned char *)"\xe2\x80\xa2";
                outLen = 3;
            } else {
                outCh = c2;
                outLen = len2;
            }
            pos += 1 + len2;
            if (!flushAll && pos == total) {
                incomplete = YES;
                break;
            }
        }

        if (incomplete) break;

        os_set_attr(f, vt, wantAttr);
        vt_term_feed(vt, (const char *)outCh, outLen);
        i = pos;
    }

    if (i < total) {
        size_t rem = total - i;
        if (rem > sizeof(f->carry)) rem = sizeof(f->carry);
        memcpy(f->carry, buf + i, rem);
        f->carryLen = rem;
    }
    if (flushAll) {
        os_set_attr(f, vt, 0);
        f->carryLen = 0;
    }
    if (buf != stackBuf) free(buf);
}

@implementation TerminalSession

- (NSInteger)effectiveThemeIndex {
    if (_themeName && [_themeName length] > 0) {
        NSInteger idx = [TerminalTheme indexOfThemeNamed:_themeName];
        if (idx >= 0) return idx;
    }
    return [AppSettings sharedSettings].themeIndex;
}

- (int)tabId { return _tabId; }
- (vt_term_t *)vt { return _vt; }
- (BOOL)running { return _running; }
- (BOOL)hasExited { return _hasExited; }
- (int)exitStatus { return _exitStatus; }
- (BOOL)hasUnreadBell { return _hasUnreadBell; }
- (int)progressState { return _progressState; }
- (int)progressValue { return _progressValue; }
- (pid_t)childPid { return _pid; }
- (NSString *)oscTitle { return _oscTitle ?: @""; }
- (NSString *)displayTitle { return _displayTitle ?: NSLocalizedString(@"TAB_TERMINAL", nil); }
- (NSString *)foregroundProcess { return _fgProcess ?: @""; }
- (NSString *)cwd { return _cwd ?: @""; }
- (NSUInteger)paletteVersion { return _paletteVersion; }
- (uint32_t *)paletteOverrides { return _paletteOvr; }
- (BOOL *)hasPaletteOverrides { return _hasPaletteOvr; }
- (uint32_t)fgOverride { return _fgOvr; }
- (BOOL)hasFgOverride { return _hasFgOvr; }
- (uint32_t)bgOverride { return _bgOvr; }
- (BOOL)hasBgOverride { return _hasBgOvr; }
- (uint32_t)cursorOverride { return _cursorOvr; }
- (BOOL)hasCursorOverride { return _hasCursorOvr; }

- (instancetype)initWithTabId:(int)tabId
                         cols:(int)cols
                         rows:(int)rows
                scrollbackMax:(int)scrollbackMax
               initialCommand:(NSString *)cmd
                   initialCwd:(NSString *)cwd {
    self = [super init];
    if (self) {
        _tabId = tabId;
        _masterFd = -1;
        _wakeWriteFd = -1;
        _pid = -1;
        _cols = cols < 2 ? 80 : cols;
        _rows = rows < 1 ? 24 : rows;
        _initialCommand = [cmd copy];
        _initialCwd = [cwd copy];
        _displayTitle = NSLocalizedString(@"TAB_TERMINAL", nil);

        vt_callbacks_t cb;
        memset(&cb, 0, sizeof(cb));
        cb.ctx = (__bridge void *)self;
        cb.write_pty = cb_write_pty;
        cb.set_title = cb_set_title;
        cb.set_icon_title = cb_set_title;
        cb.set_cwd = cb_set_cwd;
        cb.bell = cb_bell;
        cb.copy_clipboard = cb_copy_clipboard;
        cb.read_clipboard = cb_read_clipboard;
        cb.palette_changed = cb_palette_changed;
        cb.default_color_changed = cb_default_color_changed;
        cb.query_color = cb_query_color;
        cb.progress_changed = cb_progress_changed;

        _vt = vt_term_new(_cols, _rows, scrollbackMax, &cb);
    }
    return self;
}

- (void)dealloc {
    [self close];
    if (_wakeWriteFd >= 0) { close(_wakeWriteFd); _wakeWriteFd = -1; }
    if (_vt) {
        vt_term_free(_vt);
        _vt = NULL;
    }
}

- (void)clearUnreadBell {
    _hasUnreadBell = NO;
}

- (NSString *)runningForegroundProcessName {
    if (_hasExited || !_running || _directArgv != nil) return nil;
    NSString *fg = nil;
    if (_masterFd >= 0) {
        pid_t pg = tcgetpgrp(_masterFd);
        if (pg > 0) fg = LookupProcessName(pg);
    }
    if (!fg) fg = _fgProcess;
    if (!fg || [fg length] == 0 || IsShellName(fg)) return nil;
    return fg;
}

- (void)start {
    if (_running) return;
    _closed = NO;
    _hasExited = NO;
    _exitStatus = 0;

    struct winsize ws;
    memset(&ws, 0, sizeof(ws));
    ws.ws_col = (unsigned short)_cols;
    ws.ws_row = (unsigned short)_rows;
    ws.ws_xpixel = (unsigned short)_pxW;
    ws.ws_ypixel = (unsigned short)_pxH;

    AppSettings *s = [AppSettings sharedSettings];
    NSString *user = [s.loginUser length] ? s.loginUser : @"mobile";
    struct passwd *pw = getpwnam([user UTF8String]);
    _userHome = (pw && pw->pw_dir) ? [NSString stringWithUTF8String:pw->pw_dir] : @"/var/mobile";

    SpawnConfig cfg;
    memset(&cfg, 0, sizeof(cfg));
    cfg.myUid = getuid();
    cfg.userExists = (pw != NULL);
    if (pw) {
        cfg.targetUid = pw->pw_uid;
        strncpy(cfg.user, pw->pw_name ? pw->pw_name : [user UTF8String], sizeof(cfg.user) - 1);
        strncpy(cfg.home, (pw->pw_dir && pw->pw_dir[0]) ? pw->pw_dir : "/var/mobile", sizeof(cfg.home) - 1);
        strncpy(cfg.shell, (pw->pw_shell && pw->pw_shell[0]) ? pw->pw_shell : "/bin/sh", sizeof(cfg.shell) - 1);
    } else {
        strncpy(cfg.user, [user UTF8String], sizeof(cfg.user) - 1);
    }
    if (_initialCwd && [_initialCwd length] > 0) {
        strncpy(cfg.cwd, [_initialCwd UTF8String], sizeof(cfg.cwd) - 1);
    }
    if (_directArgv && [_directArgv count] > 0) {
        cfg.userExists = YES;
        cfg.hasDirectArgv = YES;
        int argc = 0;
        for (NSString *arg in _directArgv) {
            if (argc >= 8) break;
            if (![arg isKindOfClass:[NSString class]]) continue;
            strncpy(cfg.directArgv[argc], [arg UTF8String], sizeof(cfg.directArgv[argc]) - 1);
            argc++;
        }
        cfg.directArgc = argc;
        if (argc > 0 && cfg.directArgv[0][0] == '/' && access(cfg.directArgv[0], X_OK) == 0) {
            strncpy(cfg.directPath, cfg.directArgv[0], sizeof(cfg.directPath) - 1);
        }
    }
    snprintf(cfg.envTerm, sizeof(cfg.envTerm), "TERM=xterm-256color");
    snprintf(cfg.envColorTerm, sizeof(cfg.envColorTerm), "COLORTERM=truecolor");
    snprintf(cfg.envPath, sizeof(cfg.envPath), "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin");
    snprintf(cfg.envSock, sizeof(cfg.envSock), "MTERM_SOCKET=%s", [[s activeSocketPath] UTF8String]);
    snprintf(cfg.envTab, sizeof(cfg.envTab), "MTERM_TAB_ID=%d", _tabId);
    snprintf(cfg.envHome, sizeof(cfg.envHome), "HOME=%s", cfg.home);
    snprintf(cfg.envUser, sizeof(cfg.envUser), "USER=%s", cfg.user);
    snprintf(cfg.envLogname, sizeof(cfg.envLogname), "LOGNAME=%s", cfg.user);
    snprintf(cfg.envShell, sizeof(cfg.envShell), "SHELL=%s", cfg.shell);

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

    int master = -1;
    pid_t pid = forkpty(&master, NULL, NULL, &ws);
    if (pid < 0) {
        if (wake[0] >= 0) close(wake[0]);
        if (wake[1] >= 0) close(wake[1]);
        const char *msg = "\r\n\x1b[31mFailed to fork child process.\x1b[0m\r\n";
        vt_term_lock(_vt);
        vt_term_feed(_vt, msg, strlen(msg));
        vt_term_unlock(_vt);
        _hasExited = YES;
        _exitStatus = -1;
        [self scheduleRedraw];
        return;
    }
    if (pid == 0) {
        if (wake[0] >= 0) close(wake[0]);
        if (wake[1] >= 0) close(wake[1]);
        exec_prepared_shell(&cfg);
    }

    set_cloexec(master);
    uint32_t gen = __sync_add_and_fetch(&_ioGen, 1);
    _wakeWriteFd = wake[1];
    _masterFd = master;
    _pid = pid;
    _running = YES;
    _displayTitle = [user isEqualToString:@"mobile"] ? @"~" : user;

    TerminalIOContext *ctx = [[TerminalIOContext alloc] init];
    ctx.masterFd = master;
    ctx.wakeReadFd = wake[0];
    ctx.gen = gen;
    [NSThread detachNewThreadSelector:@selector(ioLoop:) toTarget:self withObject:ctx];

    NSString *cmd = _initialCommand;
    if (!_directArgv && cmd && [cmd length] > 0 && pw && pw->pw_uid == getuid()) {
        struct stat st;
        const char *cstr = [cmd UTF8String];
        if (stat(cstr, &st) == 0 && S_ISDIR(st.st_mode)) {
            NSString *cdCmd = [NSString stringWithFormat:@"cd '%@'\r",
                [cmd stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
            [self writeString:cdCmd];
        } else {
            [self writeString:[cmd stringByAppendingString:@"\r"]];
        }
    }
}

- (void)restart {
    id<TerminalSessionDelegate> savedDelegate = self.delegate;
    [self close];
    self.delegate = savedDelegate;
    vt_term_lock(_vt);
    vt_term_reset(_vt, true);
    memset(_hasPaletteOvr, 0, sizeof(_hasPaletteOvr));
    _hasFgOvr = NO;
    _hasBgOvr = NO;
    _hasCursorOvr = NO;
    _paletteVersion++;
    vt_term_unlock(_vt);
    _oscTitle = nil;
    _overrideTitle = nil;
    _fgProcess = nil;
    _cwd = nil;
    _initialCommand = nil;
    _hasUnreadBell = NO;
    _progressState = 0;
    _progressValue = 0;
    [self start];
    [self scheduleRedraw];
    if ([self.delegate respondsToSelector:@selector(terminalSessionTitleChanged:title:)]) {
        [self.delegate terminalSessionTitleChanged:self title:[self displayTitle]];
    }
}

- (void)close {
    if (!__sync_bool_compare_and_swap(&_closed, 0, 1)) return;
    __sync_add_and_fetch(&_ioGen, 1);
    _running = NO;
    self.delegate = nil;

    _masterFd = -1;
    pid_t pid = _pid;
    _pid = -1;

    int wwrite = _wakeWriteFd;
    _wakeWriteFd = -1;
    if (wwrite >= 0) {
        char b = 1;
        (void)write(wwrite, &b, 1);
        close(wwrite);
    }

    if (pid > 0) {
        if (killpg(pid, SIGHUP) != 0) kill(pid, SIGHUP);
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            int st = 0;
            for (int i = 0; i < 6; i++) {
                pid_t r = waitpid(pid, &st, WNOHANG);
                if (r == pid || (r < 0 && errno == ECHILD)) return;
                usleep(50000);
            }
            if (killpg(pid, SIGKILL) != 0) kill(pid, SIGKILL);
            (void)waitpid(pid, &st, WNOHANG);
        });
    }
}

- (void)ioLoop:(TerminalIOContext *)ctx {
    @autoreleasepool {
        char buf[16384];
        int fd = ctx.masterFd;
        int wfd = ctx.wakeReadFd;
        uint32_t gen = ctx.gen;
        BOOL syncPending = NO;
        BOOL useOsFilter = _formatManOverstrike;
        OverstrikeFilter osFilter;
        memset(&osFilter, 0, sizeof(osFilter));

        while (!_closed && _ioGen == gen && fd >= 0) {
            struct pollfd fds[2];
            nfds_t nfds = 0;
            fds[nfds].fd = fd;
            fds[nfds].events = POLLIN;
            fds[nfds].revents = 0;
            nfds++;
            if (wfd >= 0) {
                fds[nfds].fd = wfd;
                fds[nfds].events = POLLIN;
                fds[nfds].revents = 0;
                nfds++;
            }

            int pr = poll(fds, nfds, syncPending ? 50 : 200);
            if (pr < 0) {
                if (errno == EINTR) continue;
                break;
            }
            if (_closed || _ioGen != gen) break;
            if (pr == 0) {
                if (useOsFilter && osFilter.carryLen > 0) {
                    vt_term_lock(_vt);
                    if (!_closed && _ioGen == gen) {
                        os_feed(&osFilter, _vt, NULL, 0, YES);
                    }
                    vt_term_unlock(_vt);
                    if (!_closed && _ioGen == gen) [self scheduleRedraw];
                }
                if (syncPending) {
                    vt_term_lock(_vt);
                    bool sync = (!_closed && _ioGen == gen) ? vt_term_sync_output(_vt) : false;
                    vt_term_unlock(_vt);
                    if (!sync) {
                        syncPending = NO;
                        if (!_closed && _ioGen == gen) [self scheduleRedraw];
                    }
                }
                continue;
            }
            if (nfds > 1 && (fds[1].revents & (POLLIN | POLLHUP | POLLERR))) break;
            if (fds[0].revents & (POLLIN | POLLHUP | POLLERR)) {
                ssize_t n = read(fd, buf, sizeof(buf));
                if (n > 0) {
                    if (_closed || _ioGen != gen) break;
                    vt_term_lock(_vt);
                    if (_closed || _ioGen != gen) {
                        vt_term_unlock(_vt);
                        break;
                    }
                    if (useOsFilter) {
                        os_feed(&osFilter, _vt, (const unsigned char *)buf, (size_t)n, NO);
                    } else {
                        vt_term_feed(_vt, buf, (size_t)n);
                    }
                    bool sync = vt_term_sync_output(_vt);
                    vt_term_unlock(_vt);
                    if (sync) {
                        syncPending = YES;
                    } else {
                        syncPending = NO;
                        [self scheduleRedraw];
                    }
                } else if (n < 0 && errno == EINTR) {
                    continue;
                } else {
                    break;
                }
            }
        }

        if (wfd >= 0) close(wfd);
        if (_closed || _ioGen != gen) {
            if (fd >= 0) close(fd);
            return;
        }

        if (useOsFilter && (osFilter.carryLen > 0 || osFilter.curAttr != 0)) {
            vt_term_lock(_vt);
            if (!_closed && _ioGen == gen) os_feed(&osFilter, _vt, NULL, 0, YES);
            vt_term_unlock(_vt);
        }

        int exitStatus = 0;
        pid_t pid = _pid;
        if (pid > 0) {
            int st = 0;
            for (int i = 0; i < 20; i++) {
                pid_t r = waitpid(pid, &st, WNOHANG);
                if (r == pid) {
                    if (WIFEXITED(st)) exitStatus = WEXITSTATUS(st);
                    else if (WIFSIGNALED(st)) exitStatus = 128 + WTERMSIG(st);
                    break;
                }
                if (r < 0 && errno == ECHILD) break;
                if (_closed || _ioGen != gen) break;
                usleep(25000);
            }
            if (_ioGen == gen) (void)__sync_bool_compare_and_swap(&_pid, pid, -1);
        }

        if (_ioGen == gen) (void)__sync_bool_compare_and_swap(&_masterFd, fd, -1);
        if (fd >= 0) close(fd);
        if (_closed || _ioGen != gen) return;
        _running = NO;

        if (!_closed && _ioGen == gen) {
            _hasExited = YES;
            _exitStatus = exitStatus;
            _progressState = 0;
            _progressValue = 0;
            ExitAction act = [AppSettings sharedSettings].exitAction;
            if (act == ExitActionClose && _scrollToTopOnExit) {
                act = ExitActionLine;
            }
            vt_term_lock(_vt);
            if (_closed || _ioGen != gen) {
                vt_term_unlock(_vt);
                return;
            }
            if (act == ExitActionLine) {
                NSString *exitMsg = (exitStatus != 0)
                    ? [NSString stringWithFormat:NSLocalizedString(@"PROC_EXITED_FMT", nil), exitStatus]
                    : NSLocalizedString(@"PROC_COMPLETED", nil);
                NSString *line = [NSString stringWithFormat:@"\r\n\x1b[0m\x1b[?25l%@\r\n", exitMsg];
                const char *utf8 = [line UTF8String];
                if (utf8) vt_term_feed(_vt, utf8, strlen(utf8));
            } else if (act == ExitActionNone) {
                static const char hideCur[] = "\x1b[?25l";
                vt_term_feed(_vt, hideCur, sizeof(hideCur) - 1);
            }
            if (_scrollToTopOnExit) {
                vt_term_set_scrollback_offset(_vt, vt_term_scrollback_count(_vt));
            }
            vt_term_unlock(_vt);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_closed || self->_ioGen != gen) return;
                [self scheduleRedraw];
                if ([self.delegate respondsToSelector:@selector(terminalSessionDidExit:status:)]) {
                    [self.delegate terminalSessionDidExit:self status:exitStatus];
                }
            });
        }
    }
}

- (void)refreshSmartTitle {
    if (_overrideTitle && [_overrideTitle length] > 0) {
        if (![_displayTitle isEqualToString:_overrideTitle]) {
            _displayTitle = [_overrideTitle copy];
            if ([self.delegate respondsToSelector:@selector(terminalSessionTitleChanged:title:)])
                [self.delegate terminalSessionTitleChanged:self title:_displayTitle];
        }
        return;
    }

    NSString *fg = nil;
    if (_masterFd >= 0 && _running) {
        pid_t pg = tcgetpgrp(_masterFd);
        if (pg > 0) fg = LookupProcessName(pg);
        if (!fg && _pid > 0) fg = LookupProcessName(_pid);
    }

    BOOL fgIsShell = IsShellName(fg);
    if (!fgIsShell && fg && ![fg isEqualToString:_fgProcess]) {
        if ([fg isEqualToString:_pendingFg]) {
            _pendingFgCount++;
        } else {
            _pendingFg = [fg copy];
            _pendingFgCount = 1;
        }
        if (_pendingFgCount < 2) {
            return;
        }
    }
    _pendingFg = nil;
    _pendingFgCount = 0;
    _fgProcess = fg;

    NSString *next = nil;
    if (_hasExited) {
        next = _fgProcess ?: NSLocalizedString(@"TAB_EXITED", nil);
    } else if (fg && !fgIsShell) {
        next = (_oscTitle && [_oscTitle length] > 0) ? _oscTitle : fg;
    } else {
        if (_cwd && [_cwd length] > 0) next = ShortenPath(_cwd, _userHome);
        if (!next && _oscTitle && [_oscTitle length] > 0) next = _oscTitle;
        if (!next) next = fg ?: NSLocalizedString(@"TAB_SHELL", nil);
    }

    if (next && ![next isEqualToString:_displayTitle]) {
        _displayTitle = [next copy];
        if ([self.delegate respondsToSelector:@selector(terminalSessionTitleChanged:title:)]) {
            [self.delegate terminalSessionTitleChanged:self title:_displayTitle];
        }
    }
}

- (void)scheduleRedraw {
    if (_redrawScheduled) return;
    _redrawScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_redrawScheduled = NO;
        if ([self.delegate respondsToSelector:@selector(terminalSessionNeedsRedraw:)]) {
            [self.delegate terminalSessionNeedsRedraw:self];
        }
    });
}

- (void)resizeCols:(int)cols rows:(int)rows pixelWidth:(int)pxW pixelHeight:(int)pxH {
    if (cols < 2) cols = 2;
    if (rows < 1) rows = 1;
    if (cols == _cols && rows == _rows && pxW == _pxW && pxH == _pxH) return;
    _cols = cols;
    _rows = rows;
    _pxW = pxW;
    _pxH = pxH;

    vt_term_lock(_vt);
    vt_term_resize(_vt, cols, rows);
    if (cols > 0 && rows > 0 && pxW > 0 && pxH > 0) {
        vt_term_set_cell_pixels(_vt, pxW / cols, pxH / rows);
    }
    vt_term_unlock(_vt);

    if (_masterFd >= 0) {
        struct winsize ws;
        memset(&ws, 0, sizeof(ws));
        ws.ws_col = (unsigned short)cols;
        ws.ws_row = (unsigned short)rows;
        ws.ws_xpixel = (unsigned short)(pxW > 0 ? pxW : 0);
        ws.ws_ypixel = (unsigned short)(pxH > 0 ? pxH : 0);
        ioctl(_masterFd, TIOCSWINSZ, &ws);
    }
}

- (void)writeBytes:(const char *)bytes length:(size_t)len {
    if (_masterFd >= 0 && bytes && len > 0) write_all(_masterFd, bytes, len);
}

- (void)writeString:(NSString *)str {
    if (!str || [str length] == 0) return;
    NSData *data = [str dataUsingEncoding:NSUTF8StringEncoding];
    if (data && [data length] > 0) [self writeBytes:(const char *)[data bytes] length:[data length]];
}

- (void)sendPasteString:(NSString *)str {
    if (!str || [str length] == 0) return;
    BOOL bracket = NO;
    vt_term_lock(_vt);
    bracket = vt_term_bracketed_paste(_vt);
    vt_term_unlock(_vt);

    NSString *normalized = [str stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\r"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"\n" withString:@"\r"];

    if (bracket) {
        [self writeBytes:"\x1b[200~" length:6];
        [self writeString:normalized];
        [self writeBytes:"\x1b[201~" length:6];
    } else {
        [self writeString:normalized];
    }
}

- (void)sendKey:(vt_key_t)key mods:(unsigned)mods {
    char buf[32];
    vt_term_lock(_vt);
    size_t len = vt_term_encode_key(_vt, key, mods, true, buf, sizeof(buf));
    vt_term_unlock(_vt);
    if (len > 0) [self writeBytes:buf length:len];
}

- (void)sendMouseEvent:(vt_mouse_event_t)ev button:(int)button col:(int)col row:(int)row mods:(unsigned)mods {
    char buf[64];
    vt_term_lock(_vt);
    size_t len = vt_term_encode_mouse(_vt, ev, button, col, row, mods, buf, sizeof(buf));
    vt_term_unlock(_vt);
    if (len > 0) [self writeBytes:buf length:len];
}

- (void)sendFocusEvent:(BOOL)focused {
    vt_term_lock(_vt);
    bool report = vt_term_focus_reporting(_vt);
    vt_term_unlock(_vt);
    if (report) {
        [self writeBytes:(focused ? "\x1b[I" : "\x1b[O") length:3];
    }
}

- (NSString *)linkURIAtId:(uint16_t)linkId {
    if (linkId == 0) return nil;
    NSString *uri = nil;
    vt_term_lock(_vt);
    const char *raw = vt_term_link_uri(_vt, linkId);
    if (raw && raw[0]) uri = [NSString stringWithUTF8String:raw];
    vt_term_unlock(_vt);
    return uri;
}

- (void)setScrollbackMax:(int)scrollbackMax {
    vt_term_lock(_vt);
    vt_term_set_scrollback_max(_vt, scrollbackMax);
    vt_term_unlock(_vt);
}

- (void)handleWritePty:(const char *)data len:(size_t)len {
    if (_masterFd >= 0 && data && len > 0) write_all(_masterFd, data, len);
}

- (void)handleTitle:(const char *)title {
    NSString *str = [NSString stringWithUTF8String:title];
    if (!str) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_oscTitle = [str copy];
        [self refreshSmartTitle];
    });
}

- (void)handleCwd:(const char *)uri {
    NSString *str = [NSString stringWithUTF8String:uri];
    if (!str) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_cwd = [str copy];
        [self refreshSmartTitle];
    });
}

- (void)handleBell {
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_hasUnreadBell = YES;
        if ([self.delegate respondsToSelector:@selector(terminalSessionBell:)])
            [self.delegate terminalSessionBell:self];
    });
}

static size_t b64_encode(const uint8_t *src, size_t len, char *dst) {
    static const char tbl[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    size_t i = 0, o = 0;
    while (i + 2 < len) {
        uint32_t v = ((uint32_t)src[i] << 16) | ((uint32_t)src[i + 1] << 8) | src[i + 2];
        dst[o++] = tbl[(v >> 18) & 0x3F];
        dst[o++] = tbl[(v >> 12) & 0x3F];
        dst[o++] = tbl[(v >> 6) & 0x3F];
        dst[o++] = tbl[v & 0x3F];
        i += 3;
    }
    if (i < len) {
        uint32_t v = (uint32_t)src[i] << 16;
        if (i + 1 < len) v |= (uint32_t)src[i + 1] << 8;
        dst[o++] = tbl[(v >> 18) & 0x3F];
        dst[o++] = tbl[(v >> 12) & 0x3F];
        dst[o++] = (i + 1 < len) ? tbl[(v >> 6) & 0x3F] : '=';
        dst[o++] = '=';
    }
    dst[o] = '\0';
    return o;
}

- (void)sendClipboardReadReplyForSelection:(char)selection {
    NSString *text = [[UIPasteboard generalPasteboard] string] ?: @"";
    NSData *utf8 = [text dataUsingEncoding:NSUTF8StringEncoding];
    size_t len = [utf8 length];
    size_t b64Cap = ((len + 2) / 3) * 4 + 1;
    char *b64 = (char *)malloc(b64Cap);
    if (!b64) return;
    size_t b64Len = len > 0 ? b64_encode((const uint8_t *)[utf8 bytes], len, b64) : 0;

    char sel = (selection >= 'a' && selection <= 'z') ? selection : 'c';
    char prefix[8];
    int plen = snprintf(prefix, sizeof(prefix), "\x1b]52;%c;", sel);
    [self writeBytes:prefix length:(size_t)plen];
    if (b64Len > 0) [self writeBytes:b64 length:b64Len];
    [self writeBytes:"\x1b\\" length:2];
    free(b64);
}

- (void)handleCopyClipboard:(const char *)utf8 len:(size_t)len {
    NSData *data = [NSData dataWithBytes:utf8 length:len];
    NSString *str = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!str) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[UIPasteboard generalPasteboard] setString:str];
    });
}

- (void)handleReadClipboard:(char)selection {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_closed) return;
        ClipboardReadMode mode = [AppSettings sharedSettings].clipboardReadMode;
        if (mode == ClipboardReadDeny) {
            return;
        }
        if (mode == ClipboardReadAllow) {
            [self sendClipboardReadReplyForSelection:selection];
            return;
        }
        if ([self.delegate respondsToSelector:@selector(terminalSession:requestClipboardReadForSelection:decision:)]) {
            __weak typeof(self) weakSelf = self;
            [self.delegate terminalSession:self
            requestClipboardReadForSelection:selection
                                   decision:^(BOOL allow) {
                TerminalSession *strongSelf = weakSelf;
                if (!strongSelf || strongSelf->_closed || !allow) return;
                [strongSelf sendClipboardReadReplyForSelection:selection];
            }];
        }
    });
}

- (void)handlePaletteChanged:(int)index rgb:(uint32_t)rgb reset:(BOOL)reset {
    if (reset) {
        if (index < 0) memset(_hasPaletteOvr, 0, sizeof(_hasPaletteOvr));
        else if (index < 256) _hasPaletteOvr[index] = NO;
    } else if (index >= 0 && index < 256) {
        _paletteOvr[index] = rgb & 0xFFFFFFu;
        _hasPaletteOvr[index] = YES;
    }
    _paletteVersion++;
}

- (void)handleDefaultColorChanged:(int)which rgb:(uint32_t)rgb reset:(BOOL)reset {
    if (which == 10) { _hasFgOvr = !reset; _fgOvr = rgb & 0xFFFFFFu; }
    else if (which == 11) { _hasBgOvr = !reset; _bgOvr = rgb & 0xFFFFFFu; }
    else if (which == 12) { _hasCursorOvr = !reset; _cursorOvr = rgb & 0xFFFFFFu; }
    _paletteVersion++;
}

- (BOOL)handleQueryColor:(int)which index:(int)index r:(uint8_t *)r g:(uint8_t *)g b:(uint8_t *)b {
    TerminalTheme *theme = [TerminalTheme themeAtIndex:[self effectiveThemeIndex]];
    uint32_t rgb = 0;
    if (which == 10) rgb = _hasFgOvr ? _fgOvr : [theme foregroundRGB];
    else if (which == 11) rgb = _hasBgOvr ? _bgOvr : [theme backgroundRGB];
    else if (which == 12) rgb = _hasCursorOvr ? _cursorOvr : [theme cursorRGB];
    else if (which == 4 && index >= 0 && index < 256) {
        if (_hasPaletteOvr[index]) rgb = _paletteOvr[index];
        else if (index < 16) rgb = [theme ansiRGBAtIndex:index];
        else rgb = [TerminalTheme xterm256RGBAtIndex:index];
    } else return NO;
    [TerminalTheme rgbFromColorCode:rgb r:r g:g b:b];
    return YES;
}

- (void)handleProgressChanged:(int)state progress:(int)progress {
    if (_progressState == state && _progressValue == progress) return;
    _progressState = state;
    _progressValue = progress;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_closed) return;
        if ([self.delegate respondsToSelector:@selector(terminalSessionProgressChanged:state:progress:)]) {
            [self.delegate terminalSessionProgressChanged:self state:state progress:progress];
        }
    });
}

- (NSString *)extractPlainTextFromRow:(int)startRow col:(int)startCol
                                toRow:(int)endRow col:(int)endCol {
    if (startRow > endRow || (startRow == endRow && startCol > endCol)) {
        int tr = startRow, tc = startCol;
        startRow = endRow; startCol = endCol;
        endRow = tr; endCol = tc;
    }
    NSMutableString *result = [NSMutableString string];
    unichar buf[256];
    vt_term_lock(_vt);
    int cols = vt_term_cols(_vt);
    for (int r = startRow; r <= endRow; r++) {
        bool wrapped = false;
        const vt_cell_t *line = vt_term_row(_vt, r, &wrapped);
        if (!line) continue;
        int c0 = (r == startRow) ? MAX(0, startCol) : 0;
        int c1 = (r == endRow) ? MIN(cols - 1, endCol) : (cols - 1);
        NSMutableString *lineStr = [NSMutableString stringWithCapacity:(NSUInteger)(c1 - c0 + 1)];
        CFIndex blen = 0;
        for (int c = c0; c <= c1; c++) {
            const vt_cell_t *cell = &line[c];
            if (cell->attrs & VT_ATTR_WIDE_CONT) continue;
            if (blen + 6 >= (CFIndex)(sizeof(buf) / sizeof(buf[0]))) {
                CFStringAppendCharacters((__bridge CFMutableStringRef)lineStr, buf, blen);
                blen = 0;
            }
            uint32_t cp = cell->cp ? cell->cp : ' ';
            if (cp <= 0xFFFF) {
                buf[blen++] = (unichar)cp;
            } else {
                uint32_t v = cp - 0x10000;
                buf[blen++] = (unichar)(0xD800 + (v >> 10));
                buf[blen++] = (unichar)(0xDC00 + (v & 0x3FF));
            }
            for (int k = 0; k < 2 && cell->comb[k]; k++) {
                uint32_t cc = cell->comb[k];
                if (cc <= 0xFFFF) {
                    buf[blen++] = (unichar)cc;
                } else {
                    uint32_t v = cc - 0x10000;
                    buf[blen++] = (unichar)(0xD800 + (v >> 10));
                    buf[blen++] = (unichar)(0xDC00 + (v & 0x3FF));
                }
            }
        }
        if (blen > 0) {
            CFStringAppendCharacters((__bridge CFMutableStringRef)lineStr, buf, blen);
        }
        if (!wrapped) {
            NSRange rng = [lineStr rangeOfCharacterFromSet:
                [[NSCharacterSet whitespaceCharacterSet] invertedSet] options:NSBackwardsSearch];
            if (rng.location == NSNotFound) [lineStr setString:@""];
            else [lineStr deleteCharactersInRange:NSMakeRange(NSMaxRange(rng), [lineStr length] - NSMaxRange(rng))];
        }
        [result appendString:lineStr];
        if (r < endRow && !wrapped) [result appendString:@"\n"];
    }
    vt_term_unlock(_vt);
    return result;
}

static NSString *TrimTrailingNewlines(NSString *s) {
    NSUInteger len = [s length];
    while (len > 0 && [s characterAtIndex:len - 1] == '\n') len--;
    return (len < [s length]) ? [s substringToIndex:len] : s;
}

- (NSString *)extractScreenText {
    vt_term_lock(_vt);
    int rows = vt_term_rows(_vt);
    int cols = vt_term_cols(_vt);
    vt_term_unlock(_vt);
    return TrimTrailingNewlines([self extractPlainTextFromRow:0 col:0 toRow:rows - 1 col:cols - 1]);
}

- (NSString *)extractAllText {
    vt_term_lock(_vt);
    int sb = vt_term_scrollback_count(_vt);
    int rows = vt_term_rows(_vt);
    int cols = vt_term_cols(_vt);
    vt_term_unlock(_vt);
    return TrimTrailingNewlines([self extractPlainTextFromRow:-sb col:0 toRow:rows - 1 col:cols - 1]);
}

@end
