/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import "TerminalView.h"
#import "Settings.h"
#import "Themes.h"
#import "SkeuoChrome.h"
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>

static BOOL DrawBoxOrBlockGlyph(CGContextRef ctx, uint32_t cp, CGRect cellRect, CGColorRef color, CGFloat scale) {
    CGFloat x0 = cellRect.origin.x;
    CGFloat y0 = cellRect.origin.y;
    CGFloat w = cellRect.size.width;
    CGFloat h = cellRect.size.height;
    CGFloat cx = x0 + CGFloor(w * 0.5f * scale) / scale;
    CGFloat cy = y0 + CGFloor(h * 0.5f * scale) / scale;
    CGFloat px = 1.0f / scale;
    CGFloat lw = (w >= 9.0f) ? MAX(px, CGFloor(1.5f * scale) / scale) : px;
    CGFloat hw = lw * 2.0f;

    CGContextSetFillColorWithColor(ctx, color);

    if (cp >= 0x2580 && cp <= 0x259F) {
        if (cp == 0x2580) { CGContextFillRect(ctx, CGRectMake(x0, y0, w, h * 0.5f)); return YES; }
        if (cp >= 0x2581 && cp <= 0x2588) {
            CGFloat frac = (cp - 0x2580) / 8.0f;
            CGFloat bh = h * frac;
            CGContextFillRect(ctx, CGRectMake(x0, y0 + h - bh, w, bh));
            return YES;
        }
        if (cp >= 0x2589 && cp <= 0x258F) {
            CGFloat frac = (0x2590 - cp) / 8.0f;
            CGContextFillRect(ctx, CGRectMake(x0, y0, w * frac, h));
            return YES;
        }
        if (cp == 0x2590) { CGContextFillRect(ctx, CGRectMake(x0 + w * 0.5f, y0, w * 0.5f, h)); return YES; }
        if (cp == 0x2591 || cp == 0x2592 || cp == 0x2593) {
            CGFloat alpha = (cp == 0x2591) ? 0.25f : (cp == 0x2592) ? 0.50f : 0.75f;
            CGContextSaveGState(ctx);
            CGContextSetAlpha(ctx, alpha);
            CGContextFillRect(ctx, cellRect);
            CGContextRestoreGState(ctx);
            return YES;
        }
        if (cp == 0x2594) { CGContextFillRect(ctx, CGRectMake(x0, y0, w, h / 8.0f)); return YES; }
        if (cp == 0x2595) { CGContextFillRect(ctx, CGRectMake(x0 + w * 7.0f / 8.0f, y0, w / 8.0f, h)); return YES; }
        if (cp >= 0x2596 && cp <= 0x259F) {
            /* Bitmask: TL=1, TR=2, BL=4, BR=8 */
            static const uint8_t kQuad[10] = { 4, 8, 1, 13, 9, 7, 11, 2, 6, 14 };
            uint8_t m = kQuad[cp - 0x2596];
            CGFloat qw = w * 0.5f, qh = h * 0.5f;
            if (m & 1) CGContextFillRect(ctx, CGRectMake(x0,      y0,      qw, qh));
            if (m & 2) CGContextFillRect(ctx, CGRectMake(x0 + qw, y0,      qw, qh));
            if (m & 4) CGContextFillRect(ctx, CGRectMake(x0,      y0 + qh, qw, qh));
            if (m & 8) CGContextFillRect(ctx, CGRectMake(x0 + qw, y0 + qh, qw, qh));
            return YES;
        }
        return NO;
    }

    int l = 0, r = 0, u = 0, d = 0;
    switch (cp) {
        case 0x2500: case 0x2504: case 0x2508: case 0x254C: l = r = 1; break;
        case 0x2501: case 0x2505: case 0x2509: case 0x254D: l = r = 2; break;
        case 0x2502: case 0x2506: case 0x250A: case 0x254E: u = d = 1; break;
        case 0x2503: case 0x2507: case 0x250B: case 0x254F: u = d = 2; break;
        case 0x250C: r = d = 1; break;
        case 0x250F: r = d = 2; break;
        case 0x2510: l = d = 1; break;
        case 0x2513: l = d = 2; break;
        case 0x2514: r = u = 1; break;
        case 0x2517: r = u = 2; break;
        case 0x2518: l = u = 1; break;
        case 0x251B: l = u = 2; break;
        case 0x251C: u = d = r = 1; break;
        case 0x2523: u = d = r = 2; break;
        case 0x2524: u = d = l = 1; break;
        case 0x252B: u = d = l = 2; break;
        case 0x252C: l = r = d = 1; break;
        case 0x2533: l = r = d = 2; break;
        case 0x2534: l = r = u = 1; break;
        case 0x253B: l = r = u = 2; break;
        case 0x253C: l = r = u = d = 1; break;
        case 0x254B: l = r = u = d = 2; break;
        case 0x256D: r = d = 1; break;
        case 0x256E: l = d = 1; break;
        case 0x256F: l = u = 1; break;
        case 0x2570: r = u = 1; break;
        case 0x2574: l = 1; break;
        case 0x2575: u = 1; break;
        case 0x2576: r = 1; break;
        case 0x2577: d = 1; break;
        case 0x2578: l = 2; break;
        case 0x2579: u = 2; break;
        case 0x257A: r = 2; break;
        case 0x257B: d = 2; break;
        case 0x2550: {
            CGContextFillRect(ctx, CGRectMake(x0, cy - lw * 1.6f, w, lw));
            CGContextFillRect(ctx, CGRectMake(x0, cy + lw * 0.6f, w, lw));
            return YES;
        }
        case 0x2551: {
            CGContextFillRect(ctx, CGRectMake(cx - lw * 1.6f, y0, lw, h));
            CGContextFillRect(ctx, CGRectMake(cx + lw * 0.6f, y0, lw, h));
            return YES;
        }
        case 0x2554: {
            CGContextFillRect(ctx, CGRectMake(cx - lw * 1.6f, cy - lw * 1.6f, x0 + w - (cx - lw * 1.6f), lw));
            CGContextFillRect(ctx, CGRectMake(cx + lw * 0.6f, cy + lw * 0.6f, x0 + w - (cx + lw * 0.6f), lw));
            CGContextFillRect(ctx, CGRectMake(cx - lw * 1.6f, cy - lw * 1.6f, lw, y0 + h - (cy - lw * 1.6f)));
            CGContextFillRect(ctx, CGRectMake(cx + lw * 0.6f, cy + lw * 0.6f, lw, y0 + h - (cy + lw * 0.6f)));
            return YES;
        }
        case 0x2557: {
            CGContextFillRect(ctx, CGRectMake(x0, cy - lw * 1.6f, (cx + lw * 1.6f) - x0, lw));
            CGContextFillRect(ctx, CGRectMake(x0, cy + lw * 0.6f, (cx - lw * 0.6f) - x0, lw));
            CGContextFillRect(ctx, CGRectMake(cx + lw * 0.6f, cy - lw * 1.6f, lw, y0 + h - (cy - lw * 1.6f)));
            CGContextFillRect(ctx, CGRectMake(cx - lw * 1.6f, cy + lw * 0.6f, lw, y0 + h - (cy + lw * 0.6f)));
            return YES;
        }
        case 0x255A: {
            CGContextFillRect(ctx, CGRectMake(cx - lw * 1.6f, cy + lw * 0.6f, x0 + w - (cx - lw * 1.6f), lw));
            CGContextFillRect(ctx, CGRectMake(cx + lw * 0.6f, cy - lw * 1.6f, x0 + w - (cx + lw * 0.6f), lw));
            CGContextFillRect(ctx, CGRectMake(cx - lw * 1.6f, y0, lw, (cy + lw * 1.6f) - y0));
            CGContextFillRect(ctx, CGRectMake(cx + lw * 0.6f, y0, lw, (cy - lw * 0.6f) - y0));
            return YES;
        }
        case 0x255D: {
            CGContextFillRect(ctx, CGRectMake(x0, cy + lw * 0.6f, (cx + lw * 1.6f) - x0, lw));
            CGContextFillRect(ctx, CGRectMake(x0, cy - lw * 1.6f, (cx - lw * 0.6f) - x0, lw));
            CGContextFillRect(ctx, CGRectMake(cx + lw * 0.6f, y0, lw, (cy + lw * 1.6f) - y0));
            CGContextFillRect(ctx, CGRectMake(cx - lw * 1.6f, y0, lw, (cy - lw * 0.6f) - y0));
            return YES;
        }
        default:
            return NO;
    }

    if (l) { CGFloat t = (l == 2) ? hw : lw; CGContextFillRect(ctx, CGRectMake(x0, cy - t * 0.5f, cx - x0 + t * 0.5f, t)); }
    if (r) { CGFloat t = (r == 2) ? hw : lw; CGContextFillRect(ctx, CGRectMake(cx - t * 0.5f, cy - t * 0.5f, x0 + w - cx + t * 0.5f, t)); }
    if (u) { CGFloat t = (u == 2) ? hw : lw; CGContextFillRect(ctx, CGRectMake(cx - t * 0.5f, y0, t, cy - y0 + t * 0.5f)); }
    if (d) { CGFloat t = (d == 2) ? hw : lw; CGContextFillRect(ctx, CGRectMake(cx - t * 0.5f, cy - t * 0.5f, t, y0 + h - cy + t * 0.5f)); }
    return YES;
}

static NSString *DetectURLInText(NSString *text) {
    if ([text length] <= 8) return nil;
    NSRange r = [text rangeOfString:@"https://"];
    if (r.location == NSNotFound) r = [text rangeOfString:@"http://"];
    if (r.location == NSNotFound) return nil;
    NSString *cand = [text substringFromIndex:r.location];
    NSRange ws = [cand rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (ws.location != NSNotFound) cand = [cand substringToIndex:ws.location];
    NSCharacterSet *trim = [NSCharacterSet characterSetWithCharactersInString:@".,;:)]}>'\"\t\r\n "];
    cand = [cand stringByTrimmingCharactersInSet:trim];
    return ([cand length] > 8) ? cand : nil;
}

static CGColorRef CreateCGColorRGB(CGColorSpaceRef cs, uint32_t rgb, CGFloat alpha) {
    CGFloat comps[4] = {
        ((rgb >> 16) & 0xFF) / 255.0f,
        ((rgb >> 8) & 0xFF) / 255.0f,
        (rgb & 0xFF) / 255.0f,
        alpha,
    };
    return CGColorCreate(cs, comps);
}

@interface TerminalSelectionHandleView : UIView
@property (nonatomic, assign) BOOL isStart;
@property (nonatomic, assign) CGFloat stemTop;
@property (nonatomic, assign) CGFloat stemHeight;
@end

@implementation TerminalSelectionHandleView

- (instancetype)initWithFrame:(CGRect)frame isStart:(BOOL)isStart {
    self = [super initWithFrame:frame];
    if (self) {
        _isStart = isStart;
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = YES;
        self.hidden = YES;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    CGFloat cx = CGFloor(self.bounds.size.width * 0.5f);
    CGFloat stemW = 2.0f;
    CGFloat dotR = 5.5f;
    UIColor *blue = [UIColor colorWithRed:0.12f green:0.38f blue:0.85f alpha:1.0f];

    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0.0f, 1.0f), 1.5f, [UIColor colorWithWhite:0.0f alpha:0.35f].CGColor);
    CGContextSetFillColorWithColor(ctx, blue.CGColor);
    CGContextFillRect(ctx, CGRectMake(cx - stemW * 0.5f, _stemTop, stemW, _stemHeight));

    CGFloat dotCY = _isStart ? (_stemTop - dotR + 1.0f) : (_stemTop + _stemHeight + dotR - 1.0f);
    CGRect dotRect = CGRectMake(cx - dotR, dotCY - dotR, dotR * 2.0f, dotR * 2.0f);
    CGContextFillEllipseInRect(ctx, dotRect);
    CGContextRestoreGState(ctx);

    CGRect shineRect = CGRectMake(dotRect.origin.x + 2.5f, dotRect.origin.y + 1.5f, dotR * 2.0f - 5.0f, dotR * 0.85f);
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:1.0f alpha:0.38f].CGColor);
    CGContextFillEllipseInRect(ctx, shineRect);
}

