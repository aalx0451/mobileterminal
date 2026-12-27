/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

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
static const NSInteger kTabLeftEdgeTag = 9101;
static const NSInteger kTabBgLayerTag = 9102;
static const NSInteger kTabProgressTag = 9103;

@interface RootViewController () <TerminalSessionDelegate, TerminalViewDelegate, SettingsViewControllerDelegate, ControlServerDelegate, UIAlertViewDelegate, UIActionSheetDelegate, UIGestureRecognizerDelegate>
{
    NSMutableArray *_sessions;
    NSInteger _activeIndex;
    int _nextTabId;

    ControlServer *_controlServer;
    NSTimer *_titleTimer;

    NSMutableArray *_pendingClipDecisions;
    BOOL _clipAlertVisible;
    int _pendingCloseTabId;
    NSArray *_profileSheetThemeNames;

    SkeuoBarView *_tabBar;
    UIScrollView *_tabScroll;
    UIButton *_addTabBtn;
    UIButton *_settingsBtn;
    TerminalView *_terminalView;
    CGFloat _keyboardHeight;
    BOOL _initialLayoutDone;

    NSMutableArray *_tabViews;
    UILongPressGestureRecognizer *_tabLongPress;
    UIPanGestureRecognizer *_tabPan;
    UIView *_draggingTabView;
    NSInteger _draggingIndex;
    CGFloat _dragTabWidth;
    CGFloat _dragTouchOffsetX;
    CGFloat _dragLastTouchInBarX;
    NSTimer *_dragScrollTimer;
    BOOL _dropAnimating;
    NSUInteger _dropGeneration;
}
@end

@implementation RootViewController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _sessions = [NSMutableArray array];
        _tabViews = [NSMutableArray array];
        _pendingClipDecisions = [NSMutableArray array];
        _activeIndex = 0;
        _draggingIndex = NSNotFound;
        _nextTabId = 1;
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_titleTimer invalidate];
    [self cancelActiveTabDrag];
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

    _tabLongPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleTabDragGesture:)];
    _tabLongPress.minimumPressDuration = 0.20;
    _tabLongPress.allowableMovement = 10.0f;
    _tabLongPress.cancelsTouchesInView = YES;
    _tabLongPress.delegate = self;
    [_tabScroll addGestureRecognizer:_tabLongPress];

    _tabPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleTabDragGesture:)];
    _tabPan.maximumNumberOfTouches = 1;
    _tabPan.cancelsTouchesInView = YES;
    _tabPan.delegate = self;
    [_tabScroll addGestureRecognizer:_tabPan];

    _addTabBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _addTabBtn.showsTouchWhenHighlighted = YES;
    [_addTabBtn addTarget:self action:@selector(newTabTapped) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *addLP = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(addTabLongPressed:)];
    addLP.minimumPressDuration = 0.35;
    [_addTabBtn addGestureRecognizer:addLP];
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
                          theme:nil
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
    [self cancelActiveTabDrag];
    [self updateFramesWithoutRebuild];
    if ([AppSettings sharedSettings].showTabBar) {
        [self rebuildTabButtons];
    }
    [_terminalView recalculateGridAndResizePty];
    [_terminalView setNeedsDisplay];
}

- (BOOL)tabBarIsDark {
    TabBarThemeMode mode = [AppSettings sharedSettings].tabBarThemeMode;
    if (mode == TabBarThemeDark || mode == TabBarThemeAdaptiveDark) return YES;
    if (mode == TabBarThemeLight || mode == TabBarThemeAdaptiveLight) return NO;
    return [TerminalTheme themeAtIndex:[AppSettings sharedSettings].themeIndex].isDark;
}

