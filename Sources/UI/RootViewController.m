#import "RootViewController.h"
#import "ControlServer.h"
#import "Settings.h"
#import "SettingsViewController.h"
#import "SkeuoChrome.h"
#import "TerminalSession.h"
#import "TerminalView.h"
#import "Themes.h"
#import <QuartzCore/QuartzCore.h>
#include <sys/stat.h>
#include <unistd.h>

static const CGFloat kTabBarHeight = 30.0f;

@interface RootViewController () <TerminalSessionDelegate, TerminalViewDelegate, SettingsViewControllerDelegate, ControlServerDelegate, UIAlertViewDelegate>
{
    NSMutableArray *_sessions;
    NSInteger _activeIndex;
    int _nextTabId;

    ControlServer *_controlServer;
    NSTimer *_titleTimer;

    NSMutableArray *_pendingClipDecisions;
    BOOL _clipAlertVisible;

    SkeuoBarView *_tabBar;
    UIScrollView *_tabScroll;
    UIButton *_addTabBtn;
    UIButton *_settingsBtn;
    TerminalView *_terminalView;
    CGFloat _keyboardHeight;
    BOOL _initialLayoutDone;
}
@end

@implementation RootViewController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _sessions = [NSMutableArray array];
        _pendingClipDecisions = [NSMutableArray array];
        _activeIndex = 0;
        _nextTabId = 1;
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_titleTimer invalidate];
    [self stopControlServer];
    [self closeAllSessions];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    _tabBar = [[SkeuoBarView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, kTabBarHeight)];
    _tabBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _tabBar.topBevel = YES;
    _tabBar.bottomBevel = YES;
    [self.view addSubview:_tabBar];

    _tabScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _tabScroll.showsHorizontalScrollIndicator = NO;
    _tabScroll.showsVerticalScrollIndicator = NO;
    _tabScroll.delaysContentTouches = NO;
    _tabScroll.canCancelContentTouches = YES;
    _tabScroll.backgroundColor = [UIColor clearColor];
    [_tabBar addSubview:_tabScroll];

    _addTabBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _addTabBtn.showsTouchWhenHighlighted = YES;
    [_addTabBtn addTarget:self action:@selector(newTabTapped) forControlEvents:UIControlEventTouchUpInside];
    [_tabBar addSubview:_addTabBtn];

    _settingsBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _settingsBtn.showsTouchWhenHighlighted = YES;
    [_settingsBtn addTarget:self action:@selector(settingsTapped) forControlEvents:UIControlEventTouchUpInside];
    [_tabBar addSubview:_settingsBtn];

    _terminalView = [[TerminalView alloc] initWithFrame:self.view.bounds];
    _terminalView.delegate = self;
    [self.view addSubview:_terminalView];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillChange:)
                                                 name:UIKeyboardWillChangeFrameNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyAllSettings)
                                                 name:kAppSettingsDidReloadNotification object:nil];

    [self applyChromeAndThemeOnly];
    [_terminalView applySettings];
    [self updateFramesWithoutRebuild];

    int initCols = 80, initRows = 24;
    [_terminalView estimatedCols:&initCols rows:&initRows];
    [self addSessionWithCommand:[AppSettings sharedSettings].launchArgs
                            cwd:nil
                          title:nil
                           cols:initCols
                           rows:initRows
                     skipLayout:YES];
    [self rebuildTabButtons];
    _initialLayoutDone = YES;

    dispatch_async(dispatch_get_main_queue(), ^{
        [[AppSettings sharedSettings] ensureConfigFilesInBackground];

        self->_titleTimer = [NSTimer scheduledTimerWithTimeInterval:0.75
                                                             target:self
                                                           selector:@selector(onTitleTick:)
                                                           userInfo:nil
                                                            repeats:YES];

        self->_controlServer = [[ControlServer alloc] init];
        self->_controlServer.delegate = self;
        [self->_controlServer startAtPath:[AppSettings sharedSettings].activeSocketPath];
    });
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.view.window && ![_terminalView isFirstResponder]) {
        [_terminalView becomeFirstResponder];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!_initialLayoutDone) return;
    [self layoutContent];
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation {
    return YES;
}

- (BOOL)shouldAutorotate { return YES; }

- (NSUInteger)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

- (void)stopControlServer {
    [_controlServer stop];
}