@end

@interface TerminalView ()
{
    CTFontRef _fontReg;
    CTFontRef _fontBold;
    CTFontRef _fontItalic;
    CTFontRef _fontBoldItalic;
    CGGlyph _asciiGlyphs[4][128];
    BOOL _asciiLoaded[4];

    CGColorSpaceRef _rgbSpace;
    CGColorRef _paletteCG[256];
    CGColorRef _fgCG;
    CGColorRef _bgCG;
    CGColorRef _cursorCG;
    CGColorRef _modCursorCG;
    CGColorRef _linkCG;
    CGColorRef _lastTrueCG;
    uint32_t _lastTrueRGB;
    BOOL _hasLastTrueCG;
    CGColorRef _lastDimCG;
    CGColorRef _lastDimBaseCG;
    NSInteger _cachedThemeIndex;
    NSUInteger _cachedPaletteVersion;
    __weak TerminalSession *_cachedColorSession;

    CGFloat _cellW;
    CGFloat _cellH;
    CGFloat _ascent;
    CGFloat _descent;
    CGFloat _topPad;
    CGFloat _leftPad;

    NSTimer *_blinkTimer;
    BOOL _blinkOn;
    BOOL _cursorPhaseOn;
    int _blinkTick;

    int _lastCurX;
    int _lastCurY;
    BOOL _lastCurVis;
    int _lastSbOff;
    BOOL _lastCtrlOrAlt;

    CGFloat _scrollAccum;
    int _lastBadgeOffset;
    BOOL _mouseDragging;
    int _lastMouseCol;
    int _lastMouseRow;

    CGFloat _pinchStartFontSize;

    BOOL _hasSelection;
    int _selStartRow;
    int _selStartCol;
    int _selEndRow;
    int _selEndCol;
    NSString *_detectedURL;
    NSString *_detectedManName;
    NSString *_detectedManSection;
    BOOL _lastThemeDark;
    TerminalSelectionHandleView *_startHandle;
    TerminalSelectionHandleView *_endHandle;
    int _activeDragHandle;
    CGPoint _lastDragPoint;
    NSTimer *_selScrollTimer;

    UIView *_bellView;
    UIButton *_scrollBottomBtn;
    SkeuoBarView *_exitBanner;
    UILabel *_exitLabel;
    SkeuoKeyButton *_restartBtn;
}
@end

@implementation TerminalView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
        self.contentMode = UIViewContentModeTopLeft;
        self.clipsToBounds = YES;
        self.contentScaleFactor = [[UIScreen mainScreen] scale];
        self.multipleTouchEnabled = YES;
        _rgbSpace = CGColorSpaceCreateDeviceRGB();
        _modCursorCG = CreateCGColorRGB(_rgbSpace, 0x338CFFu, 1.0f);
        _cachedThemeIndex = -1;
        _lastCurX = -1;
        _lastCurY = -1;
        _lastSbOff = -1;
        _blinkOn = YES;
        _cursorPhaseOn = YES;
        _topPad = 2.0f;
        _leftPad = 3.0f;

        CGFloat barH = (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) ? 52.0f : 44.0f;
        _extraKeysBar = [[ExtraKeysBar alloc] initWithFrame:CGRectMake(0, 0, frame.size.width, barH)];
        _extraKeysBar.delegate = self;

        _lastBadgeOffset = -1;

        _bellView = [[UIView alloc] initWithFrame:self.bounds];
        _bellView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _bellView.backgroundColor = [UIColor whiteColor];
        _bellView.alpha = 0.0f;
        _bellView.userInteractionEnabled = NO;
        [self addSubview:_bellView];

        _scrollBottomBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _scrollBottomBtn.hidden = YES;
        _scrollBottomBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.0f];
        [_scrollBottomBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [_scrollBottomBtn setTitleShadowColor:[UIColor colorWithWhite:0.0f alpha:0.6f] forState:UIControlStateNormal];
        _scrollBottomBtn.titleLabel.shadowOffset = CGSizeMake(0.0f, -1.0f);
        [_scrollBottomBtn setImage:SkeuoIconDownArrow(10.0f, [UIColor whiteColor]) forState:UIControlStateNormal];
        _scrollBottomBtn.contentEdgeInsets = UIEdgeInsetsMake(3.0f, 8.0f, 3.0f, 9.0f);
        _scrollBottomBtn.titleEdgeInsets = UIEdgeInsetsMake(0.0f, 4.0f, 0.0f, -4.0f);
        _scrollBottomBtn.layer.cornerRadius = 11.0f;
        _scrollBottomBtn.layer.masksToBounds = YES;
        _scrollBottomBtn.layer.borderWidth = 1.0f;
        _scrollBottomBtn.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.22f].CGColor;
        _scrollBottomBtn.backgroundColor = [UIColor colorWithWhite:0.12f alpha:0.82f];
        [_scrollBottomBtn addTarget:self action:@selector(scrollToBottom) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_scrollBottomBtn];

        _exitBanner = [[SkeuoBarView alloc] initWithFrame:CGRectMake(0, frame.size.height - 38.0f, frame.size.width, 38.0f)];
        _exitBanner.isDark = YES;
        _exitBanner.topBevel = YES;
        _exitBanner.bottomBevel = NO;
        _exitBanner.hidden = YES;

        _exitLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _exitLabel.backgroundColor = [UIColor clearColor];
        _exitLabel.font = [UIFont systemFontOfSize:12.5f];
        _exitLabel.shadowOffset = CGSizeMake(0.0f, -1.0f);
        [_exitBanner addSubview:_exitLabel];

        _restartBtn = [[SkeuoKeyButton alloc] initWithFrame:CGRectZero];
        _restartBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0f];
        _restartBtn.titleLabel.adjustsFontSizeToFitWidth = YES;
        _restartBtn.titleLabel.minimumScaleFactor = 0.8f;
        [_restartBtn setTitle:NSLocalizedString(@"RESTART", nil) forState:UIControlStateNormal];
        [_restartBtn addTarget:self action:@selector(restartSessionTapped) forControlEvents:UIControlEventTouchUpInside];
        [_exitBanner addSubview:_restartBtn];
        [self addSubview:_exitBanner];

        _startHandle = [[TerminalSelectionHandleView alloc] initWithFrame:CGRectMake(0, 0, 44, 44) isStart:YES];
        UIPanGestureRecognizer *startPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleStartSelectionDrag:)];
        [_startHandle addGestureRecognizer:startPan];
        [self addSubview:_startHandle];

        _endHandle = [[TerminalSelectionHandleView alloc] initWithFrame:CGRectMake(0, 0, 44, 44) isStart:NO];
        UIPanGestureRecognizer *endPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleEndSelectionDrag:)];
        [_endHandle addGestureRecognizer:endPan];
        [self addSubview:_endHandle];

        UITapGestureRecognizer *tripleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTripleTap:)];
        tripleTap.numberOfTapsRequired = 3;
        [self addGestureRecognizer:tripleTap];

        UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTap:)];
        doubleTap.numberOfTapsRequired = 2;
        [doubleTap requireGestureRecognizerToFail:tripleTap];
        [self addGestureRecognizer:doubleTap];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
        [tap requireGestureRecognizerToFail:doubleTap];
        [self addGestureRecognizer:tap];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        pan.minimumNumberOfTouches = 1;
        pan.maximumNumberOfTouches = 1;
        [pan requireGestureRecognizerToFail:startPan];
        [pan requireGestureRecognizerToFail:endPan];
        [self addGestureRecognizer:pan];

        UIPanGestureRecognizer *twoFingerPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleTwoFingerPan:)];
        twoFingerPan.minimumNumberOfTouches = 2;
        twoFingerPan.maximumNumberOfTouches = 2;
        [self addGestureRecognizer:twoFingerPan];

        UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(handlePinch:)];
        [self addGestureRecognizer:pinch];

        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
        lp.minimumPressDuration = 0.45;
        [self addGestureRecognizer:lp];

        _blinkTimer = [NSTimer scheduledTimerWithTimeInterval:0.55 target:self selector:@selector(onBlinkTick:) userInfo:nil repeats:YES];
    }
    return self;
}

- (void)dealloc {
    [_blinkTimer invalidate];
    [_selScrollTimer invalidate];
    [self releaseFonts];
    [self releaseColorCache];
    if (_modCursorCG) { CGColorRelease(_modCursorCG); _modCursorCG = NULL; }
    if (_rgbSpace) { CGColorSpaceRelease(_rgbSpace); _rgbSpace = NULL; }
}

- (void)releaseFonts {
    if (_fontReg) { CFRelease(_fontReg); _fontReg = NULL; }
    if (_fontBold) { CFRelease(_fontBold); _fontBold = NULL; }
    if (_fontItalic) { CFRelease(_fontItalic); _fontItalic = NULL; }
    if (_fontBoldItalic) { CFRelease(_fontBoldItalic); _fontBoldItalic = NULL; }
    memset(_asciiLoaded, 0, sizeof(_asciiLoaded));
}

- (void)releaseColorCache {
    for (int i = 0; i < 256; i++) {
        if (_paletteCG[i]) { CGColorRelease(_paletteCG[i]); _paletteCG[i] = NULL; }
    }
    if (_fgCG) { CGColorRelease(_fgCG); _fgCG = NULL; }
    if (_bgCG) { CGColorRelease(_bgCG); _bgCG = NULL; }
    if (_cursorCG) { CGColorRelease(_cursorCG); _cursorCG = NULL; }
    if (_linkCG) { CGColorRelease(_linkCG); _linkCG = NULL; }
    if (_lastTrueCG) { CGColorRelease(_lastTrueCG); _lastTrueCG = NULL; }
    _hasLastTrueCG = NO;
    if (_lastDimCG) { CGColorRelease(_lastDimCG); _lastDimCG = NULL; }
    _lastDimBaseCG = NULL;
    _cachedThemeIndex = -1;
}

- (void)ensureColorCacheForTheme:(TerminalTheme *)theme themeIndex:(NSInteger)themeIdx session:(TerminalSession *)session {
    NSUInteger pv = session ? session.paletteVersion : 0;
    if (_cachedThemeIndex == themeIdx && _cachedPaletteVersion == pv && _cachedColorSession == session && _fgCG && _bgCG) {
        return;
    }
    [self releaseColorCache];
    _cachedThemeIndex = themeIdx;
    _cachedPaletteVersion = pv;
    _cachedColorSession = session;

    const BOOL *hasPalOvr = session ? session.hasPaletteOverrides : NULL;
    const uint32_t *palOvr = session ? session.paletteOverrides : NULL;

    uint32_t fgRGB = (session && session.hasFgOverride) ? session.fgOverride : [theme foregroundRGB];
    uint32_t bgRGB = (session && session.hasBgOverride) ? session.bgOverride : [theme backgroundRGB];
    uint32_t curRGB = (session && session.hasCursorOverride) ? session.cursorOverride : [theme cursorRGB];

    _fgCG = CreateCGColorRGB(_rgbSpace, fgRGB, 1.0f);
    _bgCG = CreateCGColorRGB(_rgbSpace, bgRGB, 1.0f);
    _cursorCG = CreateCGColorRGB(_rgbSpace, curRGB, 1.0f);
    _linkCG = CreateCGColorRGB(_rgbSpace, theme.isDark ? 0x5FA8FFu : 0x1A63E0u, 1.0f);

    for (int i = 0; i < 256; i++) {
        uint32_t rgb;
        if (hasPalOvr && hasPalOvr[i]) rgb = palOvr[i];
        else if (i < 16) rgb = [theme ansiRGBAtIndex:i];
        else rgb = [TerminalTheme xterm256RGBAtIndex:i];
        _paletteCG[i] = CreateCGColorRGB(_rgbSpace, rgb, 1.0f);
    }
}

