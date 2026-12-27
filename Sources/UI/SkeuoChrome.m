/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import "SkeuoChrome.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

@interface SkeuoBarView ()
{
    CAGradientLayer *_grad;
    UIView *_topHighlight;
    UIView *_bottomLine;
}
@end

@implementation SkeuoBarView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _isDark = YES;
        _topBevel = YES;
        _bottomBevel = YES;

        _grad = [CAGradientLayer layer];
        [self.layer insertSublayer:_grad atIndex:0];

        _topHighlight = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_topHighlight];

        _bottomLine = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_bottomLine];

        [self applyStyle];
    }
    return self;
}

- (void)setIsDark:(BOOL)isDark {
    _isDark = isDark;
    [self applyStyle];
}

- (void)setTopBevel:(BOOL)topBevel {
    _topBevel = topBevel;
    _topHighlight.hidden = !topBevel;
}

- (void)setBottomBevel:(BOOL)bottomBevel {
    _bottomBevel = bottomBevel;
    _bottomLine.hidden = !bottomBevel;
}

- (void)applyStyle {
    if (_isDark) {
        _grad.colors = @[
            (id)[UIColor colorWithRed:0.24f green:0.24f blue:0.25f alpha:1.0f].CGColor,
            (id)[UIColor colorWithRed:0.15f green:0.15f blue:0.16f alpha:1.0f].CGColor,
        ];
        _grad.locations = @[ @0.0, @1.0 ];
        _topHighlight.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.14f];
        _bottomLine.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.80f];
    } else {
        _grad.colors = @[
            (id)[UIColor colorWithRed:0.89f green:0.89f blue:0.90f alpha:1.0f].CGColor,
            (id)[UIColor colorWithRed:0.78f green:0.78f blue:0.80f alpha:1.0f].CGColor,
        ];
        _grad.locations = @[ @0.0, @1.0 ];
        _topHighlight.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.72f];
        _bottomLine.backgroundColor = [UIColor colorWithWhite:0.48f alpha:0.90f];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _grad.frame = self.bounds;
    CGFloat px = 1.0f / [UIScreen mainScreen].scale;
    _topHighlight.frame = CGRectMake(0, 0, self.bounds.size.width, px);
    _bottomLine.frame = CGRectMake(0, self.bounds.size.height - px, self.bounds.size.width, px);
}

@end

@implementation SkeuoKeyButton

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _isDark = YES;
        self.titleLabel.font = [UIFont boldSystemFontOfSize:12.0f];
        self.titleLabel.shadowOffset = CGSizeMake(0, -1);
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (void)setIsDark:(BOOL)isDark {
    _isDark = isDark;
    [self updateTitleColors];
    [self setNeedsDisplay];
}

- (void)setStickyActive:(BOOL)stickyActive {
    _stickyActive = stickyActive;
    [self updateTitleColors];
    [self setNeedsDisplay];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [self setNeedsDisplay];
}