- (void)rebuildTabButtons {
    if (_draggingTabView) return;
    _dropAnimating = NO;
    _dropGeneration++;

    for (UIView *v in [_tabScroll subviews]) {
        [v removeFromSuperview];
    }
    [_tabViews removeAllObjects];
    AppSettings *s = [AppSettings sharedSettings];
    TabBarThemeMode mode = s.tabBarThemeMode;
    TerminalTheme *theme = [TerminalTheme themeAtIndex:s.themeIndex];
    BOOL isDark = [self tabBarIsDark];
    CGFloat px = 1.0f / [UIScreen mainScreen].scale;

    UIColor *activeBg;
    UIColor *activeFg;
    BOOL activeIsDark;
    if (mode == TabBarThemeDark) {
        activeBg = [UIColor colorWithRed:0.14f green:0.14f blue:0.15f alpha:1.0f];
        activeFg = [UIColor colorWithWhite:0.95f alpha:1.0f];
        activeIsDark = YES;
    } else if (mode == TabBarThemeLight) {
        activeBg = [UIColor colorWithRed:0.95f green:0.95f blue:0.96f alpha:1.0f];
        activeFg = [UIColor colorWithWhite:0.10f alpha:1.0f];
        activeIsDark = NO;
    } else {
        activeBg = theme.background;
        activeFg = theme.foreground;
        activeIsDark = theme.isDark;
    }
    UIColor *activeShadow = activeIsDark ? [UIColor colorWithWhite:0.0f alpha:0.65f] : [UIColor colorWithWhite:1.0f alpha:0.75f];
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
            tab.backgroundColor = activeBg;
            UIView *topEdge = [[UIView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, tabW, px)];
            topEdge.backgroundColor = highlightCol;
            [tab addSubview:topEdge];

            UIView *leftEdge = [[UIView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, px, kTabBarHeight)];
            leftEdge.tag = kTabLeftEdgeTag;
            leftEdge.backgroundColor = dividerCol;
            leftEdge.hidden = (i == 0);
            [tab addSubview:leftEdge];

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
        btn.titleLabel.shadowOffset = (active ? activeIsDark : isDark) ? CGSizeMake(0.0f, -1.0f) : CGSizeMake(0.0f, 1.0f);
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
        NSString *t = [sess.displayTitle length] ? sess.displayTitle : [NSString stringWithFormat:NSLocalizedString(@"SHELL_FALLBACK_FMT", nil), sess.tabId];
        [btn setTitle:t forState:UIControlStateNormal];
        [btn setTitleColor:active ? activeFg : inactiveFg forState:UIControlStateNormal];
        [btn setTitleShadowColor:active ? activeShadow : embossShadow forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [tab addSubview:btn];

        [_tabScroll addSubview:tab];
        [_tabViews addObject:tab];
        [self updateProgressBarOnTabView:tab forSession:sess];
        x += tabW;
    }

    _tabScroll.contentSize = CGSizeMake(x, kTabBarHeight);
    BOOL scrollable = (x > _tabScroll.bounds.size.width + 0.5f);
    _tabScroll.scrollEnabled = scrollable;
    if (scrollable && activeCenterX > 0.0f) {
        CGFloat targetX = MAX(0.0f, MIN(x - _tabScroll.bounds.size.width, activeCenterX - _tabScroll.bounds.size.width * 0.5f));
        [_tabScroll setContentOffset:CGPointMake(targetX, 0.0f) animated:NO];
    } else if (!scrollable && _tabScroll.contentOffset.x != 0.0f) {
        [_tabScroll setContentOffset:CGPointZero animated:NO];
    }
}

- (void)updateProgressBarOnTabView:(UIView *)tab forSession:(TerminalSession *)sess {
    UIView *bar = [tab viewWithTag:kTabProgressTag];
    int state = sess.progressState;
    int prog = sess.progressValue;
    if (state <= 0 || sess.hasExited) {
        if (bar) {
            [bar.layer removeAllAnimations];
            [bar removeFromSuperview];
        }
        return;
    }

    CGFloat tabW = tab.bounds.size.width;
    CGFloat barH = 2.5f;
    CGFloat w = (state == 3) ? tabW : ((prog > 0) ? MAX(2.0f, tabW * (CGFloat)prog / 100.0f) : tabW);
    if (state == 1 && prog <= 0) w = 0.0f;

    UIColor *col;
    if (state == 2) col = [UIColor colorWithRed:0.85f green:0.25f blue:0.21f alpha:1.0f];
    else if (state == 4) col = [UIColor colorWithRed:0.88f green:0.58f blue:0.14f alpha:1.0f];
    else col = [UIColor colorWithRed:0.18f green:0.50f blue:0.93f alpha:1.0f];

    if (!bar) {
        bar = [[UIView alloc] initWithFrame:CGRectMake(0.0f, kTabBarHeight - barH, w, barH)];
        bar.tag = kTabProgressTag;
        bar.userInteractionEnabled = NO;
        [tab addSubview:bar];
    } else {
        bar.frame = CGRectMake(0.0f, kTabBarHeight - barH, w, barH);
    }
    bar.backgroundColor = col;

    [bar.layer removeAllAnimations];
    if (state == 3) {
        bar.alpha = 0.90f;
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue = @0.90f;
        pulse.toValue = @0.35f;
        pulse.duration = 0.70;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        [bar.layer addAnimation:pulse forKey:@"pulse"];
    } else {
        bar.alpha = 1.0f;
    }
}