- (CGColorRef)cgColorForVTCode:(uint32_t)code isFg:(BOOL)isFg {
    uint32_t kind = VT_COLOR_KIND(code);
    if (kind == VT_COLOR_DEFAULT) {
        return isFg ? _fgCG : _bgCG;
    }
    if (kind == VT_COLOR_INDEXED) {
        return _paletteCG[VT_COLOR_INDEX(code)];
    }
    uint32_t rgb = code & 0xFFFFFFu;
    if (!_hasLastTrueCG || _lastTrueRGB != rgb) {
        if (_lastTrueCG) CGColorRelease(_lastTrueCG);
        _lastTrueCG = CreateCGColorRGB(_rgbSpace, rgb, 1.0f);
        _lastTrueRGB = rgb;
        _hasLastTrueCG = YES;
    }
    return _lastTrueCG;
}

- (CGColorRef)dimColorFrom:(CGColorRef)base {
    if (_lastDimBaseCG != base || !_lastDimCG) {
        if (_lastDimCG) CGColorRelease(_lastDimCG);
        _lastDimCG = CGColorCreateCopyWithAlpha(base, 0.58f);
        _lastDimBaseCG = base;
    }
    return _lastDimCG;
}

- (NSInteger)activeThemeIndex {
    return _session ? [_session effectiveThemeIndex] : [AppSettings sharedSettings].themeIndex;
}

- (void)applyThemeChrome {
    TerminalTheme *theme = [TerminalTheme themeAtIndex:[self activeThemeIndex]];
    BOOL isDark = theme.isDark;
    BOOL darkChanged = (isDark != _lastThemeDark);
    _lastThemeDark = isDark;
    self.backgroundColor = theme.background;
    _bellView.backgroundColor = isDark ? [UIColor whiteColor] : [UIColor blackColor];
    _exitBanner.isDark = isDark;
    _restartBtn.isDark = isDark;
    _exitLabel.textColor = isDark ? [UIColor colorWithWhite:0.92f alpha:1.0f] : [UIColor colorWithWhite:0.15f alpha:1.0f];
    _exitLabel.shadowColor = isDark ? [UIColor colorWithWhite:0.0f alpha:0.65f] : [UIColor colorWithWhite:1.0f alpha:0.75f];
    [_exitBanner setNeedsDisplay];
    if (darkChanged && [self isFirstResponder]) {
        [self reloadInputViews];
    }
}

- (void)applySettings {
    AppSettings *s = [AppSettings sharedSettings];
    [self applyThemeChrome];

    [self releaseFonts];
    CGFloat sz = s.fontSize;
    _fontReg = CTFontCreateWithName((__bridge CFStringRef)s.fontName, sz, NULL);
    if (!_fontReg) {
        _fontReg = CTFontCreateWithName(CFSTR("Courier"), sz, NULL);
    }

    UniChar sample = 'M';
    CGGlyph glyph = 0;
    CTFontGetGlyphsForCharacters(_fontReg, &sample, &glyph, 1);
    CGSize adv = CGSizeZero;
    CTFontGetAdvancesForGlyphs(_fontReg, kCTFontDefaultOrientation, &glyph, &adv, 1);
    CGFloat scale = [[UIScreen mainScreen] scale];
    _cellW = MAX(4.0f, CGCeil(adv.width * scale) / scale);
    _ascent = CTFontGetAscent(_fontReg);
    _descent = CTFontGetDescent(_fontReg);
    CGFloat rawH = _ascent + _descent + CTFontGetLeading(_fontReg) + s.lineSpacing;
    _cellH = MAX(8.0f, CGCeil(rawH * scale) / scale);

    if (_session && !_session.scrollToTopOnExit) {
        [_session setScrollbackMax:(int)s.scrollbackLines];
    }
    [self recalculateGridAndResizePty];
    [self updateExitBanner];
    [self setNeedsDisplay];
}

- (CTFontRef)fontForSlot:(int)slot {
    if (!_fontReg) return NULL;
    switch (slot) {
        case 1:
            if (!_fontBold) {
                CGFloat sz = CTFontGetSize(_fontReg);
                _fontBold = CTFontCreateCopyWithSymbolicTraits(_fontReg, sz, NULL, kCTFontBoldTrait, kCTFontBoldTrait);
                if (!_fontBold) _fontBold = (CTFontRef)CFRetain(_fontReg);
            }
            return _fontBold;
        case 2:
            if (!_fontItalic) {
                CGFloat sz = CTFontGetSize(_fontReg);
                _fontItalic = CTFontCreateCopyWithSymbolicTraits(_fontReg, sz, NULL, kCTFontItalicTrait, kCTFontItalicTrait);
                if (!_fontItalic) _fontItalic = (CTFontRef)CFRetain(_fontReg);
            }
            return _fontItalic;
        case 3:
            if (!_fontBoldItalic) {
                CGFloat sz = CTFontGetSize(_fontReg);
                _fontBoldItalic = CTFontCreateCopyWithSymbolicTraits(_fontReg, sz, NULL,
                                                                     kCTFontBoldTrait | kCTFontItalicTrait,
                                                                     kCTFontBoldTrait | kCTFontItalicTrait);
                if (!_fontBoldItalic) _fontBoldItalic = (CTFontRef)CFRetain([self fontForSlot:1]);
            }
            return _fontBoldItalic;
        default:
            return _fontReg;
    }
}

- (const CGGlyph *)asciiGlyphsForSlot:(int)slot font:(CTFontRef)font {
    if (!_asciiLoaded[slot]) {
        memset(_asciiGlyphs[slot], 0, sizeof(_asciiGlyphs[slot]));
        UniChar chars[95];
        for (int i = 0; i < 95; i++) chars[i] = (UniChar)(0x20 + i);
        CTFontGetGlyphsForCharacters(font, chars, &_asciiGlyphs[slot][0x20], 95);
        _asciiLoaded[slot] = YES;
    }
    return _asciiGlyphs[slot];
}

- (void)estimatedCols:(int *)outCols rows:(int *)outRows {
    if (_cellW <= 0 || _cellH <= 0) {
        if (outCols) *outCols = 80;
        if (outRows) *outRows = 24;
        return;
    }
    CGFloat availW = MAX(1.0f, self.bounds.size.width - _leftPad * 2.0f);
    CGFloat availH = MAX(1.0f, self.bounds.size.height - _topPad * 2.0f);
    if (outCols) *outCols = MAX(10, (int)CGFloor(availW / _cellW));
    if (outRows) *outRows = MAX(4, (int)CGFloor(availH / _cellH));
}

- (void)reloadKeyLayout {
    [_extraKeysBar reloadKeyLayout];
}

- (void)setSession:(TerminalSession *)session {
    _session = session;
    _lastBadgeOffset = -1;
    _lastCurX = -1;
    _lastCurY = -1;
    _lastSbOff = -1;
    [self applyThemeChrome];
    [self resetSelection];
    [self recalculateGridAndResizePty];
    [self updateExitBanner];
    [self updateScrollBadge];
    [self positionSelectionHandles];
    [self setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self layoutExitBanner];
    [self positionScrollBadge];
    [self positionSelectionHandles];
    [self recalculateGridAndResizePty];
}

- (void)layoutExitBanner {
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat bannerH = 38.0f;
    BOOL hideRestart = (_session && _session.directArgv != nil);
    _exitBanner.frame = CGRectMake(0.0f, h - bannerH, w, bannerH);
    _restartBtn.hidden = hideRestart;
    if (hideRestart) {
        _exitLabel.frame = CGRectMake(12.0f, 0.0f, MAX(40.0f, w - 24.0f), bannerH);
    } else {
        NSString *title = [_restartBtn titleForState:UIControlStateNormal] ?: @"";
        CGSize tsz = [title sizeWithFont:_restartBtn.titleLabel.font];
        CGFloat btnW = MAX(76.0f, MIN(w * 0.45f, CGCeil(tsz.width) + 24.0f));
        _restartBtn.frame = CGRectMake(w - btnW - 10.0f, 5.0f, btnW, bannerH - 10.0f);
        _exitLabel.frame = CGRectMake(12.0f, 0.0f, MAX(40.0f, w - btnW - 28.0f), bannerH);
    }
}

- (void)positionScrollBadge {
    if (_scrollBottomBtn.hidden) return;
    CGSize sz = [_scrollBottomBtn sizeThatFits:CGSizeMake(140.0f, 26.0f)];
    CGFloat bw = MAX(52.0f, sz.width);
    CGFloat bh = 24.0f;
    _scrollBottomBtn.frame = CGRectMake(self.bounds.size.width - bw - 8.0f, 8.0f, bw, bh);
}

- (void)updateScrollBadge {
    if (!_session) {
        _scrollBottomBtn.hidden = YES;
        _lastBadgeOffset = 0;
        return;
    }
    vt_term_lock(_session.vt);
    int sbOff = vt_term_scrollback_offset(_session.vt);
    vt_term_unlock(_session.vt);
    if (sbOff == _lastBadgeOffset) return;
    _lastBadgeOffset = sbOff;
    if (sbOff > 0) {
        [_scrollBottomBtn setTitle:[NSString stringWithFormat:@"%d", sbOff] forState:UIControlStateNormal];
        _scrollBottomBtn.hidden = NO;
        [self positionScrollBadge];
        [self bringSubviewToFront:_scrollBottomBtn];
    } else {
        _scrollBottomBtn.hidden = YES;
    }
}

- (void)scrollToBottom {
    if (!_session) return;
    vt_term_lock(_session.vt);
    vt_term_set_scrollback_offset(_session.vt, 0);
    vt_term_unlock(_session.vt);
    [self updateScrollBadge];
    [self positionSelectionHandles];
    [self setNeedsDisplay];
}

- (void)updateExitBanner {
    BOOL show = (_session && _session.hasExited && [AppSettings sharedSettings].exitAction == ExitActionBanner);
    if (show) {
        [self layoutExitBanner];
        if (_session.exitStatus != 0) {
            _exitLabel.text = [NSString stringWithFormat:NSLocalizedString(@"PROC_EXITED_FMT", nil), _session.exitStatus];
        } else {
            _exitLabel.text = NSLocalizedString(@"PROC_COMPLETED", nil);
        }
        _exitBanner.hidden = NO;
        [self bringSubviewToFront:_exitBanner];
    } else {
        _exitBanner.hidden = YES;
    }
}

- (void)restartSessionTapped {
    if (!_session || _session.directArgv != nil) return;
    [_session restart];
    [self resetSelection];
    _lastBadgeOffset = -1;
    [self updateExitBanner];
    [self updateScrollBadge];
    [self positionSelectionHandles];
    [self setNeedsDisplay];
    if (![self isFirstResponder]) {
        [self becomeFirstResponder];
    }
}