- (void)updateTitleColors {
    if (_stickyActive) {
        [self setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [self setTitleShadowColor:[UIColor colorWithWhite:0 alpha:0.5f] forState:UIControlStateNormal];
    } else if (_isDark) {
        [self setTitleColor:[UIColor colorWithWhite:0.96f alpha:1.0f] forState:UIControlStateNormal];
        [self setTitleShadowColor:[UIColor colorWithWhite:0 alpha:0.85f] forState:UIControlStateNormal];
    } else {
        [self setTitleColor:[UIColor colorWithWhite:0.12f alpha:1.0f] forState:UIControlStateNormal];
        [self setTitleShadowColor:[UIColor colorWithWhite:1 alpha:0.75f] forState:UIControlStateNormal];
    }
    self.titleLabel.shadowOffset = _isDark || _stickyActive ? CGSizeMake(0, -1) : CGSizeMake(0, 1);
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    CGRect bounds = self.bounds;
    CGFloat r = 4.5f;
    CGRect keyRect = CGRectInset(bounds, 0.5f, 1.0f);
    keyRect.size.height -= 1.0f;

    UIBezierPath *shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectOffset(keyRect, 0, 1.0f) cornerRadius:r];
    CGContextSetFillColorWithColor(ctx, (_isDark ? [UIColor colorWithWhite:0 alpha:0.65f] : [UIColor colorWithWhite:0.25f alpha:0.45f]).CGColor);
    [shadowPath fill];

    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:keyRect cornerRadius:r];
    CGContextSaveGState(ctx);
    [path addClip];

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat topC[4], botC[4];
    if (_stickyActive) {
        topC[0] = 0.24f; topC[1] = 0.50f; topC[2] = 0.84f; topC[3] = 1.0f;
        botC[0] = 0.12f; botC[1] = 0.34f; botC[2] = 0.68f; botC[3] = 1.0f;
    } else if (_isDark) {
        if (self.highlighted) {
            topC[0] = 0.15f; topC[1] = 0.15f; topC[2] = 0.16f; topC[3] = 1.0f;
            botC[0] = 0.23f; botC[1] = 0.23f; botC[2] = 0.25f; botC[3] = 1.0f;
        } else {
            topC[0] = 0.34f; topC[1] = 0.34f; topC[2] = 0.36f; topC[3] = 1.0f;
            botC[0] = 0.22f; botC[1] = 0.22f; botC[2] = 0.24f; botC[3] = 1.0f;
        }
    } else {
        if (self.highlighted) {
            topC[0] = 0.78f; topC[1] = 0.80f; topC[2] = 0.83f; topC[3] = 1.0f;
            botC[0] = 0.88f; botC[1] = 0.89f; botC[2] = 0.91f; botC[3] = 1.0f;
        } else {
            topC[0] = 1.00f; topC[1] = 1.00f; topC[2] = 1.00f; topC[3] = 1.0f;
            botC[0] = 0.88f; botC[1] = 0.89f; botC[2] = 0.91f; botC[3] = 1.0f;
        }
    }
    CGFloat comps[8] = { topC[0], topC[1], topC[2], topC[3], botC[0], botC[1], botC[2], botC[3] };
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, NULL, 2);
    CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, keyRect.origin.y),
                                CGPointMake(0, CGRectGetMaxY(keyRect)), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);

    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0f alpha:(_isDark ? 0.25f : 0.85f)].CGColor);
    CGContextSetLineWidth(ctx, 1.0f);
    UIBezierPath *hl = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(keyRect, 0.5f, 0.5f) cornerRadius:r - 0.5f];
    [hl stroke];
    CGContextRestoreGState(ctx);

    CGContextSetStrokeColorWithColor(ctx, (_stickyActive ? [UIColor colorWithRed:0.05f green:0.20f blue:0.55f alpha:1.0f]
                                          : _isDark ? [UIColor colorWithWhite:0.06f alpha:0.95f]
                                          : [UIColor colorWithWhite:0.42f alpha:0.85f]).CGColor);
    path.lineWidth = 0.75f;
    [path stroke];
}

@end

static void PresentHUDView(UIView *parent, UIView *hud, NSTimeInterval fadeIn, NSTimeInterval duration) {
    [parent addSubview:hud];
    [UIView animateWithDuration:fadeIn animations:^{
        hud.alpha = 1.0f;
    } completion:^(BOOL fin) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.25 animations:^{
                hud.alpha = 0.0f;
            } completion:^(BOOL f) {
                [hud removeFromSuperview];
            }];
        });
    }];
}

@implementation SkeuoHUD

+ (void)showInView:(UIView *)parent text:(NSString *)text duration:(NSTimeInterval)duration {
    [self showInView:parent title:text message:nil duration:duration];
}

+ (void)showInView:(UIView *)parent title:(NSString *)title message:(NSString *)message duration:(NSTimeInterval)duration {
    if (!parent || ![title length]) return;
    static const NSInteger kHudTag = 987654;
    UIView *old = [parent viewWithTag:kHudTag];
    [old removeFromSuperview];

    CGFloat maxW = MIN(260.0f, parent.bounds.size.width - 40.0f);
    UIFont *tf = [UIFont boldSystemFontOfSize:15.0f];
    UIFont *mf = [UIFont systemFontOfSize:13.0f];
    CGSize ts = [title sizeWithFont:tf constrainedToSize:CGSizeMake(maxW - 28, 60)];
    CGSize ms = message ? [message sizeWithFont:mf constrainedToSize:CGSizeMake(maxW - 28, 80)] : CGSizeZero;
    CGFloat w = MAX(ts.width, ms.width) + 32.0f;
    CGFloat h = ts.height + (ms.height > 0 ? ms.height + 6.0f : 0) + 24.0f;

    UIView *hud = [[UIView alloc] initWithFrame:CGRectMake(CGFloor((parent.bounds.size.width - w) * 0.5f),
                                                           CGFloor(parent.bounds.size.height * 0.28f), w, h)];
    hud.tag = kHudTag;
    hud.backgroundColor = [UIColor colorWithWhite:0.05f alpha:0.84f];
    hud.layer.cornerRadius = 10.0f;
    hud.layer.borderWidth = 1.0f;
    hud.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.18f].CGColor;
    hud.layer.shadowColor = [UIColor blackColor].CGColor;
    hud.layer.shadowOpacity = 0.5f;
    hud.layer.shadowRadius = 8.0f;
    hud.layer.shadowOffset = CGSizeMake(0, 3);
    hud.userInteractionEnabled = NO;
    hud.alpha = 0.0f;

    UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, w - 32, ts.height)];
    tl.backgroundColor = [UIColor clearColor];
    tl.textColor = [UIColor whiteColor];
    tl.font = tf;
    tl.textAlignment = NSTextAlignmentCenter;
    tl.numberOfLines = 0;
    tl.text = title;
    [hud addSubview:tl];

    if (ms.height > 0) {
        UILabel *ml = [[UILabel alloc] initWithFrame:CGRectMake(16, 12 + ts.height + 6, w - 32, ms.height)];
        ml.backgroundColor = [UIColor clearColor];
        ml.textColor = [UIColor colorWithWhite:0.88f alpha:1.0f];
        ml.font = mf;
        ml.textAlignment = NSTextAlignmentCenter;
        ml.numberOfLines = 0;
        ml.text = message;
        [hud addSubview:ml];
    }

    PresentHUDView(parent, hud, 0.15, duration);
}