- (void)onTitleTick:(NSTimer *)timer {
    if (_activeIndex >= 0 && _activeIndex < (NSInteger)[_sessions count]) {
        TerminalSession *active = [_sessions objectAtIndex:(NSUInteger)_activeIndex];
        if (!active.hasExited) {
            [active refreshSmartTitle];
        }
    }
}

- (void)updateFramesWithoutRebuild {
    AppSettings *s = [AppSettings sharedSettings];
    CGSize sz = self.view.bounds.size;
    BOOL showTabs = s.showTabBar;
    CGFloat topH = showTabs ? kTabBarHeight : 0.0f;

    _tabBar.hidden = !showTabs;
    if (showTabs) {
        _tabBar.frame = CGRectMake(0, 0, sz.width, kTabBarHeight);
        CGFloat btnW = 30.0f;
        _settingsBtn.frame = CGRectMake(sz.width - btnW - 2.0f, 0, btnW, kTabBarHeight);
        _addTabBtn.frame = CGRectMake(sz.width - btnW * 2.0f - 2.0f, 0, btnW, kTabBarHeight);
        _tabScroll.frame = CGRectMake(0, 0, MAX(40.0f, sz.width - btnW * 2.0f - 4.0f), kTabBarHeight);
    }

    CGFloat termH = MAX(60.0f, sz.height - topH - _keyboardHeight);
    _terminalView.frame = CGRectMake(0, topH, sz.width, termH);
}

- (void)layoutContent {
    [self updateFramesWithoutRebuild];
    if ([AppSettings sharedSettings].showTabBar) {
        [self rebuildTabButtons];
    }
    [_terminalView recalculateGridAndResizePty];
    [_terminalView setNeedsDisplay];
}