- (void)recalculateGridAndResizePty {
    if (!_session || _cellW <= 0 || _cellH <= 0) return;
    if (self.bounds.size.width < 20.0f || self.bounds.size.height < 20.0f) return;
    CGFloat availW = MAX(1.0f, self.bounds.size.width - _leftPad * 2.0f);
    CGFloat availH = MAX(1.0f, self.bounds.size.height - _topPad * 2.0f);
    int cols = MAX(10, (int)CGFloor(availW / _cellW));
    int rows = MAX(4, (int)CGFloor(availH / _cellH));
    int pxW = (int)(cols * _cellW);
    int pxH = (int)(rows * _cellH);
    [_session resizeCols:cols rows:rows pixelWidth:pxW pixelHeight:pxH];
    [self setNeedsDisplay];
}

- (void)invalidateRow:(int)row {
    if (row < 0) return;
    [self setNeedsDisplayInRect:CGRectMake(0.0f, _topPad + row * _cellH - 1.0f,
                                           self.bounds.size.width, _cellH + 2.0f)];
}

- (void)invalidateCellCol:(int)col row:(int)row {
    if (col < 0 || row < 0) return;
    [self setNeedsDisplayInRect:CGRectMake(_leftPad + col * _cellW - 1.0f,
                                           _topPad + row * _cellH - 1.0f,
                                           _cellW + 2.0f, _cellH + 2.0f)];
}

- (void)refreshDisplay {
    [self updateExitBanner];
    [self updateScrollBadge];
    if (!_session) {
        [self setNeedsDisplay];
        return;
    }
    vt_term_t *vt = _session.vt;
    vt_term_lock(vt);
    BOOL fullRedraw = vt_term_all_dirty(vt) || _hasSelection;
    int sbOff = vt_term_scrollback_offset(vt);
    int curX = vt_term_cursor_x(vt);
    int curY = vt_term_cursor_y(vt);
    BOOL curVis = vt_term_cursor_visible(vt) && (sbOff == 0);
    int rows = vt_term_rows(vt);
    BOOL modActive = (_ctrlActive || _altActive);

    if (fullRedraw || sbOff != _lastSbOff || modActive != _lastCtrlOrAlt) {
        vt_term_clear_dirty(vt);
        vt_term_unlock(vt);
        _lastSbOff = sbOff;
        _lastCurX = curX;
        _lastCurY = curY;
        _lastCurVis = curVis;
        _lastCtrlOrAlt = modActive;
        [self setNeedsDisplay];
        return;
    }

    int prevCurX = _lastCurX;
    int prevCurY = _lastCurY;
    BOOL prevCurVis = _lastCurVis;
    int dirtyCount = 0;
    BOOL dirtyRows[256];
    BOOL canTrackRows = (rows <= 256);
    if (canTrackRows) {
        for (int r = 0; r < rows; r++) {
            dirtyRows[r] = vt_term_row_dirty(vt, r);
            if (dirtyRows[r]) dirtyCount++;
        }
    }
    vt_term_clear_dirty(vt);
    vt_term_unlock(vt);

    _lastCurX = curX;
    _lastCurY = curY;
    _lastCurVis = curVis;

    if (!canTrackRows || dirtyCount > rows / 2) {
        [self setNeedsDisplay];
        return;
    }
    for (int r = 0; r < rows; r++) {
        if (dirtyRows[r]) [self invalidateRow:r];
    }
    if (prevCurVis != curVis || prevCurX != curX || prevCurY != curY) {
        if (prevCurY >= 0 && prevCurY < rows && !dirtyRows[prevCurY]) {
            [self invalidateCellCol:prevCurX row:prevCurY];
        }
        if (curY >= 0 && curY < rows && !dirtyRows[curY]) {
            [self invalidateCellCol:curX row:curY];
        }
    }
}

- (void)onBlinkTick:(NSTimer *)timer {
    _blinkTick++;
    BOOL changed = NO;
    BOOL toggleBlink = ((_blinkTick % 2) == 0);
    if (toggleBlink) _blinkOn = !_blinkOn;

    int curX = -1, curY = -1;
    int rows = 0;
    BOOL blinkRows[256];
    BOOL anyBlinkRow = NO;
    AppSettings *s = [AppSettings sharedSettings];
    if (_session) {
        vt_term_t *vt = _session.vt;
        vt_term_lock(vt);
        BOOL vis = vt_term_cursor_visible(vt) && (vt_term_scrollback_offset(vt) == 0);
        BOOL shouldCursorBlink = s.cursorBlink && vt_term_cursor_blink(vt) && vis;
        curX = vt_term_cursor_x(vt);
        curY = vt_term_cursor_y(vt);
        if (toggleBlink) {
            rows = vt_term_rows(vt);
            if (rows > 256) rows = 256;
            for (int r = 0; r < rows; r++) {
                blinkRows[r] = vt_term_row_has_blink(vt, r);
                if (blinkRows[r]) anyBlinkRow = YES;
            }
        }
        vt_term_unlock(vt);
        if (shouldCursorBlink) {
            _cursorPhaseOn = !_cursorPhaseOn;
            changed = YES;
        } else if (!_cursorPhaseOn) {
            _cursorPhaseOn = YES;
            changed = YES;
        }
    }
    if (changed && curX >= 0 && curY >= 0) {
        [self invalidateCellCol:curX row:curY];
    }
    if (anyBlinkRow) {
        for (int r = 0; r < rows; r++) {
            if (blinkRows[r]) [self invalidateRow:r];
        }
    }
}

- (void)triggerVisualBell {
    AppSettings *s = [AppSettings sharedSettings];
    if (s.bellMode == BellModeOff) return;
    if (s.bellMode == BellModeSound) {
        AudioServicesPlaySystemSound(1103);
        return;
    }
    if (s.bellMode == BellModeBadge) {
        [SkeuoHUD showInView:self icon:SkeuoIconBell(36.0f, [UIColor whiteColor]) duration:0.65];
        return;
    }
    TerminalTheme *theme = [TerminalTheme themeAtIndex:[self activeThemeIndex]];
    _bellView.backgroundColor = theme.isDark ? [UIColor whiteColor] : [UIColor blackColor];
    _bellView.alpha = theme.isDark ? 0.22f : 0.16f;
    [UIView animateWithDuration:0.18 animations:^{
        self->_bellView.alpha = 0.0f;
    }];
}

- (BOOL)canBecomeFirstResponder { return YES; }
- (UIView *)inputAccessoryView {
    return [AppSettings sharedSettings].showExtraKeys ? _extraKeysBar : nil;
}
- (UITextAutocapitalizationType)autocapitalizationType { return UITextAutocapitalizationTypeNone; }
- (UITextAutocorrectionType)autocorrectionType { return UITextAutocorrectionTypeNo; }
- (UITextSpellCheckingType)spellCheckingType { return UITextSpellCheckingTypeNo; }
- (UIKeyboardType)keyboardType { return UIKeyboardTypeDefault; }
- (UIKeyboardAppearance)keyboardAppearance {
    TerminalTheme *t = [TerminalTheme themeAtIndex:[self activeThemeIndex]];
    return t.isDark ? UIKeyboardAppearanceAlert : UIKeyboardAppearanceDefault;
}
- (UIReturnKeyType)returnKeyType { return UIReturnKeyDefault; }
- (BOOL)enablesReturnKeyAutomatically { return NO; }

- (BOOL)hasText { return YES; }

- (void)insertText:(NSString *)text {
    if (!_session || [text length] == 0) return;
    _cursorPhaseOn = YES;
    [self resetSelection];

    vt_term_lock(_session.vt);
    vt_term_set_scrollback_offset(_session.vt, 0);
    vt_term_unlock(_session.vt);

    if (_ctrlActive || _altActive) {
        BOOL ctrl = _ctrlActive;
        BOOL alt = _altActive;
        [_extraKeysBar consumeOneShotModifiers];

        unichar ch = [text characterAtIndex:0];
        NSMutableData *out = [NSMutableData data];
        if (alt) {
            uint8_t esc = 0x1B;
            [out appendBytes:&esc length:1];
        }
        if (ctrl && [text length] == 1) {
            uint8_t b = 0;
            if (ch >= 'a' && ch <= 'z') b = (uint8_t)(ch - 'a' + 1);
            else if (ch >= 'A' && ch <= 'Z') b = (uint8_t)(ch - 'A' + 1);
            else if (ch == ' ' || ch == '@' || ch == '2') b = 0x00;
            else if (ch == '[' || ch == '3') b = 0x1B;
            else if (ch == '\\' || ch == '4') b = 0x1C;
            else if (ch == ']' || ch == '5') b = 0x1D;
            else if (ch == '^' || ch == '6' || ch == '~') b = 0x1E;
            else if (ch == '_' || ch == '7' || ch == '/') b = 0x1F;
            else if (ch == '?' || ch == '8') b = 0x7F;
            else b = (uint8_t)(ch & 0x7F);
            [out appendBytes:&b length:1];
        } else {
            NSString *norm = [text stringByReplacingOccurrencesOfString:@"\n" withString:@"\r"];
            NSData *utf = [norm dataUsingEncoding:NSUTF8StringEncoding];
            if (utf) [out appendData:utf];
        }
        [_session writeBytes:(const char *)[out bytes] length:[out length]];
        return;
    }

    NSString *norm = [text stringByReplacingOccurrencesOfString:@"\n" withString:@"\r"];
    [_session writeString:norm];
    [self setNeedsDisplay];
}

- (void)deleteBackward {
    if (!_session) return;
    _cursorPhaseOn = YES;
    unsigned mods = (_altActive ? VT_MOD_ALT : 0) | (_ctrlActive ? VT_MOD_CTRL : 0);
    if (_altActive || _ctrlActive) {
        [_extraKeysBar consumeOneShotModifiers];
    }
    [_session sendKey:VT_KEY_BACKSPACE mods:mods];
}

- (void)setCtrlActive:(BOOL)ctrlActive {
    _ctrlActive = ctrlActive;
    _extraKeysBar.ctrlActive = ctrlActive;
    [self setNeedsDisplay];
    if ([self.delegate respondsToSelector:@selector(terminalViewDidUpdateModifiers:)])
        [self.delegate terminalViewDidUpdateModifiers:self];
}

- (void)setAltActive:(BOOL)altActive {
    _altActive = altActive;
    _extraKeysBar.altActive = altActive;
    [self setNeedsDisplay];
    if ([self.delegate respondsToSelector:@selector(terminalViewDidUpdateModifiers:)])
        [self.delegate terminalViewDidUpdateModifiers:self];
}

- (void)extraKeysBar:(ExtraKeysBar *)bar didPressKey:(vt_key_t)key {
    if (!_session) return;
    _cursorPhaseOn = YES;
    unsigned mods = (_ctrlActive ? VT_MOD_CTRL : 0) | (_altActive ? VT_MOD_ALT : 0);
    if (_ctrlActive || _altActive) {
        [_extraKeysBar consumeOneShotModifiers];
    }
    vt_term_lock(_session.vt);
    vt_term_set_scrollback_offset(_session.vt, 0);
    vt_term_unlock(_session.vt);
    [_session sendKey:key mods:mods];
}

- (void)extraKeysBar:(ExtraKeysBar *)bar didPressText:(NSString *)text {
    if (!_session) return;
    _cursorPhaseOn = YES;
    if (_ctrlActive || _altActive) {
        [_extraKeysBar consumeOneShotModifiers];
    }
    vt_term_lock(_session.vt);
    vt_term_set_scrollback_offset(_session.vt, 0);
    vt_term_unlock(_session.vt);
    [_session writeString:text];
}

