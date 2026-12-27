/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import "ExtraKeysBar.h"
#import "Settings.h"
#import "SkeuoChrome.h"
#import <QuartzCore/QuartzCore.h>

typedef NS_ENUM(NSInteger, EKType) {
    EKTypeKey,
    EKTypeText,
    EKTypeCtrl,
    EKTypeAlt,
};

typedef NS_ENUM(NSInteger, EKGlyph) {
    EKGlyphNone = 0,
    EKGlyphTab,
    EKGlyphCtrl,
    EKGlyphAlt,
    EKGlyphLeft,
    EKGlyphDown,
    EKGlyphUp,
    EKGlyphRight,
    EKGlyphForwardDel,
};

@interface EKItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, assign) EKType type;
@property (nonatomic, assign) EKGlyph glyph;
@property (nonatomic, assign) vt_key_t key;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) NSInteger group;
@property (nonatomic, assign) BOOL repeats;
@property (nonatomic, assign) CGFloat width;
@end

@implementation EKItem
+ (instancetype)key:(NSString *)title glyph:(EKGlyph)g vt:(vt_key_t)k group:(NSInteger)grp repeats:(BOOL)rep w:(CGFloat)w {
    EKItem *i = [[EKItem alloc] init];
    i.title = title; i.glyph = g; i.type = EKTypeKey; i.key = k; i.group = grp; i.repeats = rep; i.width = w;
    return i;
}
+ (instancetype)text:(NSString *)title str:(NSString *)s w:(CGFloat)w {
    EKItem *i = [[EKItem alloc] init];
    i.title = title; i.type = EKTypeText; i.text = s; i.group = 0; i.width = w;
    return i;
}
+ (instancetype)mod:(NSString *)title glyph:(EKGlyph)g type:(EKType)t group:(NSInteger)grp w:(CGFloat)w {
    EKItem *i = [[EKItem alloc] init];
    i.title = title; i.glyph = g; i.type = t; i.group = grp; i.width = w;
    return i;
}
@end

static UIColor *HexRGB(uint32_t hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0f
                           green:((hex >> 8) & 0xFF) / 255.0f
                            blue:(hex & 0xFF) / 255.0f
                           alpha:1.0f];
}

typedef NS_ENUM(NSInteger, EKCapState) {
    EKCapNormal,
    EKCapPressed,
    EKCapLocked,
};