#pragma mark - Safari-style tab reordering

- (NSInteger)tabIndexAtScrollPoint:(CGPoint)pt outIsCloseButton:(BOOL *)isClose {
    NSUInteger count = [_tabViews count];
    for (NSUInteger i = 0; i < count; i++) {
        UIView *tv = [_tabViews objectAtIndex:i];
        if (CGRectContainsPoint(tv.frame, pt)) {
            if (isClose) {
                CGPoint local = [tv convertPoint:pt fromView:_tabScroll];
                *isClose = (count > 1 && local.x < 28.0f);
            }
            return (NSInteger)i;
        }
    }
    if (isClose) *isClose = NO;
    return NSNotFound;
}

- (void)stopDragScrollTimer {
    [_dragScrollTimer invalidate];
    _dragScrollTimer = nil;
}

- (void)cancelActiveTabDrag {
    [self stopDragScrollTimer];
    _dropGeneration++;
    _dropAnimating = NO;
    if (_draggingTabView) {
        [_draggingTabView.layer removeAllAnimations];
        _draggingTabView = nil;
        _draggingIndex = NSNotFound;
        _tabScroll.scrollEnabled = (_tabScroll.contentSize.width > _tabScroll.bounds.size.width + 0.5f);
    }
}

- (void)applyLiftedAppearanceToTab:(UIView *)tab active:(BOOL)active {
    BOOL isDark = [self tabBarIsDark];
    CGFloat px = 1.0f / [UIScreen mainScreen].scale;
    UIColor *dividerCol = isDark ? [UIColor colorWithWhite:0.08f alpha:0.90f] : [UIColor colorWithWhite:0.52f alpha:0.90f];
    UIColor *highlightCol = [UIColor colorWithWhite:1.0f alpha:isDark ? 0.18f : 0.78f];

    if (active) {
        UIView *leftEdge = [tab viewWithTag:kTabLeftEdgeTag];
        leftEdge.hidden = NO;
    } else if (![tab viewWithTag:kTabBgLayerTag]) {
        UIView *bg = [[UIView alloc] initWithFrame:tab.bounds];
        bg.tag = kTabBgLayerTag;
        bg.userInteractionEnabled = NO;
        CAGradientLayer *grad = [CAGradientLayer layer];
        grad.frame = bg.bounds;
        if (isDark) {
            grad.colors = @[
                (id)[UIColor colorWithRed:0.28f green:0.28f blue:0.30f alpha:1.0f].CGColor,
                (id)[UIColor colorWithRed:0.19f green:0.19f blue:0.21f alpha:1.0f].CGColor,
            ];
        } else {
            grad.colors = @[
                (id)[UIColor colorWithRed:0.93f green:0.93f blue:0.94f alpha:1.0f].CGColor,
                (id)[UIColor colorWithRed:0.83f green:0.83f blue:0.85f alpha:1.0f].CGColor,
            ];
        }
        [bg.layer addSublayer:grad];
        [tab insertSubview:bg atIndex:0];

        UIView *topEdge = [[UIView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, tab.bounds.size.width, px)];
        topEdge.backgroundColor = highlightCol;
        [tab addSubview:topEdge];

        UIView *leftEdge = [[UIView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, px, kTabBarHeight)];
        leftEdge.tag = kTabLeftEdgeTag;
        leftEdge.backgroundColor = dividerCol;
        [tab addSubview:leftEdge];

        UIView *bottomEdge = [[UIView alloc] initWithFrame:CGRectMake(0.0f, kTabBarHeight - px, tab.bounds.size.width, px)];
        bottomEdge.backgroundColor = dividerCol;
        [tab addSubview:bottomEdge];
    }

    float targetOpacity = isDark ? 0.58f : 0.30f;
    CALayer *layer = tab.layer;
    layer.shadowColor = [UIColor blackColor].CGColor;
    layer.shadowOffset = CGSizeZero;
    layer.shadowRadius = 4.0f;
    layer.shadowPath = [UIBezierPath bezierPathWithRect:tab.bounds].CGPath;

    CABasicAnimation *sh = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
    sh.fromValue = @(layer.shadowOpacity);
    sh.toValue = @(targetOpacity);
    sh.duration = 0.14;
    sh.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [layer addAnimation:sh forKey:@"shadowOpacity"];
    layer.shadowOpacity = targetOpacity;
}