- (void)extraKeysBar:(ExtraKeysBar *)bar ctrlChanged:(BOOL)active {
    _ctrlActive = active;
    [self setNeedsDisplay];
}

- (void)extraKeysBar:(ExtraKeysBar *)bar altChanged:(BOOL)active {
    _altActive = active;
    [self setNeedsDisplay];
}

- (void)pointToCell:(CGPoint)pt outCol:(int *)outCol outRow:(int *)outRow {
    int col = (int)CGFloor((pt.x - _leftPad) / _cellW);
    int row = (int)CGFloor((pt.y - _topPad) / _cellH);
    vt_term_lock(_session.vt);
    int cols = vt_term_cols(_session.vt);
    int rows = vt_term_rows(_session.vt);
    vt_term_unlock(_session.vt);
    if (col < 0) col = 0;
    if (col >= cols) col = cols - 1;
    if (row < 0) row = 0;
    if (row >= rows) row = rows - 1;
    if (outCol) *outCol = col;
    if (outRow) *outRow = row;
}

- (void)handleTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    if (![self isFirstResponder]) {
        [self becomeFirstResponder];
    }
    if (_hasSelection) {
        [self resetSelection];
        return;
    }
    if (!_session) return;
    vt_term_lock(_session.vt);
    vt_mouse_mode_t mm = vt_term_mouse_mode(_session.vt);
    int off = vt_term_scrollback_offset(_session.vt);
    uint16_t linkId = 0;
    CGPoint pt = [gr locationInView:self];
    int col = 0, row = 0;
    if (mm == VT_MOUSE_NONE) {
        int cols = vt_term_cols(_session.vt);
        int rows = vt_term_rows(_session.vt);
        BOOL inGrid = (pt.x >= _leftPad && pt.x < _leftPad + cols * _cellW &&
                       pt.y >= _topPad && pt.y < _topPad + rows * _cellH);
        if (inGrid) {
            col = (int)CGFloor((pt.x - _leftPad) / _cellW);
            row = (int)CGFloor((pt.y - _topPad) / _cellH);
            const vt_cell_t *line = vt_term_row(_session.vt, row - off, NULL);
            if (line) {
                linkId = line[col].link_id;
                if (linkId == 0 && col > 0 && (line[col].attrs & VT_ATTR_WIDE_CONT)) {
                    linkId = line[col - 1].link_id;
                }
            }
        }
    }
    vt_term_unlock(_session.vt);
    if (mm != VT_MOUSE_NONE) {
        [self pointToCell:pt outCol:&col outRow:&row];
        [_session sendMouseEvent:VT_MOUSE_PRESS button:0 col:col row:row mods:0];
        [_session sendMouseEvent:VT_MOUSE_RELEASE button:0 col:col row:row mods:0];
    } else if (linkId != 0) {
        NSString *uri = [_session linkURIAtId:linkId];
        [self openLinkURI:uri];
    }
}

- (void)scrollByDeltaY:(CGFloat)dy {
    if (!_session) return;
    _scrollAccum += dy;
    int lines = (int)(_scrollAccum / _cellH);
    if (lines == 0) return;
    _scrollAccum -= lines * _cellH;

    vt_term_lock(_session.vt);
    vt_mouse_mode_t mm = vt_term_mouse_mode(_session.vt);
    BOOL alt = vt_term_alt_screen(_session.vt);
    vt_term_unlock(_session.vt);

    if (alt) {
        if (mm != VT_MOUSE_NONE) {
            vt_mouse_event_t ev = (lines > 0) ? VT_MOUSE_WHEEL_UP : VT_MOUSE_WHEEL_DOWN;
            int count = abs(lines);
            for (int i = 0; i < count; i++) {
                [_session sendMouseEvent:ev button:0 col:0 row:0 mods:0];
            }
            return;
        }
        vt_key_t k = (lines > 0) ? VT_KEY_UP : VT_KEY_DOWN;
        int count = abs(lines);
        for (int i = 0; i < count; i++) {
            [_session sendKey:k mods:0];
        }
        return;
    }

    vt_term_lock(_session.vt);
    int off = vt_term_scrollback_offset(_session.vt);
    vt_term_set_scrollback_offset(_session.vt, off + lines);
    vt_term_unlock(_session.vt);
    [self updateScrollBadge];
    if (_hasSelection && _activeDragHandle == 0) {
        [[UIMenuController sharedMenuController] setMenuVisible:NO animated:NO];
    }
    [self positionSelectionHandles];
    [self setNeedsDisplay];
}

- (void)handlePinch:(UIPinchGestureRecognizer *)gr {
    AppSettings *s = [AppSettings sharedSettings];
    if (!s.pinchToZoom) return;
    if (gr.state == UIGestureRecognizerStateBegan) {
        _pinchStartFontSize = s.fontSize;
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        CGFloat raw = _pinchStartFontSize * gr.scale;
        CGFloat clamped = MAX(7.0f, MIN(28.0f, raw));
        CGFloat snapped = CGFloor(clamped * 2.0f + 0.5f) * 0.5f;
        if (CGFabs(snapped - s.fontSize) >= 0.5f) {
            s.fontSize = snapped;
            [self applySettings];
            [SkeuoHUD showInView:self text:[NSString stringWithFormat:@"%.1f pt", snapped] duration:0.65];
        }
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        [s save];
        if ([self.delegate respondsToSelector:@selector(terminalViewDidChangeFontSize:)]) {
            [self.delegate terminalViewDidChangeFontSize:self];
        }
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)gr {
    if (!_session || _activeDragHandle != 0) return;
    CGPoint pt = [gr locationInView:self];
    vt_term_lock(_session.vt);
    vt_mouse_mode_t mm = vt_term_mouse_mode(_session.vt);
    BOOL alt = vt_term_alt_screen(_session.vt);
    vt_term_unlock(_session.vt);

    if (mm >= VT_MOUSE_BUTTON && alt) {
        int col = 0, row = 0;
        [self pointToCell:pt outCol:&col outRow:&row];
        if (gr.state == UIGestureRecognizerStateBegan) {
            _mouseDragging = YES;
            _lastMouseCol = col; _lastMouseRow = row;
            [_session sendMouseEvent:VT_MOUSE_PRESS button:0 col:col row:row mods:0];
        } else if (gr.state == UIGestureRecognizerStateChanged && _mouseDragging) {
            if (col != _lastMouseCol || row != _lastMouseRow) {
                _lastMouseCol = col; _lastMouseRow = row;
                [_session sendMouseEvent:VT_MOUSE_DRAG button:0 col:col row:row mods:0];
            }
        } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
            _mouseDragging = NO;
            [_session sendMouseEvent:VT_MOUSE_RELEASE button:0 col:col row:row mods:0];
        }
        return;
    }

    if (gr.state == UIGestureRecognizerStateBegan) {
        _scrollAccum = 0;
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [gr translationInView:self];
        [gr setTranslation:CGPointZero inView:self];
        [self scrollByDeltaY:t.y];
    }
}

- (void)handleTwoFingerPan:(UIPanGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateEnded) {
        CGPoint vel = [gr velocityInView:self];
        if (CGFabs(vel.x) > 350.0f && CGFabs(vel.x) > CGFabs(vel.y) * 1.5f) {
            if (vel.x < 0) {
                if ([self.delegate respondsToSelector:@selector(terminalViewRequestNextTab:)])
                    [self.delegate terminalViewRequestNextTab:self];
            } else {
                if ([self.delegate respondsToSelector:@selector(terminalViewRequestPrevTab:)])
                    [self.delegate terminalViewRequestPrevTab:self];
            }
        }
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [gr translationInView:self];
        if (CGFabs(t.y) > CGFabs(t.x)) {
            [gr setTranslation:CGPointZero inView:self];
            [self scrollByDeltaY:t.y];
        }
    }
}

- (void)normalizedSelectionStartRow:(int *)r0 col:(int *)c0 endRow:(int *)r1 col:(int *)c1 {
    int sr = _selStartRow, sc = _selStartCol, er = _selEndRow, ec = _selEndCol;
    if (sr > er || (sr == er && sc > ec)) {
        int tr = sr, tc = sc; sr = er; sc = ec; er = tr; ec = tc;
    }
    if (r0) *r0 = sr;
    if (c0) *c0 = sc;
    if (r1) *r1 = er;
    if (c1) *c1 = ec;
}

- (void)positionSelectionHandles {
    if (!_hasSelection || !_session || _cellW <= 0 || _cellH <= 0) {
        _startHandle.hidden = YES;
        _endHandle.hidden = YES;
        return;
    }
    vt_term_lock(_session.vt);
    int off = vt_term_scrollback_offset(_session.vt);
    int rows = vt_term_rows(_session.vt);
    vt_term_unlock(_session.vt);

    int r0, c0, r1, c1;
    [self normalizedSelectionStartRow:&r0 col:&c0 endRow:&r1 col:&c1];

    CGFloat handleW = 44.0f;
    CGFloat knobPad = 16.0f;
    CGFloat tailPad = 8.0f;
    CGFloat handleH = _cellH + knobPad + tailPad;

    int visStart = r0 + off;
    if (visStart >= 0 && visStart < rows) {
        CGFloat stemX = _leftPad + c0 * _cellW;
        CGFloat stemY = _topPad + visStart * _cellH;
        _startHandle.frame = CGRectMake(stemX - handleW * 0.5f, stemY - knobPad, handleW, handleH);
        _startHandle.stemTop = knobPad;
        _startHandle.stemHeight = _cellH;
        _startHandle.hidden = NO;
        [_startHandle setNeedsDisplay];
        [self bringSubviewToFront:_startHandle];
    } else {
        _startHandle.hidden = YES;
    }

    int visEnd = r1 + off;
    if (visEnd >= 0 && visEnd < rows) {
        CGFloat stemX = _leftPad + (c1 + 1) * _cellW;
        CGFloat stemY = _topPad + visEnd * _cellH;
        _endHandle.frame = CGRectMake(stemX - handleW * 0.5f, stemY - tailPad, handleW, handleH);
        _endHandle.stemTop = tailPad;
        _endHandle.stemHeight = _cellH;
        _endHandle.hidden = NO;
        [_endHandle setNeedsDisplay];
        [self bringSubviewToFront:_endHandle];
    } else {
        _endHandle.hidden = YES;
    }
}

- (void)showMenuAtRect:(CGRect)targetRect {
    NSMutableArray *items = [NSMutableArray array];
    if (_hasSelection && _detectedURL) {
        [items addObject:[[UIMenuItem alloc] initWithTitle:NSLocalizedString(@"MENU_OPEN_LINK", nil) action:@selector(openURLAction:)]];
    }
    if (_hasSelection) {
        [items addObject:[[UIMenuItem alloc] initWithTitle:NSLocalizedString(@"MENU_COPY", nil) action:@selector(copyAction:)]];
    }
    [items addObject:[[UIMenuItem alloc] initWithTitle:NSLocalizedString(@"MENU_PASTE", nil) action:@selector(pasteAction:)]];
    if (_hasSelection && _detectedManName) {
        [items addObject:[[UIMenuItem alloc] initWithTitle:NSLocalizedString(@"MENU_OPEN_MAN", nil) action:@selector(openManPageAction:)]];
    }
    if (_hasSelection && _session) {
        int r0, c0, r1, c1, outS = 0, outE = 0;
        [self normalizedSelectionStartRow:&r0 col:&c0 endRow:&r1 col:&c1];
        vt_term_lock(_session.vt);
        BOOL hasRange = vt_term_command_output_range(_session.vt, r0, &outS, &outE);
        vt_term_unlock(_session.vt);
        if (hasRange && (r0 != outS || r1 != outE)) {
            [items addObject:[[UIMenuItem alloc] initWithTitle:NSLocalizedString(@"MENU_SELECT_OUTPUT", nil) action:@selector(selectCommandOutputAction:)]];
        }
    }

    UIMenuController *menu = [UIMenuController sharedMenuController];
    menu.menuItems = items;
    [menu setTargetRect:targetRect inView:self];
    [menu setMenuVisible:YES animated:YES];
}