static UIImage *MakeNativeiPadKeycap(EKCapState state) {
    CGSize sz = CGSizeMake(24.0f, 44.0f);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat px = 1.0f / [UIScreen mainScreen].scale;
    CGFloat r = 5.0f;

    CGRect outer = CGRectMake(0.5f, 0.5f, sz.width - 1.0f, sz.height - 2.0f);

    UIBezierPath *shSoft = [UIBezierPath bezierPathWithRoundedRect:CGRectOffset(outer, 0.0f, 1.5f) cornerRadius:r];
    [HexRGB(0x68686F) setFill];
    [shSoft fill];
    UIBezierPath *shHard = [UIBezierPath bezierPathWithRoundedRect:CGRectOffset(outer, 0.0f, 1.0f) cornerRadius:r];
    [HexRGB(state == EKCapLocked ? 0x0B2D6E : 0x000000) setFill];
    [shHard fill];

    UIBezierPath *borderPath = [UIBezierPath bezierPathWithRoundedRect:outer cornerRadius:r];
    CGContextSaveGState(ctx);
    [borderPath addClip];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat bLocs[3] = { 0.0f, 0.5f, 1.0f };
    CGFloat bComps[12];
    if (state == EKCapPressed) {
        bComps[0] = 0x44/255.0f; bComps[1] = 0x44/255.0f; bComps[2] = 0x49/255.0f; bComps[3] = 1.0f;
        bComps[4] = 0x3C/255.0f; bComps[5] = 0x3B/255.0f; bComps[6] = 0x40/255.0f; bComps[7] = 1.0f;
        bComps[8] = 0x3C/255.0f; bComps[9] = 0x3B/255.0f; bComps[10]= 0x40/255.0f; bComps[11]= 1.0f;
    } else if (state == EKCapLocked) {
        bComps[0] = 0x16/255.0f; bComps[1] = 0x4C/255.0f; bComps[2] = 0xA8/255.0f; bComps[3] = 1.0f;
        bComps[4] = 0x10/255.0f; bComps[5] = 0x3A/255.0f; bComps[6] = 0x86/255.0f; bComps[7] = 1.0f;
        bComps[8] = 0x0D/255.0f; bComps[9] = 0x30/255.0f; bComps[10]= 0x70/255.0f; bComps[11]= 1.0f;
    } else {
        bComps[0] = 0x68/255.0f; bComps[1] = 0x67/255.0f; bComps[2] = 0x6F/255.0f; bComps[3] = 1.0f;
        bComps[4] = 0x49/255.0f; bComps[5] = 0x49/255.0f; bComps[6] = 0x4E/255.0f; bComps[7] = 1.0f;
        bComps[8] = 0x46/255.0f; bComps[9] = 0x45/255.0f; bComps[10]= 0x4B/255.0f; bComps[11]= 1.0f;
    }
    CGGradientRef bGrad = CGGradientCreateWithColorComponents(cs, bComps, bLocs, 3);
    CGContextDrawLinearGradient(ctx, bGrad, CGPointMake(0, outer.origin.y),
                                CGPointMake(0, CGRectGetMaxY(outer)), 0);
    CGGradientRelease(bGrad);
    CGContextRestoreGState(ctx);

    CGRect face = CGRectInset(outer, 0.75f, 0.75f);
    CGFloat fr = MAX(2.0f, r - 0.75f);
    UIBezierPath *facePath = [UIBezierPath bezierPathWithRoundedRect:face cornerRadius:fr];
    CGContextSaveGState(ctx);
    [facePath addClip];

    CGFloat fComps[8];
    if (state == EKCapPressed) {
        fComps[0] = 0xA0/255.0f; fComps[1] = 0xA2/255.0f; fComps[2] = 0xA8/255.0f; fComps[3] = 1.0f;
        fComps[4] = 0x6F/255.0f; fComps[5] = 0x71/255.0f; fComps[6] = 0x77/255.0f; fComps[7] = 1.0f;
    } else if (state == EKCapLocked) {
        fComps[0] = 0x4B/255.0f; fComps[1] = 0x8D/255.0f; fComps[2] = 0xF8/255.0f; fComps[3] = 1.0f;
        fComps[4] = 0x1A/255.0f; fComps[5] = 0x63/255.0f; fComps[6] = 0xE0/255.0f; fComps[7] = 1.0f;
    } else {
        fComps[0] = 0xE2/255.0f; fComps[1] = 0xE2/255.0f; fComps[2] = 0xE4/255.0f; fComps[3] = 1.0f;
        fComps[4] = 0xBD/255.0f; fComps[5] = 0xBD/255.0f; fComps[6] = 0xC2/255.0f; fComps[7] = 1.0f;
    }
    CGGradientRef fGrad = CGGradientCreateWithColorComponents(cs, fComps, NULL, 2);
    CGContextDrawLinearGradient(ctx, fGrad, CGPointMake(0, face.origin.y),
                                CGPointMake(0, CGRectGetMaxY(face)), 0);
    CGGradientRelease(fGrad);
    CGColorSpaceRelease(cs);

    UIColor *topHi = (state == EKCapPressed) ? HexRGB(0xD0D1D4)
                   : (state == EKCapLocked)  ? HexRGB(0x82B3FF)
                   : HexRGB(0xFFFFFF);
    CGContextSetFillColorWithColor(ctx, topHi.CGColor);
    CGContextFillRect(ctx, CGRectMake(face.origin.x, face.origin.y, face.size.width, MAX(1.0f, px)));

    UIColor *botLip = (state == EKCapPressed) ? HexRGB(0x4C4E52)
                    : (state == EKCapLocked)  ? HexRGB(0x144BB0)
                    : HexRGB(0x838386);
    CGContextSetFillColorWithColor(ctx, botLip.CGColor);
    CGContextFillRect(ctx, CGRectMake(face.origin.x, CGRectGetMaxY(face) - MAX(1.0f, px), face.size.width, MAX(1.0f, px)));
    CGContextRestoreGState(ctx);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img resizableImageWithCapInsets:UIEdgeInsetsMake(8.0f, 8.0f, 8.0f, 8.0f)];
}