- (void)beginTabDragAtIndex:(NSInteger)idx gesture:(UIGestureRecognizer *)gr {
    if (_draggingTabView || [_sessions count] < 2) return;
    if (idx < 0 || idx >= (NSInteger)[_tabViews count]) return;

    _draggingIndex = idx;
    _draggingTabView = [_tabViews objectAtIndex:(NSUInteger)idx];
    _dragTabWidth = _draggingTabView.frame.size.width;

    CGPoint pt = [gr locationInView:_tabScroll];
    _dragTouchOffsetX = pt.x - _draggingTabView.frame.origin.x;
    _dragLastTouchInBarX = [gr locationInView:_tabBar].x;
    _tabScroll.scrollEnabled = NO;

    [_tabScroll bringSubviewToFront:_draggingTabView];
    [self applyLiftedAppearanceToTab:_draggingTabView active:(idx == _activeIndex)];

    if (_tabScroll.contentSize.width > _tabScroll.bounds.size.width + 0.5f) {
        [self stopDragScrollTimer];
        _dragScrollTimer = [NSTimer scheduledTimerWithTimeInterval:(1.0 / 60.0)
                                                            target:self
                                                          selector:@selector(onDragScrollTick:)
                                                          userInfo:nil
                                                           repeats:YES];
    }
}

- (void)animateNeighborTabs {
    NSUInteger count = [_tabViews count];
    [UIView animateWithDuration:0.20
                          delay:0.0
                        options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction)
                     animations:^{
        for (NSUInteger j = 0; j < count; j++) {
            if ((NSInteger)j == self->_draggingIndex) continue;
            UIView *tv = [self->_tabViews objectAtIndex:j];
            CGRect f = tv.frame;
            f.origin.x = (CGFloat)j * self->_dragTabWidth;
            tv.frame = f;
            if ((NSInteger)j == self->_activeIndex) {
                UIView *leftEdge = [tv viewWithTag:kTabLeftEdgeTag];
                leftEdge.hidden = (j == 0);
            }
        }
    } completion:nil];
}

- (void)updateTabDragWithLocationInScroll:(CGPoint)pt {
    if (!_draggingTabView) return;
    NSInteger count = (NSInteger)[_sessions count];
    if (count < 2) return;

    CGFloat maxX = MAX(0.0f, _tabScroll.contentSize.width - _dragTabWidth);
    CGFloat newX = MAX(0.0f, MIN(maxX, pt.x - _dragTouchOffsetX));
    CGRect f = _draggingTabView.frame;
    f.origin.x = newX;
    _draggingTabView.frame = f;

    CGFloat centerX = newX + _dragTabWidth * 0.5f;
    CGFloat hysteresis = MIN(6.0f, _dragTabWidth * 0.06f);
    NSInteger newIdx = _draggingIndex;

    while (newIdx + 1 < count && centerX > ((CGFloat)(newIdx + 1) * _dragTabWidth + hysteresis)) {
        newIdx++;
    }
    while (newIdx - 1 >= 0 && centerX < ((CGFloat)newIdx * _dragTabWidth - hysteresis)) {
        newIdx--;
    }

    if (newIdx != _draggingIndex) {
        NSInteger fromIdx = _draggingIndex;
        id sess = [_sessions objectAtIndex:(NSUInteger)fromIdx];
        [_sessions removeObjectAtIndex:(NSUInteger)fromIdx];
        [_sessions insertObject:sess atIndex:(NSUInteger)newIdx];

        id tv = [_tabViews objectAtIndex:(NSUInteger)fromIdx];
        [_tabViews removeObjectAtIndex:(NSUInteger)fromIdx];
        [_tabViews insertObject:tv atIndex:(NSUInteger)newIdx];

        if (_activeIndex == fromIdx) {
            _activeIndex = newIdx;
        } else if (fromIdx < _activeIndex && _activeIndex <= newIdx) {
            _activeIndex--;
        } else if (newIdx <= _activeIndex && _activeIndex < fromIdx) {
            _activeIndex++;
        }

        _draggingIndex = newIdx;
        [self animateNeighborTabs];
        [_tabScroll bringSubviewToFront:_draggingTabView];
    }
}

