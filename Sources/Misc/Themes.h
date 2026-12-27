/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import <UIKit/UIKit.h>
#import <stdint.h>

@interface TerminalTheme : NSObject

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, strong, readonly) UIColor *background;
@property (nonatomic, strong, readonly) UIColor *foreground;
@property (nonatomic, strong, readonly) UIColor *cursor;
@property (nonatomic, strong, readonly) UIColor *cursorText;
@property (nonatomic, strong, readonly) UIColor *selection;
@property (nonatomic, assign, readonly) BOOL isDark;

- (UIColor *)ansiColorAtIndex:(int)index;
- (uint32_t)ansiRGBAtIndex:(int)index;
- (uint32_t)foregroundRGB;
- (uint32_t)backgroundRGB;
- (uint32_t)cursorRGB;

+ (NSString *)importTerminalThemeAtURL:(NSURL *)url error:(NSString **)outError;
+ (void)setCustomThemesDirectory:(NSString *)dir;
+ (NSArray *)allThemes;
+ (void)reloadCustomThemes;
+ (TerminalTheme *)themeAtIndex:(NSInteger)index;
+ (NSInteger)indexOfThemeNamed:(NSString *)name;
+ (uint32_t)xterm256RGBAtIndex:(int)index;
+ (void)rgbFromColorCode:(uint32_t)rgb r:(uint8_t *)r g:(uint8_t *)g b:(uint8_t *)b;

@end