static UIImage *DrawKeyGlyph(EKGlyph glyph, UIColor *color, UIColor *shadow) {
    CGSize sz = CGSizeMake(22.0f, 18.0f);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat cx = sz.width * 0.5f;
    CGFloat cy = sz.height * 0.5f;

    void (^strokePass)(CGFloat dy, UIColor *col) = ^(CGFloat dy, UIColor *col) {
        CGContextSaveGState(ctx);
        CGContextSetStrokeColorWithColor(ctx, col.CGColor);
        CGContextSetFillColorWithColor(ctx, col.CGColor);
        CGContextSetLineWidth(ctx, 1.75f);
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGContextSetLineJoin(ctx, kCGLineJoinRound);

        switch (glyph) {
            case EKGlyphTab: {
                CGContextMoveToPoint(ctx, cx - 7.5f, cy + dy);
                CGContextAddLineToPoint(ctx, cx + 3.5f, cy + dy);
                CGContextMoveToPoint(ctx, cx - 0.5f, cy - 4.0f + dy);
                CGContextAddLineToPoint(ctx, cx + 3.5f, cy + dy);
                CGContextAddLineToPoint(ctx, cx - 0.5f, cy + 4.0f + dy);
                CGContextMoveToPoint(ctx, cx + 7.0f, cy - 5.0f + dy);
                CGContextAddLineToPoint(ctx, cx + 7.0f, cy + 5.0f + dy);
                CGContextStrokePath(ctx);
                break;
            }
            case EKGlyphCtrl: {
                CGContextMoveToPoint(ctx, cx - 5.5f, cy + 3.0f + dy);
                CGContextAddLineToPoint(ctx, cx, cy - 3.5f + dy);
                CGContextAddLineToPoint(ctx, cx + 5.5f, cy + 3.0f + dy);
                CGContextStrokePath(ctx);
                break;
            }
            case EKGlyphAlt: {
                CGContextMoveToPoint(ctx, cx - 7.0f, cy - 4.0f + dy);
                CGContextAddLineToPoint(ctx, cx - 2.5f, cy - 4.0f + dy);
                CGContextAddLineToPoint(ctx, cx + 2.5f, cy + 4.0f + dy);
                CGContextAddLineToPoint(ctx, cx + 7.0f, cy + 4.0f + dy);
                CGContextMoveToPoint(ctx, cx + 1.5f, cy - 4.0f + dy);
                CGContextAddLineToPoint(ctx, cx + 7.0f, cy - 4.0f + dy);
                CGContextStrokePath(ctx);
                break;
            }
            case EKGlyphLeft: {
                CGContextMoveToPoint(ctx, cx + 6.5f, cy + dy);
                CGContextAddLineToPoint(ctx, cx - 6.0f, cy + dy);
                CGContextMoveToPoint(ctx, cx - 1.5f, cy - 4.5f + dy);
                CGContextAddLineToPoint(ctx, cx - 6.0f, cy + dy);
                CGContextAddLineToPoint(ctx, cx - 1.5f, cy + 4.5f + dy);
                CGContextStrokePath(ctx);
                break;
            }
            case EKGlyphRight: {
                CGContextMoveToPoint(ctx, cx - 6.5f, cy + dy);
                CGContextAddLineToPoint(ctx, cx + 6.0f, cy + dy);
                CGContextMoveToPoint(ctx, cx + 1.5f, cy - 4.5f + dy);
                CGContextAddLineToPoint(ctx, cx + 6.0f, cy + dy);
                CGContextAddLineToPoint(ctx, cx + 1.5f, cy + 4.5f + dy);
                CGContextStrokePath(ctx);
                break;
            }
            case EKGlyphUp: {
                CGContextMoveToPoint(ctx, cx, cy + 6.0f + dy);
                CGContextAddLineToPoint(ctx, cx, cy - 5.5f + dy);
                CGContextMoveToPoint(ctx, cx - 4.5f, cy - 1.0f + dy);
                CGContextAddLineToPoint(ctx, cx, cy - 5.5f + dy);
                CGContextAddLineToPoint(ctx, cx + 4.5f, cy - 1.0f + dy);
                CGContextStrokePath(ctx);
                break;
            }
            case EKGlyphDown: {
                CGContextMoveToPoint(ctx, cx, cy - 6.0f + dy);
                CGContextAddLineToPoint(ctx, cx, cy + 5.5f + dy);
                CGContextMoveToPoint(ctx, cx - 4.5f, cy + 1.0f + dy);
                CGContextAddLineToPoint(ctx, cx, cy + 5.5f + dy);
                CGContextAddLineToPoint(ctx, cx + 4.5f, cy + 1.0f + dy);
                CGContextStrokePath(ctx);
                break;
            }
            case EKGlyphForwardDel: {
                UIBezierPath *p = [UIBezierPath bezierPath];
                [p moveToPoint:CGPointMake(cx - 7.5f, cy - 5.5f + dy)];
                [p addLineToPoint:CGPointMake(cx + 3.0f, cy - 5.5f + dy)];
                [p addLineToPoint:CGPointMake(cx + 8.0f, cy + dy)];
                [p addLineToPoint:CGPointMake(cx + 3.0f, cy + 5.5f + dy)];
                [p addLineToPoint:CGPointMake(cx - 7.5f, cy + 5.5f + dy)];
                [p closePath];
                p.lineWidth = 1.6f;
                p.lineJoinStyle = kCGLineJoinRound;
                [p stroke];

                CGContextSetLineWidth(ctx, 1.5f);
                CGContextMoveToPoint(ctx, cx - 4.0f, cy - 2.3f + dy);
                CGContextAddLineToPoint(ctx, cx + 0.6f, cy + 2.3f + dy);
                CGContextMoveToPoint(ctx, cx + 0.6f, cy - 2.3f + dy);
                CGContextAddLineToPoint(ctx, cx - 4.0f, cy + 2.3f + dy);
                CGContextStrokePath(ctx);
                break;
            }
            default:
                break;
        }
        CGContextRestoreGState(ctx);
    };

    if (shadow) strokePass(-1.0f, shadow);
    strokePass(0.0f, color);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

static vt_key_t KeyFromName(NSString *name) {
    static NSDictionary *map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"escape": @(VT_KEY_ESCAPE), @"esc": @(VT_KEY_ESCAPE),
            @"tab": @(VT_KEY_TAB), @"enter": @(VT_KEY_ENTER),
            @"left": @(VT_KEY_LEFT), @"right": @(VT_KEY_RIGHT),
            @"up": @(VT_KEY_UP), @"down": @(VT_KEY_DOWN),
            @"home": @(VT_KEY_HOME), @"end": @(VT_KEY_END),
            @"pgup": @(VT_KEY_PAGE_UP), @"pageup": @(VT_KEY_PAGE_UP),
            @"pgdn": @(VT_KEY_PAGE_DOWN), @"pagedown": @(VT_KEY_PAGE_DOWN),
            @"del": @(VT_KEY_DELETE), @"delete": @(VT_KEY_DELETE),
            @"ins": @(VT_KEY_INSERT), @"bs": @(VT_KEY_BACKSPACE),
            @"f1": @(VT_KEY_F1), @"f2": @(VT_KEY_F2), @"f3": @(VT_KEY_F3), @"f4": @(VT_KEY_F4),
            @"f5": @(VT_KEY_F5), @"f6": @(VT_KEY_F6), @"f7": @(VT_KEY_F7), @"f8": @(VT_KEY_F8),
            @"f9": @(VT_KEY_F9), @"f10": @(VT_KEY_F10), @"f11": @(VT_KEY_F11), @"f12": @(VT_KEY_F12),
        };
    });
    NSNumber *n = [map objectForKey:[name lowercaseString]];
    return n ? (vt_key_t)[n intValue] : VT_KEY_NONE;
}