- (void)onDragScrollTick:(NSTimer *)timer {
    if (!_draggingTabView) {
        [self stopDragScrollTimer];
        return;
    }
    CGFloat maxOffX = MAX(0.0f, _tabScroll.contentSize.width - _tabScroll.bounds.size.width);
    if (maxOffX <= 0.5f) {
        [self stopDragScrollTimer];
        return;
    }

    CGFloat leftBound = CGRectGetMinX(_tabScroll.frame);
    CGFloat rightBound = CGRectGetMaxX(_tabScroll.frame);
    CGFloat edgeZone = 34.0f;
    CGFloat speed = 0.0f;

    if (_dragLastTouchInBarX < leftBound + edgeZone) {
        CGFloat frac = MAX(0.0f, MIN(1.0f, (leftBound + edgeZone - _dragLastTouchInBarX) / edgeZone));
        speed = -CGCeil(frac * 7.0f);
    } else if (_dragLastTouchInBarX > rightBound - edgeZone) {
        CGFloat frac = MAX(0.0f, MIN(1.0f, (_dragLastTouchInBarX - (rightBound - edgeZone)) / edgeZone));
        speed = CGCeil(frac * 7.0f);
    }

    if (speed != 0.0f) {
        CGFloat curOffX = _tabScroll.contentOffset.x;
        CGFloat nextOffX = MAX(0.0f, MIN(maxOffX, curOffX + speed));
        if (CGFabs(nextOffX - curOffX) > 0.1f) {
            _tabScroll.contentOffset = CGPointMake(nextOffX, 0.0f);
            CGPoint ptInScroll = CGPointMake(_dragLastTouchInBarX - leftBound + nextOffX, kTabBarHeight * 0.5f);
            [self updateTabDragWithLocationInScroll:ptInScroll];
        }
    }
}

- (void)finishTabDrag {
    if (!_draggingTabView) return;
    [self stopDragScrollTimer];

    UIView *dropped = _draggingTabView;
    NSInteger finalIdx = _draggingIndex;
    CGFloat tabW = _dragTabWidth;
    _draggingTabView = nil;
    _draggingIndex = NSNotFound;
    _tabScroll.scrollEnabled = (_tabScroll.contentSize.width > _tabScroll.bounds.size.width + 0.5f);

    CGRect targetFrame = CGRectMake((CGFloat)finalIdx * tabW, 0.0f, tabW, kTabBarHeight);
    _dropAnimating = YES;
    NSUInteger gen = ++_dropGeneration;

    CABasicAnimation *sh = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
    sh.fromValue = @(dropped.layer.shadowOpacity);
    sh.toValue = @0.0f;
    sh.duration = 0.18;
    sh.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [dropped.layer addAnimation:sh forKey:@"shadowOpacity"];
    dropped.layer.shadowOpacity = 0.0f;

    [UIView animateWithDuration:0.18
                          delay:0.0
                        options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState)
                     animations:^{
        dropped.frame = targetFrame;
    } completion:^(BOOL finished) {
        if (gen == self->_dropGeneration && !self->_draggingTabView) {
            self->_dropAnimating = NO;
            [self rebuildTabButtons];
        }
    }];
}