+ (void)showInView:(UIView *)parent icon:(UIImage *)icon duration:(NSTimeInterval)duration {
    if (!parent || !icon) return;
    static const NSInteger kBellHudTag = 987655;
    UIView *old = [parent viewWithTag:kBellHudTag];
    [old removeFromSuperview];

    CGFloat side = 72.0f;
    UIView *hud = [[UIView alloc] initWithFrame:CGRectMake(CGFloor((parent.bounds.size.width - side) * 0.5f),
                                                           CGFloor(parent.bounds.size.height * 0.25f),
                                                           side, side)];
    hud.tag = kBellHudTag;
    hud.backgroundColor = [UIColor colorWithWhite:0.06f alpha:0.78f];
    hud.layer.cornerRadius = 12.0f;
    hud.layer.borderWidth = 1.0f / [UIScreen mainScreen].scale;
    hud.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.18f].CGColor;
    hud.userInteractionEnabled = NO;
    hud.alpha = 0.0f;

    UIImageView *iv = [[UIImageView alloc] initWithImage:icon];
    iv.center = CGPointMake(side * 0.5f, side * 0.5f);
    [hud addSubview:iv];

    PresentHUDView(parent, hud, 0.10, duration);
}

@end

static void FillWithVerticalBevel(CGContextRef ctx, CGPathRef path, CGFloat size, UIColor *baseColor) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![baseColor getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0.5f;
        [baseColor getWhite:&w alpha:&a];
        r = g = b = w;
    }
    CGFloat topR = MIN(1.0f, r + 0.16f), topG = MIN(1.0f, g + 0.16f), topB = MIN(1.0f, b + 0.16f);
    CGFloat botR = MAX(0.0f, r - 0.12f), botG = MAX(0.0f, g - 0.12f), botB = MAX(0.0f, b - 0.12f);

    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, path);
    CGContextEOClip(ctx);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[8] = { topR, topG, topB, a, botR, botG, botB, a };
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, NULL, 2);
    CGContextDrawLinearGradient(ctx, grad, CGPointMake(0.0f, 1.0f), CGPointMake(0.0f, size - 1.0f), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);
    CGContextRestoreGState(ctx);
}

UIImage *SkeuoIconPlus(CGFloat size, UIColor *color, UIColor *shadow) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat c = size * 0.5f;
    CGFloat arm = size * 0.31f;
    CGFloat w = 2.4f;

    CGFloat wVal = 0.5f;
    [color getWhite:&wVal alpha:NULL];
    CGFloat shY = (wVal > 0.5f) ? -1.0f : 1.0f;

    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(c - arm, c - w * 0.5f, arm * 2, w));
    CGPathAddRect(path, NULL, CGRectMake(c - w * 0.5f, c - arm, w, arm * 2));

    if (shadow) {
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, 0.0f, shY);
        CGContextSetFillColorWithColor(ctx, shadow.CGColor);
        CGContextAddPath(ctx, path);
        CGContextFillPath(ctx);
        CGContextRestoreGState(ctx);
    }

    CGContextSetFillColorWithColor(ctx, color.CGColor);
    CGContextAddPath(ctx, path);
    CGContextFillPath(ctx);
    FillWithVerticalBevel(ctx, path, size, color);
    CGPathRelease(path);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