@interface ExtraKeysBar ()
{
    CAGradientLayer *_bgGrad;
    UIView *_topLine;
    UIView *_topHighlight;
    NSArray *_items;
    NSMutableArray *_buttons;
    UIButton *_ctrlBtn;
    UIButton *_altBtn;
    BOOL _built;

    UIImage *_capNormal;
    UIImage *_capPressed;
    UIImage *_capLocked;

    NSTimeInterval _lastCtrlTap;
    NSTimeInterval _lastAltTap;
    NSTimer *_repeatStartTimer;
    NSTimer *_repeatTimer;
    NSInteger _repeatingTag;
}
@end

@implementation ExtraKeysBar

- (BOOL)enableInputClicksWhenVisible {
    return YES;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        self.opaque = YES;
        self.backgroundColor = HexRGB(0x9E9DA7);

        _bgGrad = [CAGradientLayer layer];
        _bgGrad.colors = @[
            (id)HexRGB(0x9E9DA7).CGColor,
            (id)HexRGB(0x9C9BA6).CGColor,
        ];
        [self.layer insertSublayer:_bgGrad atIndex:0];

        _topLine = [[UIView alloc] initWithFrame:CGRectZero];
        _topLine.backgroundColor = HexRGB(0x333333);
        [self addSubview:_topLine];

        _topHighlight = [[UIView alloc] initWithFrame:CGRectZero];
        _topHighlight.backgroundColor = HexRGB(0xBDBDBD);
        [self addSubview:_topHighlight];

        _repeatingTag = -1;
    }
    return self;
}