- (void)handleTabDragGesture:(UIGestureRecognizer *)gr {
    switch (gr.state) {
        case UIGestureRecognizerStateBegan: {
            if (_dropAnimating) {
                [self rebuildTabButtons];
            }
            CGPoint pt = [gr locationInView:_tabScroll];
            BOOL isClose = NO;
            NSInteger idx = [self tabIndexAtScrollPoint:pt outIsCloseButton:&isClose];
            if (idx != NSNotFound && !isClose) {
                [self beginTabDragAtIndex:idx gesture:gr];
            }
            break;
        }
        case UIGestureRecognizerStateChanged: {
            if (!_draggingTabView) break;
            _dragLastTouchInBarX = [gr locationInView:_tabBar].x;
            [self updateTabDragWithLocationInScroll:[gr locationInView:_tabScroll]];
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed: {
            if (_draggingTabView) {
                [self finishTabDrag];
            }
            break;
        }
        default:
            break;
    }
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    if (gr != _tabLongPress && gr != _tabPan) return YES;
    if (_draggingTabView || [_sessions count] < 2) return NO;

    CGPoint pt = [gr locationInView:_tabScroll];
    BOOL isClose = NO;
    NSInteger idx = [self tabIndexAtScrollPoint:pt outIsCloseButton:&isClose];
    if (idx == NSNotFound || isClose) return NO;

    if (gr == _tabPan) {
        if (_tabScroll.contentSize.width > _tabScroll.bounds.size.width + 0.5f) {
            return NO;
        }
        CGPoint vel = [_tabPan velocityInView:_tabScroll];
        return CGFabs(vel.x) > CGFabs(vel.y) * 0.8f;
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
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
                                     theme:(NSString *)theme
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
    if ([theme length]) sess.themeName = theme;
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
    [self cancelActiveTabDrag];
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
        [self addSessionWithCommand:nil cwd:nil title:nil theme:nil cols:c rows:r skipLayout:NO];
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
    [self cancelActiveTabDrag];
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
    [self addSessionWithCommand:nil cwd:nil title:nil theme:nil cols:c rows:r skipLayout:NO];
}

- (void)addTabLongPressed:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    NSArray *themes = [TerminalTheme allThemes];
    if ([themes count] == 0) return;

    NSMutableArray *names = [NSMutableArray arrayWithCapacity:[themes count]];
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:NSLocalizedString(@"NEW_TAB_PROFILE", nil)
                                                       delegate:self
                                              cancelButtonTitle:nil
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:nil];
    for (TerminalTheme *t in themes) {
        [names addObject:t.name];
        [sheet addButtonWithTitle:t.name];
    }
    sheet.cancelButtonIndex = [sheet addButtonWithTitle:NSLocalizedString(@"CANCEL", nil)];
    _profileSheetThemeNames = names;

    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) {
        [sheet showFromRect:_addTabBtn.bounds inView:_addTabBtn animated:YES];
    } else {
        [sheet showInView:self.view];
    }
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)idx {
    NSArray *names = _profileSheetThemeNames;
    _profileSheetThemeNames = nil;
    if (!names || idx < 0 || idx >= (NSInteger)[names count]) return;
    NSString *themeName = [names objectAtIndex:(NSUInteger)idx];
    int c = 80, r = 24;
    [_terminalView estimatedCols:&c rows:&r];
    [self addSessionWithCommand:nil cwd:nil title:nil theme:themeName cols:c rows:r skipLayout:NO];
}

- (void)tabTapped:(UIButton *)btn {
    if (_draggingTabView) return;
    int tid = (int)btn.tag;
    NSInteger idx = [self indexOfSessionWithTabId:tid];
    if (idx != NSNotFound) {
        [self selectSessionAtIndex:idx];
    }
}