- (void)rebuildTabButtons {
    for (UIView *v in [_tabScroll subviews]) {
        [v removeFromSuperview];
    }
    TerminalTheme *theme = [TerminalTheme themeAtIndex:[AppSettings sharedSettings].themeIndex];
    BOOL isDark = theme.isDark;
    CGFloat px = 1.0f / [UIScreen mainScreen].scale;

    UIColor *activeFg = theme.foreground;
    UIColor *inactiveFg = isDark ? [UIColor colorWithWhite:0.72f alpha:1.0f] : [UIColor colorWithWhite:0.30f alpha:1.0f];
    UIColor *embossShadow = isDark ? [UIColor colorWithWhite:0.0f alpha:0.65f] : [UIColor colorWithWhite:1.0f alpha:0.75f];
    UIColor *dividerCol = isDark ? [UIColor colorWithWhite:0.08f alpha:0.85f] : [UIColor colorWithWhite:0.58f alpha:0.85f];
    UIColor *highlightCol = [UIColor colorWithWhite:1.0f alpha:isDark ? 0.14f : 0.72f];

    NSUInteger count = [_sessions count];
    CGFloat availW = MAX(80.0f, _tabScroll.bounds.size.width);
    CGFloat minTabW = 104.0f;
    CGFloat tabW = (count > 0) ? MAX(minTabW, availW / (CGFloat)count) : availW;
    CGFloat x = 0.0f;
    CGFloat activeCenterX = 0.0f;

    for (NSUInteger i = 0; i < count; i++) {
        TerminalSession *sess = [_sessions objectAtIndex:i];
        BOOL active = ((NSInteger)i == _activeIndex);
        UIView *tab = [[UIView alloc] initWithFrame:CGRectMake(x, 0.0f, tabW, kTabBarHeight)];

        if (active) {
            tab.backgroundColor = theme.background;
            UIView *topEdge = [[UIView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, tabW, px)];
            topEdge.backgroundColor = highlightCol;
            [tab addSubview:topEdge];
            if (i > 0) {
                UIView *leftEdge = [[UIView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, px, kTabBarHeight)];
                leftEdge.backgroundColor = dividerCol;
                [tab addSubview:leftEdge];
            }
            UIView *rightEdge = [[UIView alloc] initWithFrame:CGRectMake(tabW - px, 0.0f, px, kTabBarHeight)];
            rightEdge.backgroundColor = dividerCol;
            [tab addSubview:rightEdge];
            activeCenterX = x + tabW * 0.5f;
        } else {
            tab.backgroundColor = [UIColor clearColor];
            UIView *rightEdge = [[UIView alloc] initWithFrame:CGRectMake(tabW - px, 0.0f, px, kTabBarHeight)];
            rightEdge.backgroundColor = dividerCol;
            [tab addSubview:rightEdge];
        }

        CGFloat closeW = (count > 1) ? 28.0f : 0.0f;
        if (count > 1) {
            UIButton *xbtn = [UIButton buttonWithType:UIButtonTypeCustom];
            xbtn.frame = CGRectMake(0.0f, 0.0f, closeW, kTabBarHeight);
            xbtn.tag = sess.tabId;
            xbtn.showsTouchWhenHighlighted = YES;
            [xbtn setImage:SkeuoIconClose(10.0f, active ? activeFg : inactiveFg) forState:UIControlStateNormal];
            [xbtn addTarget:self action:@selector(closeTabTapped:) forControlEvents:UIControlEventTouchUpInside];
            [tab addSubview:xbtn];
        }

        CGFloat titleX = (count > 1) ? closeW : 8.0f;
        BOOL showDot = (!active && sess.hasUnreadBell) || sess.hasExited;
        if (showDot) {
            UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(titleX, (kTabBarHeight - 5.0f) * 0.5f, 5.0f, 5.0f)];
            dot.layer.cornerRadius = 2.5f;
            dot.backgroundColor = sess.hasExited
                ? [UIColor colorWithRed:0.78f green:0.24f blue:0.20f alpha:1.0f]
                : [UIColor colorWithRed:0.88f green:0.56f blue:0.16f alpha:1.0f];
            [tab addSubview:dot];
            titleX += 9.0f;
        }

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(titleX, 0.0f, MAX(20.0f, tabW - titleX - 8.0f), kTabBarHeight);
        btn.tag = sess.tabId;
        btn.titleLabel.font = active ? [UIFont boldSystemFontOfSize:11.5f] : [UIFont systemFontOfSize:11.5f];
        btn.titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        btn.titleLabel.shadowOffset = isDark ? CGSizeMake(0.0f, -1.0f) : CGSizeMake(0.0f, 1.0f);
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
        NSString *t = [sess.displayTitle length] ? sess.displayTitle : [NSString stringWithFormat:NSLocalizedString(@"SHELL_FALLBACK_FMT", nil), sess.tabId];
        [btn setTitle:t forState:UIControlStateNormal];
        [btn setTitleColor:active ? activeFg : inactiveFg forState:UIControlStateNormal];
        [btn setTitleShadowColor:embossShadow forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [tab addSubview:btn];

        [_tabScroll addSubview:tab];
        x += tabW;
    }

    _tabScroll.contentSize = CGSizeMake(x, kTabBarHeight);
    if (x > _tabScroll.bounds.size.width && activeCenterX > 0.0f) {
        CGFloat targetX = MAX(0.0f, MIN(x - _tabScroll.bounds.size.width, activeCenterX - _tabScroll.bounds.size.width * 0.5f));
        [_tabScroll setContentOffset:CGPointMake(targetX, 0.0f) animated:NO];
    }
}

- (TerminalSession *)sessionWithTabId:(int)tabId {
    if (tabId <= 0) {
        if (_activeIndex >= 0 && _activeIndex < (NSInteger)[_sessions count]) {
            return [_sessions objectAtIndex:(NSUInteger)_activeIndex];
        }
        return nil;
    }
    for (TerminalSession *s in _sessions) {
        if (s.tabId == tabId) return s;
    }
    return nil;
}

- (NSInteger)indexOfSessionWithTabId:(int)tabId {
    for (NSUInteger i = 0; i < [_sessions count]; i++) {
        if (((TerminalSession *)_sessions[i]).tabId == tabId) return (NSInteger)i;
    }
    return NSNotFound;
}

- (TerminalSession *)addSessionWithCommand:(NSString *)cmd
                                       cwd:(NSString *)cwd
                                     title:(NSString *)title
                                      cols:(int)cols
                                      rows:(int)rows
                                skipLayout:(BOOL)skipLayout {
    AppSettings *s = [AppSettings sharedSettings];
    int tid = _nextTabId++;
    TerminalSession *sess = [[TerminalSession alloc] initWithTabId:tid
                                                              cols:cols
                                                              rows:rows
                                                     scrollbackMax:(int)s.scrollbackLines
                                                    initialCommand:cmd
                                                        initialCwd:cwd];
    if ([title length]) sess.overrideTitle = title;
    sess.delegate = self;
    [_sessions addObject:sess];
    _activeIndex = (NSInteger)[_sessions count] - 1;
    _terminalView.session = sess;
    if (!skipLayout) {
        [self layoutContent];
    }
    [sess start];
    if (!skipLayout) {
        [self rebuildTabButtons];
    }
    return sess;
}