- (void)dealloc {
    [self cancelRepeat];
}

- (void)ensureCapImages {
    if (_capNormal) return;
    _capNormal  = MakeNativeiPadKeycap(EKCapNormal);
    _capPressed = MakeNativeiPadKeycap(EKCapPressed);
    _capLocked  = MakeNativeiPadKeycap(EKCapLocked);
}

- (NSArray *)defaultItems {
    return @[
        [EKItem key:@"esc" glyph:EKGlyphNone vt:VT_KEY_ESCAPE group:0 repeats:NO w:52],
        [EKItem key:nil glyph:EKGlyphTab vt:VT_KEY_TAB group:0 repeats:NO w:52],
        [EKItem mod:nil glyph:EKGlyphCtrl type:EKTypeCtrl group:1 w:52],
        [EKItem mod:nil glyph:EKGlyphAlt type:EKTypeAlt group:1 w:52],
        [EKItem key:nil glyph:EKGlyphLeft vt:VT_KEY_LEFT group:2 repeats:YES w:52],
        [EKItem key:nil glyph:EKGlyphDown vt:VT_KEY_DOWN group:2 repeats:YES w:52],
        [EKItem key:nil glyph:EKGlyphUp vt:VT_KEY_UP group:2 repeats:YES w:52],
        [EKItem key:nil glyph:EKGlyphRight vt:VT_KEY_RIGHT group:2 repeats:YES w:52],
        [EKItem key:nil glyph:EKGlyphForwardDel vt:VT_KEY_DELETE group:3 repeats:YES w:52],
    ];
}