UIImage *SkeuoIconGear(CGFloat size, UIColor *color, UIColor *shadow) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat c = size * 0.5f;
    CGFloat ro = size * 0.41f;
    CGFloat ri = size * 0.30f;
    CGFloat rh = size * 0.14f;

    CGFloat wVal = 0.5f;
    [color getWhite:&wVal alpha:NULL];
    CGFloat shY = (wVal > 0.5f) ? -1.0f : 1.0f;

    CGMutablePathRef path = CGPathCreateMutable();
    int teeth = 8;
    for (int i = 0; i < teeth * 4; i++) {
        CGFloat ang = (CGFloat)(i * (2.0 * M_PI / (teeth * 4)));
        CGFloat rad = ((i % 4) == 1 || (i % 4) == 2) ? ro : ri;
        CGFloat x = c + cosf(ang) * rad;
        CGFloat y = c + sinf(ang) * rad;
        if (i == 0) CGPathMoveToPoint(path, NULL, x, y);
        else CGPathAddLineToPoint(path, NULL, x, y);
    }
    CGPathCloseSubpath(path);
    CGPathAddEllipseInRect(path, NULL, CGRectMake(c - rh, c - rh, rh * 2, rh * 2));

    if (shadow) {
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, 0.0f, shY);
        CGContextSetFillColorWithColor(ctx, shadow.CGColor);
        CGContextAddPath(ctx, path);
        CGContextEOFillPath(ctx);
        CGContextRestoreGState(ctx);
    }

    FillWithVerticalBevel(ctx, path, size, color);
    CGPathRelease(path);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

UIImage *SkeuoIconClose(CGFloat size, UIColor *color) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetLineWidth(ctx, 1.5f);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGFloat p = size * 0.28f;
    CGContextMoveToPoint(ctx, p, p);
    CGContextAddLineToPoint(ctx, size - p, size - p);
    CGContextMoveToPoint(ctx, size - p, p);
    CGContextAddLineToPoint(ctx, p, size - p);
    CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

UIImage *SkeuoIconDownArrow(CGFloat size, UIColor *color) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetLineWidth(ctx, 2.0f);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGFloat c = size * 0.5f;
    CGContextMoveToPoint(ctx, c, size * 0.20f);
    CGContextAddLineToPoint(ctx, c, size * 0.78f);
    CGContextMoveToPoint(ctx, c - size * 0.24f, size * 0.54f);
    CGContextAddLineToPoint(ctx, c, size * 0.78f);
    CGContextAddLineToPoint(ctx, c + size * 0.24f, size * 0.54f);
    CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

UIImage *SkeuoIconBell(CGFloat size, UIColor *color) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetFillColorWithColor(ctx, color.CGColor);

    CGFloat cx = size * 0.5f;
    CGFloat topR = size * 0.06f;
    CGContextFillEllipseInRect(ctx, CGRectMake(cx - topR, size * 0.09f, topR * 2, topR * 2));

    UIBezierPath *bell = [UIBezierPath bezierPath];
    [bell moveToPoint:CGPointMake(cx, size * 0.16f)];
    [bell addCurveToPoint:CGPointMake(size * 0.72f, size * 0.52f)
            controlPoint1:CGPointMake(size * 0.68f, size * 0.16f)
            controlPoint2:CGPointMake(size * 0.72f, size * 0.34f)];
    [bell addLineToPoint:CGPointMake(size * 0.76f, size * 0.66f)];
    [bell addCurveToPoint:CGPointMake(size * 0.85f, size * 0.74f)
            controlPoint1:CGPointMake(size * 0.78f, size * 0.71f)
            controlPoint2:CGPointMake(size * 0.82f, size * 0.73f)];
    [bell addLineToPoint:CGPointMake(size * 0.15f, size * 0.74f)];
    [bell addCurveToPoint:CGPointMake(size * 0.24f, size * 0.66f)
            controlPoint1:CGPointMake(size * 0.18f, size * 0.73f)
            controlPoint2:CGPointMake(size * 0.22f, size * 0.71f)];
    [bell addLineToPoint:CGPointMake(size * 0.28f, size * 0.52f)];
    [bell addCurveToPoint:CGPointMake(cx, size * 0.16f)
            controlPoint1:CGPointMake(size * 0.28f, size * 0.34f)
            controlPoint2:CGPointMake(size * 0.32f, size * 0.16f)];
    [bell closePath];
    [bell fill];

    CGFloat cr = size * 0.095f;
    CGContextFillEllipseInRect(ctx, CGRectMake(cx - cr, size * 0.75f, cr * 2, cr * 1.6f));

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}