- (void)selectSessionAtIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)[_sessions count]) return;
    TerminalSession *prev = (_activeIndex >= 0 && _activeIndex < (NSInteger)[_sessions count])
        ? [_sessions objectAtIndex:(NSUInteger)_activeIndex] : nil;
    _activeIndex = idx;
    TerminalSession *sess = [_sessions objectAtIndex:(NSUInteger)idx];
    if (prev && prev != sess) [prev sendFocusEvent:NO];
    [sess clearUnreadBell];
    if (!sess.hasExited) [sess refreshSmartTitle];
    _terminalView.session = sess;
    if (prev != sess) [sess sendFocusEvent:YES];
    [self rebuildTabButtons];
}

- (void)closeSessionAtIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)[_sessions count]) return;
    TerminalSession *sess = [_sessions objectAtIndex:(NSUInteger)idx];
    sess.delegate = nil;
    if (_terminalView.session == sess) {
        _terminalView.session = nil;
    }
    [_sessions removeObjectAtIndex:(NSUInteger)idx];
    [sess close];

    if ([_sessions count] == 0) {
        int c = 80, r = 24;
        [_terminalView estimatedCols:&c rows:&r];
        [self addSessionWithCommand:nil cwd:nil title:nil cols:c rows:r skipLayout:NO];
        return;
    }
    if (_activeIndex == idx) {
        _activeIndex = (idx >= (NSInteger)[_sessions count]) ? ((NSInteger)[_sessions count] - 1) : idx;
    } else if (_activeIndex > idx) {
        _activeIndex--;
    }
    if (_activeIndex >= (NSInteger)[_sessions count]) {
        _activeIndex = (NSInteger)[_sessions count] - 1;
    }
    [self selectSessionAtIndex:_activeIndex];
}

- (void)closeAllSessions {
    NSArray *copy = [_sessions copy];
    [_sessions removeAllObjects];
    _terminalView.session = nil;
    for (TerminalSession *s in copy) {
        s.delegate = nil;
        [s close];
    }
}

- (void)refreshActiveView {
    [_terminalView refreshDisplay];
}

- (void)setApplicationFocused:(BOOL)focused {
    if (_activeIndex >= 0 && _activeIndex < (NSInteger)[_sessions count]) {
        TerminalSession *active = [_sessions objectAtIndex:(NSUInteger)_activeIndex];
        [active sendFocusEvent:focused];
    }
}

- (void)newTabTapped {
    int c = 80, r = 24;
    [_terminalView estimatedCols:&c rows:&r];
    [self addSessionWithCommand:nil cwd:nil title:nil cols:c rows:r skipLayout:NO];
}

- (void)tabTapped:(UIButton *)btn {
    int tid = (int)btn.tag;
    NSInteger idx = [self indexOfSessionWithTabId:tid];
    if (idx != NSNotFound) {
        [self selectSessionAtIndex:idx];
    }
}

- (void)closeTabTapped:(UIButton *)btn {
    int tid = (int)btn.tag;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSInteger idx = [self indexOfSessionWithTabId:tid];
        if (idx != NSNotFound) {
            [self closeSessionAtIndex:idx];
        }
    });
}