- (void)showSelectionMenu {
    if (!_hasSelection || !_session) return;
    vt_term_lock(_session.vt);
    int off = vt_term_scrollback_offset(_session.vt);
    int rows = vt_term_rows(_session.vt);
    vt_term_unlock(_session.vt);

    int r0, c0, r1, c1;
    [self normalizedSelectionStartRow:&r0 col:&c0 endRow:&r1 col:&c1];

    int vr0 = MAX(0, MIN(rows - 1, r0 + off));
    int vr1 = MAX(0, MIN(rows - 1, r1 + off));
    CGFloat x0 = (r0 + off == vr0) ? (_leftPad + c0 * _cellW) : _leftPad;
    CGFloat x1 = (r1 + off == vr1 && vr0 == vr1) ? (_leftPad + (c1 + 1) * _cellW) : (self.bounds.size.width - _leftPad);
    CGFloat y0 = _topPad + vr0 * _cellH;
    CGFloat y1 = _topPad + (vr1 + 1) * _cellH;
    CGRect target = CGRectMake(x0, y0, MAX(16.0f, x1 - x0), MAX(_cellH, y1 - y0));
    [self showMenuAtRect:target];
}

static BOOL ParseManTopic(NSString *raw, NSString **outSec, NSString **outName) {
    if (!raw) return NO;
    NSString *s = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([s length] == 0 || [s length] > 64) return NO;
    if ([s rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location != NSNotFound) return NO;

    NSCharacterSet *trim = [NSCharacterSet characterSetWithCharactersInString:@".,:;!?\"'`<>[]{}*"];
    s = [s stringByTrimmingCharactersInSet:trim];
    if ([s hasPrefix:@"("] && [s hasSuffix:@")"] && [s length] > 2) {
        s = [s substringWithRange:NSMakeRange(1, [s length] - 2)];
    }
    if ([s length] == 0 || [s hasPrefix:@"-"]) return NO;

    NSString *sec = nil;
    NSString *name = nil;
    NSRange openP = [s rangeOfString:@"("];
    if (openP.location != NSNotFound && [s hasSuffix:@")"] && openP.location > 0) {
        NSString *candName = [s substringToIndex:openP.location];
        NSString *candSec = [s substringWithRange:NSMakeRange(openP.location + 1, [s length] - openP.location - 2)];
        if ([candSec length] > 0 && [candSec length] <= 8) {
            name = candName;
            sec = candSec;
        }
    } else {
        NSArray *parts = [s componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSMutableArray *nonEmpty = [NSMutableArray array];
        for (NSString *p in parts) {
            if ([p length] > 0) [nonEmpty addObject:p];
        }
        if ([nonEmpty count] == 2 && [[nonEmpty objectAtIndex:0] length] <= 8 &&
            isdigit([[nonEmpty objectAtIndex:0] characterAtIndex:0])) {
            sec = [nonEmpty objectAtIndex:0];
            name = [nonEmpty objectAtIndex:1];
        } else if ([nonEmpty count] == 1) {
            name = [nonEmpty objectAtIndex:0];
        } else {
            return NO;
        }
    }

    if (!name || [name length] == 0 || [name hasPrefix:@"-"]) return NO;
    NSCharacterSet *validName = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.:+"];
    if ([[name stringByTrimmingCharactersInSet:validName] length] != 0) return NO;

    if (sec) {
        NSCharacterSet *validSec = [NSCharacterSet characterSetWithCharactersInString:
            @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"];
        if ([sec length] == 0 || [[sec stringByTrimmingCharactersInSet:validSec] length] != 0) return NO;
    }

    if (outSec) *outSec = sec;
    if (outName) *outName = name;
    return YES;
}

- (void)updateDetectedURL {
    if (!_hasSelection || !_session) {
        _detectedURL = nil;
        _detectedManName = nil;
        _detectedManSection = nil;
        return;
    }
    int r0, c0, r1, c1;
    [self normalizedSelectionStartRow:&r0 col:&c0 endRow:&r1 col:&c1];

    NSString *selText = [_session extractPlainTextFromRow:r0 col:c0 toRow:r1 col:c1];
    NSString *manSec = nil;
    NSString *manName = nil;
    if (ParseManTopic(selText, &manSec, &manName)) {
        _detectedManName = manName;
        _detectedManSection = manSec;
    } else {
        _detectedManName = nil;
        _detectedManSection = nil;
    }

    uint16_t foundLinkId = 0;
    vt_term_lock(_session.vt);
    int cols = vt_term_cols(_session.vt);
    for (int r = r0; r <= r1 && foundLinkId == 0; r++) {
        const vt_cell_t *line = vt_term_row(_session.vt, r, NULL);
        if (!line) continue;
        int sc = (r == r0) ? MAX(0, c0) : 0;
        int ec = (r == r1) ? MIN(cols - 1, c1) : (cols - 1);
        for (int c = sc; c <= ec; c++) {
            if (line[c].link_id != 0) {
                foundLinkId = line[c].link_id;
                break;
            }
        }
    }
    vt_term_unlock(_session.vt);

    if (foundLinkId != 0) {
        NSString *uri = [_session linkURIAtId:foundLinkId];
        if (uri && ([uri hasPrefix:@"https://"] || [uri hasPrefix:@"http://"] || [uri hasPrefix:@"file://"])) {
            _detectedURL = uri;
            return;
        }
    }
    _detectedURL = DetectURLInText(selText);
}

- (void)openLinkURI:(NSString *)uri {
    if (!uri || [uri length] == 0) return;
    NSURL *url = [NSURL URLWithString:uri];
    if (!url) {
        NSString *enc = [uri stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
        if (enc) url = [NSURL URLWithString:enc];
    }
    if (!url) return;
    NSString *scheme = [[url scheme] lowercaseString];
    if ([scheme isEqualToString:@"file"]) {
        if ([self.delegate respondsToSelector:@selector(terminalView:openFileURL:)]) {
            [self.delegate terminalView:self openFileURL:url];
        }
    } else if ([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]) {
        [[UIApplication sharedApplication] openURL:url];
    }
}

- (BOOL)selectWordAtPoint:(CGPoint)pt {
    if (!_session) return NO;
    int col = 0, row = 0;
    [self pointToCell:pt outCol:&col outRow:&row];

    vt_term_lock(_session.vt);
    int off = vt_term_scrollback_offset(_session.vt);
    int absRow = row - off;
    const vt_cell_t *line = vt_term_row(_session.vt, absRow, NULL);
    int cols = vt_term_cols(_session.vt);
    if (!line || line[col].cp <= ' ') {
        vt_term_unlock(_session.vt);
        return NO;
    }
    int sCol = col, eCol = col;
    while (sCol > 0 && line[sCol - 1].cp > ' ') sCol--;
    while (eCol + 1 < cols && line[eCol + 1].cp > ' ') eCol++;
    vt_term_unlock(_session.vt);

    _hasSelection = YES;
    _selStartRow = absRow; _selStartCol = sCol;
    _selEndRow = absRow; _selEndCol = eCol;
    [self updateDetectedURL];
    [self positionSelectionHandles];
    [self setNeedsDisplay];
    [self showSelectionMenu];
    return YES;
}

- (void)selectLogicalLineAtPoint:(CGPoint)pt {
    if (!_session) return;
    int col = 0, row = 0;
    [self pointToCell:pt outCol:&col outRow:&row];

    vt_term_lock(_session.vt);
    int off = vt_term_scrollback_offset(_session.vt);
    int sb = vt_term_scrollback_count(_session.vt);
    int rows = vt_term_rows(_session.vt);
    int cols = vt_term_cols(_session.vt);
    int absRow = row - off;

    int startRow = absRow;
    while (startRow > -sb) {
        bool prevWrapped = false;
        if (!vt_term_row(_session.vt, startRow - 1, &prevWrapped) || !prevWrapped) break;
        startRow--;
    }
    int endRow = absRow;
    while (endRow + 1 < rows) {
        bool curWrapped = false;
        if (!vt_term_row(_session.vt, endRow, &curWrapped) || !curWrapped) break;
        endRow++;
    }
    int endCol = cols - 1;
    const vt_cell_t *lastLine = vt_term_row(_session.vt, endRow, NULL);
    if (lastLine) {
        while (endCol > 0 && (lastLine[endCol].cp == 0 || lastLine[endCol].cp == ' ')) endCol--;
    }
    vt_term_unlock(_session.vt);

    _hasSelection = YES;
    _selStartRow = startRow; _selStartCol = 0;
    _selEndRow = endRow; _selEndCol = endCol;
    [self updateDetectedURL];
    [self positionSelectionHandles];
    [self setNeedsDisplay];
    [self showSelectionMenu];
}

- (void)stopSelectionAutoScroll {
    [_selScrollTimer invalidate];
    _selScrollTimer = nil;
}

- (void)applyHandleDragPoint:(CGPoint)loc {
    if (!_session || _activeDragHandle == 0) return;

    CGFloat adjX = (_activeDragHandle == 1) ? (loc.x + _cellW * 0.25f) : (loc.x - _cellW * 0.25f);
    int col = 0, row = 0;
    [self pointToCell:CGPointMake(adjX, loc.y) outCol:&col outRow:&row];

    vt_term_lock(_session.vt);
    int off = vt_term_scrollback_offset(_session.vt);
    vt_term_unlock(_session.vt);
    int absRow = row - off;

    if (_activeDragHandle == 1) {
        _selStartRow = absRow;
        _selStartCol = col;
        if (_selStartRow > _selEndRow || (_selStartRow == _selEndRow && _selStartCol > _selEndCol)) {
            int tr = _selStartRow, tc = _selStartCol;
            _selStartRow = _selEndRow; _selStartCol = _selEndCol;
            _selEndRow = tr; _selEndCol = tc;
            _activeDragHandle = 2;
        }
    } else {
        _selEndRow = absRow;
        _selEndCol = col;
        if (_selEndRow < _selStartRow || (_selEndRow == _selStartRow && _selEndCol < _selStartCol)) {
            int tr = _selStartRow, tc = _selStartCol;
            _selStartRow = _selEndRow; _selStartCol = _selEndCol;
            _selEndRow = tr; _selEndCol = tc;
            _activeDragHandle = 1;
        }
    }
    [self positionSelectionHandles];
    [self setNeedsDisplay];
}

- (void)onSelectionAutoScroll:(NSTimer *)timer {
    if (_activeDragHandle == 0 || !_session) {
        [self stopSelectionAutoScroll];
        return;
    }
    int delta = 0;
    if (_lastDragPoint.y < _topPad + 8.0f) delta = 1;
    else if (_lastDragPoint.y > self.bounds.size.height - 8.0f) delta = -1;
    if (delta == 0) {
        [self stopSelectionAutoScroll];
        return;
    }
    vt_term_lock(_session.vt);
    BOOL alt = vt_term_alt_screen(_session.vt);
    if (!alt) {
        int off = vt_term_scrollback_offset(_session.vt);
        vt_term_set_scrollback_offset(_session.vt, off + delta);
    }
    vt_term_unlock(_session.vt);
    [self updateScrollBadge];
    [self applyHandleDragPoint:_lastDragPoint];
}

- (void)handleSelectionDrag:(UIPanGestureRecognizer *)gr handle:(int)handleId {
    if (!_hasSelection || !_session) return;
    CGPoint loc = [gr locationInView:self];
    _lastDragPoint = loc;

    if (gr.state == UIGestureRecognizerStateBegan) {
        _activeDragHandle = handleId;
        [[UIMenuController sharedMenuController] setMenuVisible:NO animated:NO];
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        [self applyHandleDragPoint:loc];
        BOOL nearEdge = (loc.y < _topPad + 8.0f || loc.y > self.bounds.size.height - 8.0f);
        if (nearEdge && !_selScrollTimer) {
            _selScrollTimer = [NSTimer scheduledTimerWithTimeInterval:0.06
                                                               target:self
                                                             selector:@selector(onSelectionAutoScroll:)
                                                             userInfo:nil
                                                              repeats:YES];
        } else if (!nearEdge && _selScrollTimer) {
            [self stopSelectionAutoScroll];
        }
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        [self stopSelectionAutoScroll];
        _activeDragHandle = 0;
        [self updateDetectedURL];
        [self positionSelectionHandles];
        [self showSelectionMenu];
    }
}

- (void)handleStartSelectionDrag:(UIPanGestureRecognizer *)gr {
    [self handleSelectionDrag:gr handle:1];
}

- (void)handleEndSelectionDrag:(UIPanGestureRecognizer *)gr {
    [self handleSelectionDrag:gr handle:2];
}

- (void)handleDoubleTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded || !_session) return;
    if (![self isFirstResponder]) [self becomeFirstResponder];
    [self selectWordAtPoint:[gr locationInView:self]];
}

- (void)handleTripleTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded || !_session) return;
    if (![self isFirstResponder]) [self becomeFirstResponder];
    [self selectLogicalLineAtPoint:[gr locationInView:self]];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan || !_session) return;
    if (![self isFirstResponder]) [self becomeFirstResponder];

    CGPoint pt = [gr locationInView:self];
    if (![self selectWordAtPoint:pt]) {
        [self resetSelection];
        [self showMenuAtRect:CGRectMake(pt.x - 10.0f, pt.y - 10.0f, 20.0f, 20.0f)];
    }
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (action == @selector(openURLAction:)) return (_hasSelection && _detectedURL != nil);
    if (action == @selector(openManPageAction:)) return (_hasSelection && _detectedManName != nil);
    if (action == @selector(selectCommandOutputAction:)) return (_hasSelection && _session != nil);
    if (action == @selector(copyAction:)) return _hasSelection;
    if (action == @selector(pasteAction:)) return YES;
    return NO;
}