- (void)reloadKeyLayout {
    [self cancelRepeat];
    [self ensureCapImages];
    for (UIButton *b in _buttons) [b removeFromSuperview];
    _ctrlBtn = nil; _altBtn = nil;

    NSArray *custom = [AppSettings sharedSettings].customKeyDefs;
    if (custom && [custom count] > 0) {
        NSMutableArray *parsed = [NSMutableArray array];
        for (id entry in custom) {
            if (![entry isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *d = (NSDictionary *)entry;
            NSString *title = d[@"title"];
            if (![title isKindOfClass:[NSString class]] || ![title length]) continue;
            CGFloat w = d[@"width"] ? MAX(32.0f, [d[@"width"] floatValue]) : MAX(44.0f, [title length] * 9.0f + 18.0f);
            if ([d[@"special"] isKindOfClass:[NSString class]]) {
                NSString *sp = [d[@"special"] lowercaseString];
                if ([sp isEqualToString:@"ctrl"]) [parsed addObject:[EKItem mod:title glyph:EKGlyphNone type:EKTypeCtrl group:1 w:w]];
                else if ([sp isEqualToString:@"alt"]) [parsed addObject:[EKItem mod:title glyph:EKGlyphNone type:EKTypeAlt group:1 w:w]];
            } else if ([d[@"key"] isKindOfClass:[NSString class]]) {
                vt_key_t k = KeyFromName(d[@"key"]);
                if (k != VT_KEY_NONE) {
                    BOOL rep = (k == VT_KEY_LEFT || k == VT_KEY_RIGHT || k == VT_KEY_UP || k == VT_KEY_DOWN || k == VT_KEY_DELETE);
                    [parsed addObject:[EKItem key:title glyph:EKGlyphNone vt:k group:0 repeats:rep w:w]];
                }
            } else if ([d[@"text"] isKindOfClass:[NSString class]]) {
                [parsed addObject:[EKItem text:title str:d[@"text"] w:w]];
            }
        }
        _items = [parsed count] > 0 ? parsed : [self defaultItems];
    } else {
        _items = [self defaultItems];
    }

    UIColor *black = HexRGB(0x000000);
    BOOL isPad = (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad);
    UIFont *labelFont = [UIFont fontWithName:@"HelveticaNeue-Medium" size:(isPad ? 15.0f : 13.5f)]
                     ?: [UIFont boldSystemFontOfSize:(isPad ? 15.0f : 13.5f)];

    _buttons = [NSMutableArray arrayWithCapacity:[_items count]];
    for (NSUInteger i = 0; i < [_items count]; i++) {
        EKItem *item = [_items objectAtIndex:i];
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.tag = (NSInteger)i;
        btn.adjustsImageWhenHighlighted = NO;
        [btn setBackgroundImage:_capNormal forState:UIControlStateNormal];
        [btn setBackgroundImage:_capPressed forState:UIControlStateHighlighted];

        if (item.glyph != EKGlyphNone) {
            UIImage *img = DrawKeyGlyph(item.glyph, black, nil);
            [btn setImage:img forState:UIControlStateNormal];
            [btn setImage:img forState:UIControlStateHighlighted];
        } else {
            [btn setTitle:item.title forState:UIControlStateNormal];
            [btn setTitleColor:black forState:UIControlStateNormal];
            [btn setTitleColor:black forState:UIControlStateHighlighted];
            btn.titleLabel.font = labelFont;
        }

        [btn addTarget:self action:@selector(buttonTouchDown:) forControlEvents:UIControlEventTouchDown];
        [btn addTarget:self action:@selector(buttonTouchEnd:)
      forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        [self addSubview:btn];
        [_buttons addObject:btn];

        if (item.type == EKTypeCtrl) _ctrlBtn = btn;
        else if (item.type == EKTypeAlt) _altBtn = btn;
    }

    _built = YES;
    [self layoutSubviews];
    [self refreshButtonColors];
}

- (void)willMoveToWindow:(UIWindow *)newWindow {
    [super willMoveToWindow:newWindow];
    if (newWindow && !_built) {
        [self reloadKeyLayout];
    }
    if (!newWindow) {
        [self cancelRepeat];
    }
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha < 0.01f || ![self pointInside:point withEvent:event]) {
        return nil;
    }
    UIView *exact = [super hitTest:point withEvent:event];
    if ([exact isKindOfClass:[UIButton class]]) return exact;

    UIButton *nearest = nil;
    CGFloat bestDist = 1e9;
    for (UIButton *b in _buttons) {
        CGFloat d = CGFabs(point.x - CGRectGetMidX(b.frame));
        if (d < bestDist) {
            bestDist = d;
            nearest = b;
        }
    }
    return nearest ?: self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat px = 1.0f / [UIScreen mainScreen].scale;
    _bgGrad.frame = self.bounds;
    _topLine.frame = CGRectMake(0.0f, 0.0f, w, px);
    _topHighlight.frame = CGRectMake(0.0f, px, w, px);

    if (!_built || [_buttons count] == 0) return;

    BOOL isPad = (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad);
    CGFloat sidePad = isPad ? 6.0f : 4.0f;
    CGFloat innerGap = isPad ? 9.0f : 5.0f;
    CGFloat groupGap = isPad ? 19.0f : 10.0f;
    CGFloat keyH = isPad ? 42.0f : 36.0f;
    CGFloat y = CGFloor((h - keyH + 2.0f) * 0.5f);

    NSUInteger n = [_items count];
    CGFloat totalGaps = sidePad * 2.0f;
    for (NSUInteger i = 1; i < n; i++) {
        EKItem *prev = _items[i - 1];
        EKItem *cur  = _items[i];
        totalGaps += (cur.group != prev.group) ? groupGap : innerGap;
    }

    CGFloat totalWeight = 0.0f;
    for (NSUInteger i = 0; i < n; i++) {
        totalWeight += MAX(1.0f, ((EKItem *)_items[i]).width);
    }
    CGFloat availW = MAX(24.0f * (CGFloat)n, w - totalGaps);
    CGFloat x = sidePad;

    for (NSUInteger i = 0; i < n; i++) {
        if (i > 0) {
            EKItem *prev = _items[i - 1];
            EKItem *cur  = _items[i];
            x += (cur.group != prev.group) ? groupGap : innerGap;
        }
        EKItem *item = _items[i];
        CGFloat bw = (i + 1 == n)
            ? MAX(24.0f, w - sidePad - x)
            : MAX(24.0f, CGFloor(availW * (MAX(1.0f, item.width) / totalWeight)));
        UIButton *btn = _buttons[i];
        btn.frame = CGRectMake(x, y, bw, keyH);
        x += bw;
    }
}

- (void)updateModifierButton:(UIButton *)btn glyph:(EKGlyph)glyph title:(NSString *)title active:(BOOL)active locked:(BOOL)locked {
    if (!btn) return;
    UIColor *blue = HexRGB(0x1F58E0);
    UIColor *white = HexRGB(0xFFFFFF);
    UIColor *whiteShd = HexRGB(0x0E3A8A);
    UIColor *black = HexRGB(0x000000);

    if (locked) {
        [btn setBackgroundImage:_capLocked forState:UIControlStateNormal];
        if (glyph != EKGlyphNone) {
            UIImage *img = DrawKeyGlyph(glyph, white, whiteShd);
            [btn setImage:img forState:UIControlStateNormal];
            [btn setImage:img forState:UIControlStateHighlighted];
        } else {
            [btn setTitleColor:white forState:UIControlStateNormal];
            [btn setTitleShadowColor:whiteShd forState:UIControlStateNormal];
            btn.titleLabel.shadowOffset = CGSizeMake(0.0f, -1.0f);
        }
    } else if (active) {
        [btn setBackgroundImage:_capNormal forState:UIControlStateNormal];
        if (glyph != EKGlyphNone) {
            UIImage *img = DrawKeyGlyph(glyph, blue, nil);
            [btn setImage:img forState:UIControlStateNormal];
            [btn setImage:img forState:UIControlStateHighlighted];
        } else {
            [btn setTitleColor:blue forState:UIControlStateNormal];
            [btn setTitleShadowColor:nil forState:UIControlStateNormal];
        }
    } else {
        [btn setBackgroundImage:_capNormal forState:UIControlStateNormal];
        if (glyph != EKGlyphNone) {
            UIImage *img = DrawKeyGlyph(glyph, black, nil);
            [btn setImage:img forState:UIControlStateNormal];
            [btn setImage:img forState:UIControlStateHighlighted];
        } else {
            [btn setTitleColor:black forState:UIControlStateNormal];
            [btn setTitleShadowColor:nil forState:UIControlStateNormal];
        }
    }
}

- (void)refreshButtonColors {
    if (!_built) return;
    if (_ctrlBtn) {
        EKItem *ci = _items[(NSUInteger)_ctrlBtn.tag];
        [self updateModifierButton:_ctrlBtn glyph:ci.glyph title:ci.title active:_ctrlActive locked:_ctrlLocked];
    }
    if (_altBtn) {
        EKItem *ai = _items[(NSUInteger)_altBtn.tag];
        [self updateModifierButton:_altBtn glyph:ai.glyph title:ai.title active:_altActive locked:_altLocked];
    }
}

- (void)setCtrlActive:(BOOL)ctrlActive {
    _ctrlActive = ctrlActive;
    if (!ctrlActive) _ctrlLocked = NO;
    [self refreshButtonColors];
}

- (void)setAltActive:(BOOL)altActive {
    _altActive = altActive;
    if (!altActive) _altLocked = NO;
    [self refreshButtonColors];
}

- (void)consumeOneShotModifiers {
    BOOL changed = NO;
    if (_ctrlActive && !_ctrlLocked) { _ctrlActive = NO; changed = YES; }
    if (_altActive && !_altLocked)   { _altActive = NO; changed = YES; }
    if (changed) {
        [self refreshButtonColors];
        [self.delegate extraKeysBar:self ctrlChanged:_ctrlActive];
        [self.delegate extraKeysBar:self altChanged:_altActive];
    }
}

- (void)resetModifiers {
    _ctrlActive = NO; _ctrlLocked = NO;
    _altActive = NO;  _altLocked = NO;
    [self refreshButtonColors];
}

- (void)cancelRepeat {
    [_repeatStartTimer invalidate];
    _repeatStartTimer = nil;
    [_repeatTimer invalidate];
    _repeatTimer = nil;
    _repeatingTag = -1;
}

- (void)fireItemAtIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)[_items count]) return;
    EKItem *item = _items[(NSUInteger)idx];
    if (item.type == EKTypeKey) {
        [self.delegate extraKeysBar:self didPressKey:item.key];
    } else if (item.type == EKTypeText) {
        [self.delegate extraKeysBar:self didPressText:item.text];
    }
}

