/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import <UIKit/UIKit.h>
#include <math.h>

#if CGFLOAT_IS_DOUBLE
#define CGFabs(x)  fabs(x)
#define CGFloor(x) floor(x)
#define CGCeil(x)  ceil(x)
#else
#define CGFabs(x)  fabsf(x)
#define CGFloor(x) floorf(x)
#define CGCeil(x)  ceilf(x)
#endif

@interface SkeuoBarView : UIView
@property (nonatomic, assign) BOOL isDark;
@property (nonatomic, assign) BOOL topBevel;
@property (nonatomic, assign) BOOL bottomBevel;
@end

@interface SkeuoKeyButton : UIButton
@property (nonatomic, assign) BOOL isDark;
@property (nonatomic, assign) BOOL stickyActive;
@end

@interface SkeuoHUD : NSObject
+ (void)showInView:(UIView *)parent text:(NSString *)text duration:(NSTimeInterval)duration;
+ (void)showInView:(UIView *)parent title:(NSString *)title message:(NSString *)message duration:(NSTimeInterval)duration;
+ (void)showInView:(UIView *)parent icon:(UIImage *)icon duration:(NSTimeInterval)duration;
@end

UIImage *SkeuoIconPlus(CGFloat size, UIColor *color, UIColor *shadow);
UIImage *SkeuoIconGear(CGFloat size, UIColor *color, UIColor *shadow);
UIImage *SkeuoIconClose(CGFloat size, UIColor *color);
UIImage *SkeuoIconDownArrow(CGFloat size, UIColor *color);
UIImage *SkeuoIconBell(CGFloat size, UIColor *color);