- (void)closeTabTapped:(UIButton *)btn {
    if (_draggingTabView) return;
    int tid = (int)btn.tag;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSInteger idx = [self indexOfSessionWithTabId:tid];
        if (idx == NSNotFound) return;
        TerminalSession *sess = [self->_sessions objectAtIndex:(NSUInteger)idx];
        NSString *proc = [sess runningForegroundProcessName];
        if (proc) {
            self->_pendingCloseTabId = tid;
            UIAlertView *av = [[UIAlertView alloc]
                initWithTitle:NSLocalizedString(@"CLOSE_TAB_TITLE", nil)
                      message:[NSString stringWithFormat:NSLocalizedString(@"CLOSE_TAB_MSG_FMT", nil), proc]
                     delegate:self
            cancelButtonTitle:NSLocalizedString(@"CANCEL", nil)
            otherButtonTitles:NSLocalizedString(@"EXIT_CLOSE", nil), nil];
            av.tag = 400;
            [av show];
            return;
        }
        [self closeSessionAtIndex:idx];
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
    if (CGFabs(overlap - _keyboardHeight) < 0.5f) return;

    double dur = [[info objectForKey:UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationCurve curve = (UIViewAnimationCurve)[[info objectForKey:UIKeyboardAnimationCurveUserInfoKey] integerValue];
    UIViewAnimationOptions opts = (UIViewAnimationOptions)(curve << 16) | UIViewAnimationOptionBeginFromCurrentState;
    BOOL terminalExpanding = (overlap < _keyboardHeight);
    _keyboardHeight = overlap;

    if (terminalExpanding) {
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
    BOOL isDark = [self tabBarIsDark];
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

- (void)handleImportedThemeURL:(NSURL *)url {
    if (!url || ![url isFileURL]) return;
    NSString *err = nil;
    NSString *name = [TerminalTheme importTerminalThemeAtURL:url error:&err];
    if (name) {
        NSString *msg = [NSString stringWithFormat:NSLocalizedString(@"THEME_IMPORTED_FMT", nil), name];
        [SkeuoHUD showInView:self.view text:msg duration:2.0];
    } else {
        [SkeuoHUD showInView:self.view text:NSLocalizedString(@"THEME_IMPORT_FAILED", nil) duration:2.0];
    }
    NSString *path = [url path];
    if ([path rangeOfString:@"/Documents/Inbox/"].location != NSNotFound) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    }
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
            @"version": @"2.5.1",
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
        NSString *themeReq = [[req objectForKey:@"theme"] isKindOfClass:[NSString class]] ? [req objectForKey:@"theme"] : nil;
        NSString *themeCanonical = nil;
        if ([themeReq length] > 0) {
            NSInteger tIdx = [TerminalTheme indexOfThemeNamed:themeReq];
            if (tIdx < 0) return @{ @"ok": @NO, @"error": @"theme not found" };
            themeCanonical = [TerminalTheme themeAtIndex:tIdx].name;
        }
        int c = 80, r = 24;
        [_terminalView estimatedCols:&c rows:&r];
        TerminalSession *s = [self addSessionWithCommand:ocmd cwd:cwd title:title theme:themeCanonical cols:c rows:r skipLayout:NO];
        return @{ @"ok": @YES, @"id": @(s.tabId) };
    }

    if ([cmd isEqualToString:@"clear"]) {
        int tid = [req objectForKey:@"tab"] ? [[req objectForKey:@"tab"] intValue] : -1;
        TerminalSession *s = [self sessionWithTabId:tid];
        if (!s) return @{ @"ok": @NO, @"error": @"tab not found" };
        vt_term_lock(s.vt);
        vt_term_clear_scrollback(s.vt);
        vt_term_set_scrollback_offset(s.vt, 0);
        vt_term_unlock(s.vt);
        if (s == _terminalView.session) {
            [_terminalView refreshDisplay];
        }
        return @{ @"ok": @YES };
    }

    if ([cmd isEqualToString:@"man"]) {
        NSString *rawPage = [req objectForKey:@"page"];
        NSString *rawSec = [req objectForKey:@"section"];
        if (![rawPage isKindOfClass:[NSString class]]) {
            return @{ @"ok": @NO, @"error": @"missing page" };
        }
        NSString *page = [rawPage stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *sec = [rawSec isKindOfClass:[NSString class]]
            ? [rawSec stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
            : nil;
        if ([sec length] == 0) sec = nil;
        if (!sec) {
            NSRange openP = [page rangeOfString:@"("];
            if (openP.location != NSNotFound && [page hasSuffix:@")"] && openP.location > 0) {
                NSString *candSec = [page substringWithRange:NSMakeRange(openP.location + 1, [page length] - openP.location - 2)];
                if ([candSec length] > 0 && [candSec length] <= 8) {
                    sec = candSec;
                    page = [page substringToIndex:openP.location];
                }
            }
        }
        NSCharacterSet *validPage = [NSCharacterSet characterSetWithCharactersInString:
            @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.:+"];
        NSCharacterSet *validSec = [NSCharacterSet characterSetWithCharactersInString:
            @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"];
        if ([page length] == 0 || [page hasPrefix:@"-"] || [[page stringByTrimmingCharactersInSet:validPage] length] != 0) {
            return @{ @"ok": @NO, @"error": @"invalid page" };
        }
        if (sec && ([sec length] > 8 || [[sec stringByTrimmingCharactersInSet:validSec] length] != 0)) {
            return @{ @"ok": @NO, @"error": @"invalid section" };
        }
        TerminalSession *s = [self openManPageSession:page section:sec];
        if (!s) return @{ @"ok": @NO, @"error": @"failed to open man page" };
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
    if ([AppSettings sharedSettings].exitAction == ExitActionClose && !session.scrollToTopOnExit) {
        NSUInteger idx = [_sessions indexOfObject:session];
        if (idx != NSNotFound) {
            [self closeSessionAtIndex:(NSInteger)idx];
            return;
        }
    }
    [self rebuildTabButtons];
    if (session == _terminalView.session) {
        [_terminalView refreshDisplay];
    }
}

- (void)terminalSessionProgressChanged:(TerminalSession *)session state:(int)state progress:(int)progress {
    NSUInteger idx = [_sessions indexOfObject:session];
    if (idx == NSNotFound || idx >= [_tabViews count]) return;
    UIView *tv = [_tabViews objectAtIndex:idx];
    [self updateProgressBarOnTabView:tv forSession:session];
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
    } else if (av.tag == 400) {
        int tid = _pendingCloseTabId;
        _pendingCloseTabId = 0;
        if (idx == 1 && tid > 0) {
            NSInteger sidx = [self indexOfSessionWithTabId:tid];
            if (sidx != NSNotFound) [self closeSessionAtIndex:sidx];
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
        [self addSessionWithCommand:cmd cwd:path title:nil theme:nil cols:c rows:r skipLayout:NO];
    } else {
        NSString *parent = [path stringByDeletingLastPathComponent];
        NSString *cmd = [NSString stringWithFormat:@"cd %@ && \"${EDITOR:-less}\" %@",
                         ShellSingleQuote(parent), ShellSingleQuote(path)];
        [self addSessionWithCommand:cmd cwd:parent title:nil theme:nil cols:c rows:r skipLayout:NO];
    }
}

- (TerminalSession *)openManPageSession:(NSString *)page section:(NSString *)section {
    if (!page || [page length] == 0) return nil;

    NSString *manPath = @"man";
    if (access("/usr/bin/man", X_OK) == 0) manPath = @"/usr/bin/man";
    else if (access("/usr/local/bin/man", X_OK) == 0) manPath = @"/usr/local/bin/man";
    else if (access("/bin/man", X_OK) == 0) manPath = @"/bin/man";

    NSMutableArray *argv = [NSMutableArray arrayWithObject:manPath];
    if (section && [section length] > 0) [argv addObject:section];
    [argv addObject:page];

    NSString *title = (section && [section length] > 0)
        ? [NSString stringWithFormat:@"%@(%@)", page, section]
        : page;

    int c = 80, r = 24;
    [_terminalView estimatedCols:&c rows:&r];

    AppSettings *s = [AppSettings sharedSettings];
    int sbMax = MAX((int)s.scrollbackLines, 5000);
    int tid = _nextTabId++;
    TerminalSession *sess = [[TerminalSession alloc] initWithTabId:tid
                                                             cols:c
                                                             rows:r
                                                    scrollbackMax:sbMax
                                                   initialCommand:nil
                                                       initialCwd:nil];
    sess.overrideTitle = title;
    sess.themeName = @"Man Page";
    sess.directArgv = argv;
    sess.formatManOverstrike = YES;
    sess.scrollToTopOnExit = YES;
    sess.delegate = self;

    [self cancelActiveTabDrag];
    TerminalSession *prev = (_activeIndex >= 0 && _activeIndex < (NSInteger)[_sessions count])
        ? [_sessions objectAtIndex:(NSUInteger)_activeIndex] : nil;
    if (prev) [prev sendFocusEvent:NO];

    [_sessions addObject:sess];
    _activeIndex = (NSInteger)[_sessions count] - 1;
    _terminalView.session = sess;
    [self layoutContent];
    [sess start];
    [self rebuildTabButtons];
    return sess;
}

- (void)terminalView:(TerminalView *)view openManPage:(NSString *)page section:(NSString *)section {
    [self openManPageSession:page section:section];
}

@end