- (void)beginRepeat:(NSTimer *)timer {
    if (_repeatingTag < 0) return;
    [self fireItemAtIndex:_repeatingTag];
    [_repeatTimer invalidate];
    _repeatTimer = [NSTimer scheduledTimerWithTimeInterval:0.065
                                                    target:self
                                                  selector:@selector(repeatTick:)
                                                  userInfo:nil
                                                   repeats:YES];
}

- (void)repeatTick:(NSTimer *)timer {
    if (_repeatingTag < 0) {
        [self cancelRepeat];
        return;
    }
    [self fireItemAtIndex:_repeatingTag];
}

- (void)buttonTouchDown:(UIButton *)btn {
    [[UIDevice currentDevice] playInputClick];
    NSInteger idx = btn.tag;
    if (idx < 0 || idx >= (NSInteger)[_items count]) return;
    EKItem *item = _items[(NSUInteger)idx];
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

    switch (item.type) {
        case EKTypeKey:
        case EKTypeText:
            [self fireItemAtIndex:idx];
            if (item.repeats) {
                [self cancelRepeat];
                _repeatingTag = idx;
                _repeatStartTimer = [NSTimer scheduledTimerWithTimeInterval:0.38
                                                                     target:self
                                                                   selector:@selector(beginRepeat:)
                                                                   userInfo:nil
                                                                    repeats:NO];
            }
            break;
        case EKTypeCtrl:
            if (_ctrlLocked) {
                _ctrlLocked = NO;
                _ctrlActive = NO;
            } else if (_ctrlActive && (now - _lastCtrlTap) < 0.35) {
                _ctrlLocked = YES;
                _ctrlActive = YES;
            } else {
                _ctrlActive = !_ctrlActive;
            }
            _lastCtrlTap = now;
            [self refreshButtonColors];
            [self.delegate extraKeysBar:self ctrlChanged:_ctrlActive];
            break;
        case EKTypeAlt:
            if (_altLocked) {
                _altLocked = NO;
                _altActive = NO;
            } else if (_altActive && (now - _lastAltTap) < 0.35) {
                _altLocked = YES;
                _altActive = YES;
            } else {
                _altActive = !_altActive;
            }
            _lastAltTap = now;
            [self refreshButtonColors];
            [self.delegate extraKeysBar:self altChanged:_altActive];
            break;
    }
}

- (void)buttonTouchEnd:(UIButton *)btn {
    [self cancelRepeat];
}

@end