- (void)openURLAction:(id)sender {
    if (_detectedURL) {
        [self openLinkURI:_detectedURL];
    }
    [self resetSelection];
}

- (void)openManPageAction:(id)sender {
    NSString *name = _detectedManName;
    NSString *sec = _detectedManSection;
    [self resetSelection];
    if (name && [self.delegate respondsToSelector:@selector(terminalView:openManPage:section:)]) {
        [self.delegate terminalView:self openManPage:name section:sec];
    }
}

- (void)selectCommandOutputAction:(id)sender {
    if (!_hasSelection || !_session) return;
    int r0, c0, r1, c1, outS = 0, outE = 0;
    [self normalizedSelectionStartRow:&r0 col:&c0 endRow:&r1 col:&c1];
    vt_term_lock(_session.vt);
    int cols = vt_term_cols(_session.vt);
    BOOL ok = vt_term_command_output_range(_session.vt, r0, &outS, &outE);
    vt_term_unlock(_session.vt);
    if (!ok) return;
    _selStartRow = outS;
    _selStartCol = 0;
    _selEndRow = outE;
    _selEndCol = MAX(0, cols - 1);
    _hasSelection = YES;
    [self updateDetectedURL];
    [self positionSelectionHandles];
    [self setNeedsDisplay];
    [self showSelectionMenu];
}

- (void)copyAction:(id)sender {
    if (_session && _hasSelection) {
        int r0, c0, r1, c1;
        [self normalizedSelectionStartRow:&r0 col:&c0 endRow:&r1 col:&c1];
        NSString *s = [_session extractPlainTextFromRow:r0 col:c0 toRow:r1 col:c1];
        if ([s length]) [[UIPasteboard generalPasteboard] setString:s];
    }
    [self resetSelection];
}

- (void)pasteAction:(id)sender {
    NSString *s = [[UIPasteboard generalPasteboard] string];
    if (_session && [s length]) {
        vt_term_lock(_session.vt);
        vt_term_set_scrollback_offset(_session.vt, 0);
        vt_term_unlock(_session.vt);
        [_session sendPasteString:s];
    }
    [self resetSelection];
}

- (void)resetSelection {
    [self stopSelectionAutoScroll];
    _activeDragHandle = 0;
    _detectedURL = nil;
    _detectedManName = nil;
    _detectedManSection = nil;
    _startHandle.hidden = YES;
    _endHandle.hidden = YES;
    [[UIMenuController sharedMenuController] setMenuVisible:NO animated:NO];
    if (_hasSelection) {
        _hasSelection = NO;
        [self setNeedsDisplay];
    }
}

- (BOOL)isSelectedRow:(int)absRow col:(int)col {
    if (!_hasSelection) return NO;
    int r0, c0, r1, c1;
    [self normalizedSelectionStartRow:&r0 col:&c0 endRow:&r1 col:&c1];
    if (absRow < r0 || absRow > r1) return NO;
    if (r0 == r1) return (col >= c0 && col <= c1);
    if (absRow == r0) return (col >= c0);
    if (absRow == r1) return (col <= c1);
    return YES;
}

- (void)drawFallbackGlyph:(uint32_t)cp
                     comb:(const uint32_t[2])comb
                     font:(CTFontRef)baseFont
                    color:(CGColorRef)color
                       at:(CGPoint)baselinePt
                  context:(CGContextRef)ctx {
    UniChar chars[6];
    CFIndex len = 0;
    if (cp <= 0xFFFF) {
        chars[len++] = (UniChar)cp;
    } else {
        uint32_t v = cp - 0x10000;
        chars[len++] = (UniChar)(0xD800 + (v >> 10));
        chars[len++] = (UniChar)(0xDC00 + (v & 0x3FF));
    }
    for (int k = 0; k < 2 && comb[k] != 0; k++) {
        uint32_t cc = comb[k];
        if (cc <= 0xFFFF) {
            chars[len++] = (UniChar)cc;
        } else {
            uint32_t v = cc - 0x10000;
            chars[len++] = (UniChar)(0xD800 + (v >> 10));
            chars[len++] = (UniChar)(0xDC00 + (v & 0x3FF));
        }
    }

    CFStringRef str = CFStringCreateWithCharactersNoCopy(kCFAllocatorDefault, chars, len, kCFAllocatorNull);
    if (!str) return;
    CTFontRef drawFont = CTFontCreateForString(baseFont, str, CFRangeMake(0, len));
    if (!drawFont) drawFont = (CTFontRef)CFRetain(baseFont);

    NSDictionary *attrs = @{
        (__bridge NSString *)kCTFontAttributeName: (__bridge id)drawFont,
        (__bridge NSString *)kCTForegroundColorAttributeName: (__bridge id)color,
    };
    CFAttributedStringRef astr = CFAttributedStringCreate(kCFAllocatorDefault, str, (__bridge CFDictionaryRef)attrs);
    if (astr) {
        CTLineRef line = CTLineCreateWithAttributedString(astr);
        if (line) {
            CGContextSetTextPosition(ctx, baselinePt.x, baselinePt.y);
            CTLineDraw(line, ctx);
            CFRelease(line);
        }
        CFRelease(astr);
    }
    CFRelease(drawFont);
    CFRelease(str);
}