- (void)settingsTapped {
    SettingsViewController *svc = [[SettingsViewController alloc] init];
    svc.delegate = self;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:svc];
    nav.navigationBar.barStyle = UIBarStyleDefault;
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)keyboardWillChange:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    CGRect endFrame = [[info objectForKey:UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect local = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = MAX(0.0f, CGRectGetMaxY(self.view.bounds) - local.origin.y);
    if (fabsf(overlap - _keyboardHeight) < 0.5f) return;

    double dur = [[info objectForKey:UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationCurve curve = (UIViewAnimationCurve)[[info objectForKey:UIKeyboardAnimationCurveUserInfoKey] integerValue];
    UIViewAnimationOptions opts = (UIViewAnimationOptions)(curve << 16) | UIViewAnimationOptionBeginFromCurrentState;
    BOOL growing = (overlap < _keyboardHeight);
    _keyboardHeight = overlap;

    if (growing) {
        [self updateFramesWithoutRebuild];
        [_terminalView recalculateGridAndResizePty];
    } else {
        [UIView animateWithDuration:MAX(0.0, dur) delay:0.0 options:opts animations:^{
            [self updateFramesWithoutRebuild];
        } completion:^(BOOL finished) {
            [self->_terminalView recalculateGridAndResizePty];
        }];
    }
}

- (void)keyboardWillHide:(NSNotification *)note {
    if (_keyboardHeight <= 0.0f) return;
    _keyboardHeight = 0.0f;
    [self updateFramesWithoutRebuild];
    [_terminalView recalculateGridAndResizePty];
}

- (void)applyChromeAndThemeOnly {
    TerminalTheme *theme = [TerminalTheme themeAtIndex:[AppSettings sharedSettings].themeIndex];
    BOOL isDark = theme.isDark;
    self.view.backgroundColor = theme.background;
    _tabBar.isDark = isDark;
    [_tabBar setNeedsDisplay];

    UIColor *iconColor = isDark ? [UIColor colorWithWhite:0.90f alpha:1.0f] : [UIColor colorWithWhite:0.24f alpha:1.0f];
    UIColor *iconShadow = isDark ? [UIColor colorWithWhite:0.0f alpha:0.75f] : [UIColor colorWithWhite:1.0f alpha:0.85f];
    [_addTabBtn setImage:SkeuoIconPlus(16.0f, iconColor, iconShadow) forState:UIControlStateNormal];
    [_settingsBtn setImage:SkeuoIconGear(16.0f, iconColor, iconShadow) forState:UIControlStateNormal];

    [[UIApplication sharedApplication] setStatusBarStyle:(isDark ? UIStatusBarStyleBlackOpaque : UIStatusBarStyleDefault) animated:YES];
}

- (void)applyAllSettings {
    [self applyChromeAndThemeOnly];
    [_terminalView applySettings];
    [_terminalView reloadKeyLayout];
    if ([_terminalView isFirstResponder]) {
        [_terminalView reloadInputViews];
    }
    [self layoutContent];
}

- (void)settingsDidChange {
    [self applyAllSettings];
}

- (void)settingsDidClose {
    [self dismissViewControllerAnimated:YES completion:^{
        if (self.view.window && ![self->_terminalView isFirstResponder]) {
            [self->_terminalView becomeFirstResponder];
        }
    }];
}

- (NSDictionary *)controlHandleCommand:(NSDictionary *)req {
    NSString *cmd = [req objectForKey:@"cmd"];
    if (![cmd isKindOfClass:[NSString class]]) {
        return @{ @"ok": @NO, @"error": @"missing cmd" };
    }

    if ([cmd isEqualToString:@"ping"]) {
        return @{
            @"ok": @YES,
            @"pong": @YES,
            @"version": @"2.2",
            @"tabs": @([_sessions count]),
            @"configDir": [AppSettings sharedSettings].activeConfigDir,
        };
    }

    if ([cmd isEqualToString:@"list"]) {
        NSMutableArray *list = [NSMutableArray arrayWithCapacity:[_sessions count]];
        for (NSUInteger i = 0; i < [_sessions count]; i++) {
            TerminalSession *s = [_sessions objectAtIndex:i];
            [list addObject:@{
                @"id": @(s.tabId),
                @"title": s.displayTitle ?: @"",
                @"cwd": s.cwd ?: @"",
                @"process": s.foregroundProcess ?: @"",
                @"active": @((NSInteger)i == _activeIndex),
                @"exited": @(s.hasExited),
                @"bell": @(s.hasUnreadBell),
            }];
        }
        return @{ @"ok": @YES, @"tabs": list };
    }

    if ([cmd isEqualToString:@"open"]) {
        NSString *ocmd = [[req objectForKey:@"command"] isKindOfClass:[NSString class]] ? [req objectForKey:@"command"] : nil;
        NSString *title = [[req objectForKey:@"title"] isKindOfClass:[NSString class]] ? [req objectForKey:@"title"] : nil;
        NSString *cwd = [[req objectForKey:@"cwd"] isKindOfClass:[NSString class]] ? [req objectForKey:@"cwd"] : nil;
        int c = 80, r = 24;
        [_terminalView estimatedCols:&c rows:&r];
        TerminalSession *s = [self addSessionWithCommand:ocmd cwd:cwd title:title cols:c rows:r skipLayout:NO];
        return @{ @"ok": @YES, @"id": @(s.tabId) };
    }

    if ([cmd isEqualToString:@"close"]) {
        int tid = [req objectForKey:@"tab"] ? [[req objectForKey:@"tab"] intValue] : -1;
        TerminalSession *s = [self sessionWithTabId:tid];
        if (!s) return @{ @"ok": @NO, @"error": @"tab not found" };
        NSUInteger idx = [_sessions indexOfObject:s];
        if (idx != NSNotFound) [self closeSessionAtIndex:(NSInteger)idx];
        return @{ @"ok": @YES };
    }

    if ([cmd isEqualToString:@"focus"]) {
        int tid = [req objectForKey:@"tab"] ? [[req objectForKey:@"tab"] intValue] : -1;
        TerminalSession *s = [self sessionWithTabId:tid];
        if (!s) return @{ @"ok": @NO, @"error": @"tab not found" };
        NSUInteger idx = [_sessions indexOfObject:s];
        if (idx != NSNotFound) [self selectSessionAtIndex:(NSInteger)idx];
        return @{ @"ok": @YES, @"id": @(s.tabId) };
    }

    if ([cmd isEqualToString:@"title"]) {
        int tid = [req objectForKey:@"tab"] ? [[req objectForKey:@"tab"] intValue] : -1;
        TerminalSession *s = [self sessionWithTabId:tid];
        if (!s) return @{ @"ok": @NO, @"error": @"tab not found" };
        NSString *text = [[req objectForKey:@"text"] isKindOfClass:[NSString class]] ? [req objectForKey:@"text"] : @"";
        s.overrideTitle = [text length] ? text : nil;
        if (!s.overrideTitle) [s refreshSmartTitle];
        [self rebuildTabButtons];
        return @{ @"ok": @YES, @"title": s.displayTitle ?: @"" };
    }

    if ([cmd isEqualToString:@"send"]) {
        int tid = [req objectForKey:@"tab"] ? [[req objectForKey:@"tab"] intValue] : -1;
        TerminalSession *s = [self sessionWithTabId:tid];
        if (!s) return @{ @"ok": @NO, @"error": @"tab not found" };
        NSString *text = [[req objectForKey:@"text"] isKindOfClass:[NSString class]] ? [req objectForKey:@"text"] : @"";
        [s writeString:text];
        return @{ @"ok": @YES, @"bytes": @([text lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) };
    }

    if ([cmd isEqualToString:@"copy"]) {
        NSString *text = [[req objectForKey:@"text"] isKindOfClass:[NSString class]] ? [req objectForKey:@"text"] : @"";
        [[UIPasteboard generalPasteboard] setString:text];
        return @{ @"ok": @YES };
    }

    if ([cmd isEqualToString:@"paste"]) {
        NSString *text = [[UIPasteboard generalPasteboard] string] ?: @"";
        return @{ @"ok": @YES, @"text": text };
    }

    if ([cmd isEqualToString:@"notify"]) {
        NSString *title = [[req objectForKey:@"title"] isKindOfClass:[NSString class]] ? [req objectForKey:@"title"] : NSLocalizedString(@"TAB_TERMINAL", nil);
        NSString *msg = [[req objectForKey:@"message"] isKindOfClass:[NSString class]] ? [req objectForKey:@"message"] : @"";
        [SkeuoHUD showInView:self.view title:title message:msg duration:2.0];
        return @{ @"ok": @YES };
    }

    if ([cmd isEqualToString:@"theme"]) {
        AppSettings *as = [AppSettings sharedSettings];
        NSString *name = [req objectForKey:@"name"];
        if (![name isKindOfClass:[NSString class]] || ![name length]) {
            NSMutableArray *names = [NSMutableArray array];
            for (TerminalTheme *t in [TerminalTheme allThemes]) {
                [names addObject:t.name];
            }
            return @{
                @"ok": @YES,
                @"current": [TerminalTheme themeAtIndex:as.themeIndex].name ?: @"",
                @"themes": names,
            };
        }
        NSInteger idx = [TerminalTheme indexOfThemeNamed:name];
        if (idx < 0) return @{ @"ok": @NO, @"error": @"theme not found" };
        as.themeIndex = idx;
        as.themeName = [TerminalTheme themeAtIndex:idx].name;
        [as save];
        [self applyAllSettings];
        return @{ @"ok": @YES, @"current": as.themeName ?: @"" };
    }

    if ([cmd isEqualToString:@"font"]) {
        AppSettings *as = [AppSettings sharedSettings];
        NSString *name = [req objectForKey:@"name"];
        if (![name isKindOfClass:[NSString class]] || ![name length]) {
            return @{ @"ok": @NO, @"error": @"missing font name" };
        }
        as.fontName = name;
        NSNumber *sz = [req objectForKey:@"size"];
        if ([sz isKindOfClass:[NSNumber class]]) {
            as.fontSize = MAX(7.0f, MIN(28.0f, [sz floatValue]));
        }
        [as save];
        [self applyAllSettings];
        return @{ @"ok": @YES, @"font": as.fontName, @"size": @(as.fontSize) };
    }

    if ([cmd isEqualToString:@"reload"]) {
        AppSettings *as = [AppSettings sharedSettings];
        [as reloadAll];
        [self applyAllSettings];
        return @{
            @"ok": @YES,
            @"themes": @([[TerminalTheme allThemes] count]),
            @"customFonts": @(as.loadedCustomFontCount),
        };
    }

    if ([cmd isEqualToString:@"screen"]) {
        int tid = [req objectForKey:@"tab"] ? [[req objectForKey:@"tab"] intValue] : -1;
        TerminalSession *s = [self sessionWithTabId:tid];
        if (!s) return @{ @"ok": @NO, @"error": @"tab not found" };
        BOOL all = [[req objectForKey:@"all"] boolValue];
        NSString *txt = all ? [s extractAllText] : [s extractScreenText];
        return @{ @"ok": @YES, @"text": txt ?: @"" };
    }

    return @{ @"ok": @NO, @"error": @"unknown command" };
}

- (void)terminalSessionNeedsRedraw:(TerminalSession *)session {
    if (session == _terminalView.session) {
        [_terminalView refreshDisplay];
    }
}

- (void)terminalSessionTitleChanged:(TerminalSession *)session title:(NSString *)title {
    [self rebuildTabButtons];
}

- (void)terminalSessionBell:(TerminalSession *)session {
    if (session == _terminalView.session) {
        [_terminalView triggerVisualBell];
    } else {
        [self rebuildTabButtons];
    }
}

- (void)terminalSessionDidExit:(TerminalSession *)session status:(int)status {
    [self rebuildTabButtons];
    if (session == _terminalView.session) {
        [_terminalView refreshDisplay];
    }
}

- (void)drainPendingClipDecisions:(BOOL)allow {
    NSArray *queue = [_pendingClipDecisions copy];
    [_pendingClipDecisions removeAllObjects];
    for (void (^block)(BOOL) in queue) {
        block(allow);
    }
}

- (void)presentNextClipboardPromptIfNeeded {
    if (_clipAlertVisible || [_pendingClipDecisions count] == 0) return;

    ClipboardReadMode mode = [AppSettings sharedSettings].clipboardReadMode;
    if (mode == ClipboardReadAllow) {
        [self drainPendingClipDecisions:YES];
        return;
    }
    if (mode == ClipboardReadDeny) {
        [self drainPendingClipDecisions:NO];
        return;
    }

    _clipAlertVisible = YES;
    UIAlertView *av = [[UIAlertView alloc] initWithTitle:NSLocalizedString(@"CLIP_PROMPT_TITLE", nil)
                                                 message:NSLocalizedString(@"CLIP_PROMPT_MSG", nil)
                                                delegate:self
                                       cancelButtonTitle:NSLocalizedString(@"CLIP_DENY_ACTION", nil)
                                       otherButtonTitles:NSLocalizedString(@"CLIP_ALLOW_ONCE", nil),
                                                         NSLocalizedString(@"CLIP_ALWAYS_ALLOW", nil), nil];
    av.tag = 300;
    [av show];
}

- (void)terminalSession:(TerminalSession *)session
requestClipboardReadForSelection:(char)selection
               decision:(void (^)(BOOL allow))decision {
    if (!decision) return;
    [_pendingClipDecisions addObject:[decision copy]];
    [self presentNextClipboardPromptIfNeeded];
}

- (void)alertView:(UIAlertView *)av clickedButtonAtIndex:(NSInteger)idx {
    if (av.tag == 300) {
        if (idx == 2) {
            UIAlertView *confirm = [[UIAlertView alloc] initWithTitle:NSLocalizedString(@"CLIP_CONFIRM_TITLE", nil)
                                                              message:NSLocalizedString(@"CLIP_CONFIRM_MSG", nil)
                                                             delegate:self
                                                    cancelButtonTitle:NSLocalizedString(@"CANCEL", nil)
                                                    otherButtonTitles:NSLocalizedString(@"CLIP_CONFIRM_ALLOW", nil), nil];
            confirm.tag = 301;
            [confirm show];
            return;
        }
        _clipAlertVisible = NO;
        if ([_pendingClipDecisions count] > 0) {
            void (^decision)(BOOL) = [_pendingClipDecisions objectAtIndex:0];
            [_pendingClipDecisions removeObjectAtIndex:0];
            decision(idx == 1);
        }
        [self presentNextClipboardPromptIfNeeded];
    } else if (av.tag == 301) {
        _clipAlertVisible = NO;
        if (idx == 1) {
            AppSettings *s = [AppSettings sharedSettings];
            s.clipboardReadMode = ClipboardReadAllow;
            [s save];
            [self drainPendingClipDecisions:YES];
        } else {
            if ([_pendingClipDecisions count] > 0) {
                void (^decision)(BOOL) = [_pendingClipDecisions objectAtIndex:0];
                [_pendingClipDecisions removeObjectAtIndex:0];
                decision(NO);
            }
            [self presentNextClipboardPromptIfNeeded];
        }
    }
}

- (void)terminalViewRequestNextTab:(TerminalView *)view {
    if ([_sessions count] > 1) {
        [self selectSessionAtIndex:(_activeIndex + 1) % (NSInteger)[_sessions count]];
    }
}

- (void)terminalViewRequestPrevTab:(TerminalView *)view {
    if ([_sessions count] > 1) {
        [self selectSessionAtIndex:(_activeIndex - 1 + (NSInteger)[_sessions count]) % (NSInteger)[_sessions count]];
    }
}

static NSString *ShellSingleQuote(NSString *s) {
    return [NSString stringWithFormat:@"'%@'",
            [s stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
}

- (void)terminalView:(TerminalView *)view openFileURL:(NSURL *)url {
    NSString *host = url.host;
    if ([host length] > 0 && [host caseInsensitiveCompare:@"localhost"] != NSOrderedSame) {
        char localHost[256];
        memset(localHost, 0, sizeof(localHost));
        gethostname(localHost, sizeof(localHost) - 1);
        NSString *lh = [NSString stringWithUTF8String:localHost];
        BOOL matches = lh && ([host caseInsensitiveCompare:lh] == NSOrderedSame ||
                              [host caseInsensitiveCompare:[lh stringByDeletingPathExtension]] == NSOrderedSame);
        if (!matches) {
            [SkeuoHUD showInView:self.view text:host duration:1.5];
            return;
        }
    }

    NSString *path = url.path;
    if (!path || [path length] == 0) return;

    struct stat st;
    if (stat([path fileSystemRepresentation], &st) != 0) {
        [SkeuoHUD showInView:self.view text:[path lastPathComponent] duration:1.5];
        return;
    }

    int c = 80, r = 24;
    [_terminalView estimatedCols:&c rows:&r];

    if (S_ISDIR(st.st_mode)) {
        NSString *cmd = [NSString stringWithFormat:@"cd %@", ShellSingleQuote(path)];
        [self addSessionWithCommand:cmd cwd:path title:nil cols:c rows:r skipLayout:NO];
    } else {
        NSString *parent = [path stringByDeletingLastPathComponent];
        NSString *cmd = [NSString stringWithFormat:@"cd %@ && \"${EDITOR:-less}\" %@",
                         ShellSingleQuote(parent), ShellSingleQuote(path)];
        [self addSessionWithCommand:cmd cwd:parent title:nil cols:c rows:r skipLayout:NO];
    }
}

@end