static inline void FlushGlyphRun(CGContextRef ctx, CTFontRef font, CGColorRef *color, CGFloat baselineY,
                                 const CGGlyph *glyphs, const CGPoint *positions, int *count) {
    if (*count > 0 && font && *color) {
        CGContextSetFillColorWithColor(ctx, *color);
        /* CTFontDrawGlyphs multiplies positions by textMatrix (scale 1,-1), so pass baselineY via textPosition. */
        CGContextSetTextPosition(ctx, 0.0f, baselineY);
        CTFontDrawGlyphs(font, glyphs, positions, (size_t)*count, ctx);
    }
    if (*color) {
        CGColorRelease(*color);
        *color = NULL;
    }
    *count = 0;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    AppSettings *s = [AppSettings sharedSettings];
    NSInteger themeIdx = [self activeThemeIndex];
    TerminalTheme *theme = [TerminalTheme themeAtIndex:themeIdx];
    CGFloat scale = self.contentScaleFactor;

    [self ensureColorCacheForTheme:theme themeIndex:themeIdx session:_session];

    if (!_session) {
        CGContextSetFillColorWithColor(ctx, _bgCG);
        CGContextFillRect(ctx, rect);
        return;
    }

    vt_term_t *vt = _session.vt;
    vt_term_lock(vt);

    BOOL revScreen = vt_term_reverse_video(vt);
    CGColorRef defBgCG = revScreen ? _fgCG : _bgCG;
    CGContextSetFillColorWithColor(ctx, defBgCG);
    CGContextFillRect(ctx, rect);

    int cols = vt_term_cols(vt);
    int rows = vt_term_rows(vt);
    int sbOff = vt_term_scrollback_offset(vt);
    int curX = vt_term_cursor_x(vt);
    int curY = vt_term_cursor_y(vt);
    BOOL curVis = vt_term_cursor_visible(vt) && (sbOff == 0);
    vt_cursor_style_t curStyle = vt_term_has_cursor_style(vt)
        ? vt_term_cursor_style(vt)
        : (vt_cursor_style_t)s.cursorStyle;
    CGColorRef curCG = (_ctrlActive || _altActive) ? _modCursorCG : _cursorCG;
    CGColorRef curTextCG = theme.cursorText.CGColor;
    CGColorRef selCG = theme.selection.CGColor;
    BOOL boldIsBright = s.boldIsBright;
    BOOL blinkOn = _blinkOn;
    CGFloat px = 1.0f / scale;
    CGFloat linePadTop = s.lineSpacing * 0.5f;
    CGFloat ulOffset = MAX(1.0f, _descent * 0.45f);
    CGFloat rectMaxY = CGRectGetMaxY(rect);

    int firstRow = MAX(0, (int)CGFloor((rect.origin.y - _topPad) / _cellH));
    int lastRow = MIN(rows - 1, (int)CGFloor((rectMaxY - _topPad) / _cellH));
    CGColorRef promptTickCG = (_leftPad >= 2.0f) ? [self dimColorFrom:_fgCG] : NULL;

    for (int r = firstRow; r <= lastRow; r++) {
        CGFloat y = _topPad + r * _cellH;
        int absRow = r - sbOff;
        const vt_cell_t *line = vt_term_row(vt, absRow, NULL);
        if (!line) continue;

        if (promptTickCG && (vt_term_row_mark(vt, absRow) & VT_MARK_PROMPT)) {
            CGContextSetFillColorWithColor(ctx, promptTickCG);
            CGContextFillRect(ctx, CGRectMake(0.0f, y + linePadTop + 2.0f, 2.0f, MAX(4.0f, _cellH - linePadTop - 4.0f)));
        }

        CGColorRef runBg = NULL;
        CGFloat runX = 0.0f, runW = 0.0f;
        BOOL hasSelRun = NO;
        CGFloat selX = 0.0f, selW = 0.0f;

        for (int c = 0; c < cols; ) {
            const vt_cell_t *cell = &line[c];
            int span = (cell->attrs & VT_ATTR_WIDE) ? 2 : 1;
            CGFloat x = _leftPad + c * _cellW;
            CGFloat cw = _cellW * span;
            BOOL inv = ((cell->attrs & VT_ATTR_INVERSE) != 0) ^ revScreen;
            uint32_t bgCode = inv ? cell->fg : cell->bg;
            BOOL isDefaultBg = (VT_COLOR_KIND(bgCode) == VT_COLOR_DEFAULT) && !inv;

            if (!isDefaultBg) {
                CGColorRef bgCG = [self cgColorForVTCode:bgCode isFg:inv];
                if (runBg == bgCG && CGFabs((runX + runW) - x) < 0.01f) {
                    runW += cw;
                } else {
                    if (runBg) {
                        CGContextSetFillColorWithColor(ctx, runBg);
                        CGContextFillRect(ctx, CGRectMake(runX, y, runW, _cellH));
                        CGColorRelease(runBg);
                    }
                    runBg = CGColorRetain(bgCG);
                    runX = x;
                    runW = cw;
                }
            } else if (runBg) {
                CGContextSetFillColorWithColor(ctx, runBg);
                CGContextFillRect(ctx, CGRectMake(runX, y, runW, _cellH));
                CGColorRelease(runBg);
                runBg = NULL;
            }

            if (_hasSelection && [self isSelectedRow:absRow col:c]) {
                if (hasSelRun && CGFabs((selX + selW) - x) < 0.01f) {
                    selW += cw;
                } else {
                    if (hasSelRun) {
                        CGContextSetFillColorWithColor(ctx, selCG);
                        CGContextFillRect(ctx, CGRectMake(selX, y, selW, _cellH));
                    }
                    hasSelRun = YES;
                    selX = x;
                    selW = cw;
                }
            } else if (hasSelRun) {
                CGContextSetFillColorWithColor(ctx, selCG);
                CGContextFillRect(ctx, CGRectMake(selX, y, selW, _cellH));
                hasSelRun = NO;
            }
            c += span;
        }
        if (runBg) {
            CGContextSetFillColorWithColor(ctx, runBg);
            CGContextFillRect(ctx, CGRectMake(runX, y, runW, _cellH));
            CGColorRelease(runBg);
        }
        if (hasSelRun) {
            CGContextSetFillColorWithColor(ctx, selCG);
            CGContextFillRect(ctx, CGRectMake(selX, y, selW, _cellH));
        }
    }

    if (curVis && _cursorPhaseOn && curY >= firstRow && curY <= lastRow && curX >= 0 && curX < cols) {
        CGFloat cx = _leftPad + curX * _cellW;
        CGFloat cy = _topPad + curY * _cellH;
        CGContextSetFillColorWithColor(ctx, curCG);
        if (curStyle == VT_CURSOR_BLOCK) {
            CGContextFillRect(ctx, CGRectMake(cx, cy, _cellW, _cellH));
        } else if (curStyle == VT_CURSOR_UNDERLINE) {
            CGFloat th = MAX(2.0f / scale, 2.0f);
            CGContextFillRect(ctx, CGRectMake(cx, cy + _cellH - th, _cellW, th));
        } else {
            CGFloat tw = MAX(2.0f / scale, 2.0f);
            CGContextFillRect(ctx, CGRectMake(cx, cy, tw, _cellH));
        }
    }

    CGContextSaveGState(ctx);
    CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(1.0f, -1.0f));

    CGGlyph runGlyphs[256];
    CGPoint runPos[256];

    for (int r = firstRow; r <= lastRow; r++) {
        CGFloat y = _topPad + r * _cellH;
        int absRow = r - sbOff;
        const vt_cell_t *line = vt_term_row(vt, absRow, NULL);
        if (!line) continue;

        CGFloat baselineY = y + _ascent + linePadTop;
        int runLen = 0;
        CTFontRef runFont = NULL;
        CGColorRef runColor = NULL;

        for (int c = 0; c < cols; ) {
            const vt_cell_t *cell = &line[c];
            uint16_t attrs = cell->attrs;
            if (attrs & VT_ATTR_WIDE_CONT) { c++; continue; }
            int span = (attrs & VT_ATTR_WIDE) ? 2 : 1;
            uint32_t cp = cell->cp;

            BOOL isLink = (cell->link_id != 0);
            BOOL needsFg = (cp > ' ' && !(attrs & VT_ATTR_INVISIBLE) && !((attrs & VT_ATTR_BLINK) && !blinkOn)) ||
                           (attrs & (VT_ATTR_UNDERLINE_MASK | VT_ATTR_STRIKE)) || isLink;
            if (!needsFg) {
                c += span;
                continue;
            }

            BOOL isBlockCursor = (curVis && _cursorPhaseOn && curStyle == VT_CURSOR_BLOCK && r == curY && c == curX);
            BOOL inv = ((attrs & VT_ATTR_INVERSE) != 0) ^ revScreen;
            uint32_t fgCode = inv ? cell->bg : cell->fg;
            if ((attrs & VT_ATTR_BOLD) && boldIsBright && VT_COLOR_KIND(fgCode) == VT_COLOR_INDEXED) {
                uint8_t idx = VT_COLOR_INDEX(fgCode);
                if (idx < 8) fgCode = VT_COLOR_MAKE_INDEX(idx + 8);
            }
            CGColorRef fgCG = isBlockCursor ? curTextCG : [self cgColorForVTCode:fgCode isFg:!inv];
            if ((attrs & VT_ATTR_DIM) && !isBlockCursor) {
                fgCG = [self dimColorFrom:fgCG];
            }

            CGFloat x = _leftPad + c * _cellW;

            if (cp > ' ' && !(attrs & VT_ATTR_INVISIBLE) && !((attrs & VT_ATTR_BLINK) && !blinkOn)) {
                if (cp >= 0x2500 && cp <= 0x259F) {
                    FlushGlyphRun(ctx, runFont, &runColor, baselineY, runGlyphs, runPos, &runLen);
                    CGRect cellRect = CGRectMake(x, y, _cellW * span, _cellH);
                    if (!DrawBoxOrBlockGlyph(ctx, cp, cellRect, fgCG, scale)) {
                        int slot = ((attrs & VT_ATTR_BOLD) ? 1 : 0) | ((attrs & VT_ATTR_ITALIC) ? 2 : 0);
                        [self drawFallbackGlyph:cp comb:cell->comb font:[self fontForSlot:slot]
                                          color:fgCG at:CGPointMake(x, baselineY) context:ctx];
                    }
                } else {
                    int slot = ((attrs & VT_ATTR_BOLD) ? 1 : 0) | ((attrs & VT_ATTR_ITALIC) ? 2 : 0);
                    CTFontRef font = [self fontForSlot:slot];
                    BOOL hasComb = (cell->comb[0] != 0);
                    CGGlyph g = 0;
                    if (!hasComb) {
                        if (cp < 0x7F) {
                            g = [self asciiGlyphsForSlot:slot font:font][cp];
                        } else if (cp <= 0xFFFF) {
                            UniChar uc = (UniChar)cp;
                            CTFontGetGlyphsForCharacters(font, &uc, &g, 1);
                        }
                    }
                    if (g != 0) {
                        if (runLen > 0 && (runFont != font || runColor != fgCG || runLen >= 256)) {
                            FlushGlyphRun(ctx, runFont, &runColor, baselineY, runGlyphs, runPos, &runLen);
                        }
                        runFont = font;
                        if (!runColor) runColor = CGColorRetain(fgCG);
                        runGlyphs[runLen] = g;
                        runPos[runLen] = CGPointMake(x, 0.0f);
                        runLen++;
                    } else {
                        FlushGlyphRun(ctx, runFont, &runColor, baselineY, runGlyphs, runPos, &runLen);
                        [self drawFallbackGlyph:cp comb:cell->comb font:font color:fgCG
                                             at:CGPointMake(x, baselineY) context:ctx];
                    }
                }
            }

            if ((attrs & (VT_ATTR_UNDERLINE_MASK | VT_ATTR_STRIKE)) || isLink) {
                FlushGlyphRun(ctx, runFont, &runColor, baselineY, runGlyphs, runPos, &runLen);
                CGColorRef fgRetained = CGColorRetain(fgCG);
                CGFloat cw = _cellW * span;
                BOOL drawCurl = (attrs & VT_ATTR_UNDERLINE_CURL) || (isLink && !(attrs & VT_ATTR_UNDERLINE_MASK));
                if ((attrs & VT_ATTR_UNDERLINE_MASK) || drawCurl) {
                    CGColorRef ulCG = (cell->ul_color != VT_COLOR_DEFAULT)
                        ? [self cgColorForVTCode:cell->ul_color isFg:YES]
                        : (drawCurl && isLink && !(attrs & VT_ATTR_UNDERLINE_MASK)) ? _linkCG : fgRetained;
                    CGContextSetFillColorWithColor(ctx, ulCG);
                    CGContextSetStrokeColorWithColor(ctx, ulCG);
                    CGFloat ulY = baselineY + ulOffset;
                    if (drawCurl) {
                        CGFloat amp = MAX(1.2f, MIN(2.2f, _descent * 0.42f));
                        CGFloat waveY = ulY + amp * 0.5f;
                        CGFloat seg = MAX(3.0f, cw * 0.5f);
                        CGContextSaveGState(ctx);
                        CGContextSetLineWidth(ctx, MAX(px, 1.0f));
                        CGContextSetLineCap(ctx, kCGLineCapRound);
                        CGContextSetLineJoin(ctx, kCGLineJoinRound);
                        CGContextMoveToPoint(ctx, x, waveY);
                        for (CGFloat wx = x; wx < x + cw; wx += seg) {
                            CGFloat ex = MIN(x + cw, wx + seg);
                            CGFloat mid = (wx + ex) * 0.5f;
                            CGContextAddQuadCurveToPoint(ctx, mid, waveY - amp, ex, waveY);
                            amp = -amp;
                        }
                        CGContextStrokePath(ctx);
                        CGContextRestoreGState(ctx);
                    } else if (attrs & VT_ATTR_UNDERLINE_DOT) {
                        CGFloat step = MAX(2.0f * px, 2.0f);
                        for (CGFloat dx = x; dx < x + cw; dx += step * 2.0f) {
                            CGContextFillRect(ctx, CGRectMake(dx, ulY, MIN(step, x + cw - dx), px));
                        }
                    } else if (attrs & VT_ATTR_UNDERLINE_DASH) {
                        CGFloat dash = MAX(3.0f * px, 3.0f);
                        for (CGFloat dx = x; dx < x + cw; dx += dash * 2.0f) {
                            CGContextFillRect(ctx, CGRectMake(dx, ulY, MIN(dash, x + cw - dx), px));
                        }
                    } else {
                        CGContextFillRect(ctx, CGRectMake(x, ulY, cw, px));
                        if (attrs & VT_ATTR_UNDERLINE_DBL) {
                            CGContextFillRect(ctx, CGRectMake(x, ulY + px * 2.0f, cw, px));
                        }
                    }
                }
                if (attrs & VT_ATTR_STRIKE) {
                    CGContextSetFillColorWithColor(ctx, fgRetained);
                    CGContextFillRect(ctx, CGRectMake(x, y + _cellH * 0.5f, cw, px));
                }
                CGColorRelease(fgRetained);
            }
            c += span;
        }
        FlushGlyphRun(ctx, runFont, &runColor, baselineY, runGlyphs, runPos, &runLen);
    }

    CGContextRestoreGState(ctx);
    vt_term_unlock(vt);
}

@end
