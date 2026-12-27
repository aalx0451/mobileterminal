/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import "Themes.h"
#import "vt_term.h"
#include <stdio.h>
#include <string.h>

static NSString *gThemesDir = nil;
static NSMutableArray *gAllThemes = nil;

@interface TerminalTheme ()
{
    uint32_t _ansi[16];
    uint32_t _fgRGB;
    uint32_t _bgRGB;
    uint32_t _cursorRGB;
    uint32_t _cursorTextRGB;
    UIColor *_ansiCache[16];
}
@end

static UIColor *ColorFromHex(uint32_t rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0f
                           green:((rgb >> 8) & 0xFF) / 255.0f
                            blue:(rgb & 0xFF) / 255.0f
                           alpha:alpha];
}

static BOOL ParseHexString(id obj, uint32_t *outRGB) {
    if (![obj isKindOfClass:[NSString class]]) return NO;
    NSString *s = [(NSString *)obj stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([s hasPrefix:@"#"]) s = [s substringFromIndex:1];
    else if ([s hasPrefix:@"0x"] || [s hasPrefix:@"0X"]) s = [s substringFromIndex:2];
    if ([s length] == 3) {
        s = [NSString stringWithFormat:@"%C%C%C%C%C%C",
             [s characterAtIndex:0], [s characterAtIndex:0],
             [s characterAtIndex:1], [s characterAtIndex:1],
             [s characterAtIndex:2], [s characterAtIndex:2]];
    }
    if ([s length] != 6) return NO;
    unsigned int val = 0;
    NSScanner *sc = [NSScanner scannerWithString:s];
    if (![sc scanHexInt:&val] || ![sc isAtEnd]) return NO;
    if (outRGB) *outRGB = (uint32_t)(val & 0xFFFFFFu);
    return YES;
}

static const uint32_t kStdAnsi[16] = {
    0x000000, 0x990000, 0x00a600, 0x999900, 0x0000b2, 0xb200b2, 0x00a6b2, 0xbfbfbf,
    0x666666, 0xe50000, 0x00d900, 0xe5e500, 0x0000ff, 0xe500e5, 0x00e5e5, 0xe5e5e5
};

static BOOL ParseNSColorArchive(id obj, uint32_t *outRGB) {
    if (![obj isKindOfClass:[NSData class]]) return NO;
    id plist = [NSPropertyListSerialization propertyListWithData:(NSData *)obj
                                                         options:NSPropertyListImmutable
                                                          format:NULL
                                                           error:nil];
    if (![plist isKindOfClass:[NSDictionary class]]) return NO;
    NSArray *objects = [(NSDictionary *)plist objectForKey:@"$objects"];
    if (![objects isKindOfClass:[NSArray class]]) return NO;

    for (id item in objects) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *d = (NSDictionary *)item;
        NSData *rgbData = [d objectForKey:@"NSRGB"];
        if ([rgbData isKindOfClass:[NSData class]] && [rgbData length] > 0) {
            NSString *str = [[NSString alloc] initWithData:rgbData encoding:NSASCIIStringEncoding];
            if (str) {
                float r = 0, g = 0, b = 0;
                if (sscanf([str UTF8String], "%f %f %f", &r, &g, &b) == 3) {
                    int ri = (int)(fmaxf(0.0f, fminf(1.0f, r)) * 255.0f + 0.5f);
                    int gi = (int)(fmaxf(0.0f, fminf(1.0f, g)) * 255.0f + 0.5f);
                    int bi = (int)(fmaxf(0.0f, fminf(1.0f, b)) * 255.0f + 0.5f);
                    if (outRGB) *outRGB = (uint32_t)((ri << 16) | (gi << 8) | bi);
                    return YES;
                }
            }
        }
        NSData *whiteData = [d objectForKey:@"NSWhite"];
        if ([whiteData isKindOfClass:[NSData class]] && [whiteData length] > 0) {
            NSString *str = [[NSString alloc] initWithData:whiteData encoding:NSASCIIStringEncoding];
            if (str) {
                float w = 0;
                if (sscanf([str UTF8String], "%f", &w) == 1) {
                    int wi = (int)(fmaxf(0.0f, fminf(1.0f, w)) * 255.0f + 0.5f);
                    if (outRGB) *outRGB = (uint32_t)((wi << 16) | (wi << 8) | wi);
                    return YES;
                }
            }
        }
    }
    return NO;
}

static uint32_t Xterm256RGB(int idx) {
    if (idx < 16) return 0;
    if (idx < 232) {
        int i = idx - 16;
        int ri = i / 36;
        int gi = (i % 36) / 6;
        int bi = i % 6;
        uint32_t r = ri ? (uint32_t)(ri * 40 + 55) : 0;
        uint32_t g = gi ? (uint32_t)(gi * 40 + 55) : 0;
        uint32_t b = bi ? (uint32_t)(bi * 40 + 55) : 0;
        return (r << 16) | (g << 8) | b;
    }
    uint32_t v = (uint32_t)((idx - 232) * 10 + 8);
    return (v << 16) | (v << 8) | v;
}

static BOOL RGBIsDark(uint32_t rgb) {
    float r = ((rgb >> 16) & 0xFF) / 255.0f;
    float g = ((rgb >> 8) & 0xFF) / 255.0f;
    float b = (rgb & 0xFF) / 255.0f;
    return (0.299f * r + 0.587f * g + 0.114f * b) < 0.5f;
}

@implementation TerminalTheme

- (instancetype)initWithName:(NSString *)name
                          bg:(uint32_t)bg
                          fg:(uint32_t)fg
                      cursor:(uint32_t)cursor
                  cursorText:(uint32_t)cursorText
                   selection:(uint32_t)sel
                  hasCustomS:(BOOL)hasCustomS
                        dark:(BOOL)dark
                        ansi:(const uint32_t[16])ansi {
    self = [super init];
    if (self) {
        _name = [name copy];
        _bgRGB = bg;
        _fgRGB = fg;
        _cursorRGB = cursor;
        _cursorTextRGB = cursorText;
        _isDark = dark;
        _background = ColorFromHex(bg, 1.0f);
        _foreground = ColorFromHex(fg, 1.0f);
        _cursor = ColorFromHex(cursor, 1.0f);
        _cursorText = ColorFromHex(cursorText, 1.0f);
        if (hasCustomS) {
            _selection = ColorFromHex(sel, 0.45f);
        } else {
            _selection = dark
                ? [UIColor colorWithRed:0.25f green:0.48f blue:0.85f alpha:0.45f]
                : [UIColor colorWithRed:0.20f green:0.45f blue:0.90f alpha:0.28f];
        }
        for (int i = 0; i < 16; i++) {
            _ansi[i] = ansi[i];
            _ansiCache[i] = ColorFromHex(ansi[i], 1.0f);
        }
    }
    return self;
}

+ (instancetype)themeFromDictionary:(NSDictionary *)dict fallbackName:(NSString *)fallbackName {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    uint32_t bg = 0xffffff, fg = 0x000000, cur = 0x929292, curTxt = 0xffffff, sel = 0;
    BOOL hasSel = ParseHexString([dict objectForKey:@"selection"], &sel);
    ParseHexString([dict objectForKey:@"background"], &bg);
    ParseHexString([dict objectForKey:@"foreground"], &fg);
    if (!ParseHexString([dict objectForKey:@"cursor"], &cur)) cur = fg;
    if (!ParseHexString([dict objectForKey:@"cursorText"], &curTxt)) curTxt = bg;

    uint32_t ansi[16];
    memcpy(ansi, kStdAnsi, sizeof(ansi));
    id arr = [dict objectForKey:@"colors"];
    if ([arr isKindOfClass:[NSArray class]]) {
        NSUInteger n = MIN((NSUInteger)16, [(NSArray *)arr count]);
        for (NSUInteger i = 0; i < n; i++) {
            ParseHexString([(NSArray *)arr objectAtIndex:i], &ansi[i]);
        }
    }
    id darkObj = [dict objectForKey:@"isDark"];
    BOOL dark = [darkObj respondsToSelector:@selector(boolValue)] ? [darkObj boolValue] : RGBIsDark(bg);
    NSString *name = [dict objectForKey:@"name"];
    if (![name isKindOfClass:[NSString class]] || [name length] == 0) name = fallbackName;
    if (!name || [name length] == 0) name = @"Custom Theme";

    return [[TerminalTheme alloc] initWithName:name bg:bg fg:fg cursor:cur cursorText:curTxt
                                     selection:sel hasCustomS:hasSel dark:dark ansi:ansi];
}

+ (instancetype)themeFromTerminalPlist:(NSDictionary *)dict fallbackName:(NSString *)fallbackName {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    uint32_t bg = 0xffffff, fg = 0x000000, cur = 0x929292, sel = 0;
    BOOL hasSel = ParseNSColorArchive([dict objectForKey:@"SelectionColor"], &sel);
    ParseNSColorArchive([dict objectForKey:@"BackgroundColor"], &bg);
    ParseNSColorArchive([dict objectForKey:@"TextColor"], &fg);
    if (!ParseNSColorArchive([dict objectForKey:@"CursorColor"], &cur)) cur = fg;

    uint32_t ansi[16];
    memcpy(ansi, kStdAnsi, sizeof(ansi));
    static const char *const keys[16] = {
        "ANSIBlackColor",       "ANSIRedColor",         "ANSIGreenColor",       "ANSIYellowColor",
        "ANSIBlueColor",        "ANSIMagentaColor",     "ANSICyanColor",        "ANSIWhiteColor",
        "ANSIBrightBlackColor", "ANSIBrightRedColor",   "ANSIBrightGreenColor", "ANSIBrightYellowColor",
        "ANSIBrightBlueColor",  "ANSIBrightMagentaColor","ANSIBrightCyanColor", "ANSIBrightWhiteColor",
    };
    for (int i = 0; i < 16; i++) {
        NSString *k = [NSString stringWithUTF8String:keys[i]];
        ParseNSColorArchive([dict objectForKey:k], &ansi[i]);
    }

    BOOL dark = RGBIsDark(bg);
    NSString *name = [dict objectForKey:@"name"];
    if (![name isKindOfClass:[NSString class]] || [name length] == 0) name = fallbackName;
    if (!name || [name length] == 0) name = @"Custom Theme";

    return [[TerminalTheme alloc] initWithName:name bg:bg fg:fg cursor:cur cursorText:bg
                                     selection:sel hasCustomS:hasSel dark:dark ansi:ansi];
}

- (UIColor *)ansiColorAtIndex:(int)index {
    if (index < 0 || index >= 16) return _foreground;
    return _ansiCache[index];
}

- (uint32_t)ansiRGBAtIndex:(int)index {
    if (index < 0 || index >= 16) return _fgRGB;
    return _ansi[index];
}

- (uint32_t)foregroundRGB { return _fgRGB; }
- (uint32_t)backgroundRGB { return _bgRGB; }
- (uint32_t)cursorRGB { return _cursorRGB; }

static uint32_t RandomPastelRGB(void) {
    float h = (float)arc4random_uniform(360) / 60.0f;
    float s = 0.08f + (float)arc4random_uniform(15) / 100.0f;
    float v = 0.90f + (float)arc4random_uniform(9) / 100.0f;
    int hi = (int)h % 6;
    float f = h - (float)((int)h);
    float p = v * (1.0f - s);
    float q = v * (1.0f - f * s);
    float t = v * (1.0f - (1.0f - f) * s);
    float r = v, g = t, b = p;
    switch (hi) {
        case 1: r = q; g = v; b = p; break;
        case 2: r = p; g = v; b = t; break;
        case 3: r = p; g = q; b = v; break;
        case 4: r = t; g = p; b = v; break;
        case 5: r = v; g = p; b = q; break;
        default: break;
    }
    uint32_t ri = (uint32_t)(r * 255.0f + 0.5f);
    uint32_t gi = (uint32_t)(g * 255.0f + 0.5f);
    uint32_t bi = (uint32_t)(b * 255.0f + 0.5f);
    return (ri << 16) | (gi << 8) | bi;
}

+ (NSArray *)builtInThemes {
    const uint32_t basicAnsi[16] = {
        0x000000, 0xc91b00, 0x00c200, 0xc7c400, 0x0225c7, 0xca30c7, 0x00c5c7, 0xc7c7c7,
        0x686868, 0xff6e67, 0x5ffa68, 0xfffc67, 0x6871ff, 0xff77ff, 0x60fdff, 0xffffff
    };
    const uint32_t grassAnsi[16] = {
        0x000000, 0xbb0000, 0x00bb00, 0xbbbb00, 0x0000bb, 0xbb00bb, 0x00bbbb, 0xbbbbbb,
        0x555555, 0xff5555, 0x55ff55, 0xffff55, 0x5555ff, 0xff55ff, 0x55ffff, 0xffffff
    };
    const uint32_t manAnsi[16] = {
        0x000000, 0xcc0000, 0x00a600, 0x999900, 0x0000b2, 0xb200b2, 0x00a6b2, 0xcccccc,
        0x666666, 0xe50000, 0x00d900, 0xe5e500, 0x0000ff, 0xe500e5, 0x00e5e5, 0xe5e5e5
    };
    const uint32_t redSandsAnsi[16] = {
        0x000000, 0xff3f00, 0x00bb00, 0xe7b000, 0x0072ff, 0xbb00bb, 0x00bbbb, 0xbbbbbb,
        0x555555, 0xbb0000, 0x00bb00, 0xe7b000, 0x0072ff, 0xff55ff, 0x55ffff, 0xffffff
    };
    uint32_t solidBg = RandomPastelRGB();

    return @[
        [[TerminalTheme alloc] initWithName:@"Basic"          bg:0xffffff fg:0x000000 cursor:0x929292 cursorText:0xffffff selection:0xb5d5ff hasCustomS:YES dark:NO  ansi:basicAnsi],
        [[TerminalTheme alloc] initWithName:@"Grass"          bg:0x13773d fg:0xfff0a5 cursor:0x8c2800 cursorText:0xfff0a5 selection:0xb64926 hasCustomS:YES dark:YES ansi:grassAnsi],
        [[TerminalTheme alloc] initWithName:@"Homebrew"       bg:0x000000 fg:0x28fe14 cursor:0x38fe27 cursorText:0x000000 selection:0x0900e9 hasCustomS:YES dark:YES ansi:kStdAnsi],
        [[TerminalTheme alloc] initWithName:@"Man Page"       bg:0xfef49c fg:0x000000 cursor:0x7f7f7f cursorText:0xfef49c selection:0xbfb875 hasCustomS:YES dark:NO  ansi:manAnsi],
        [[TerminalTheme alloc] initWithName:@"Novel"          bg:0xdfdbc3 fg:0x3b2322 cursor:0x73635a cursorText:0xdfdbc3 selection:0xa4a390 hasCustomS:YES dark:NO  ansi:basicAnsi],
        [[TerminalTheme alloc] initWithName:@"Ocean"          bg:0x224fbc fg:0xffffff cursor:0x9ec0ff cursorText:0x224fbc selection:0x216dff hasCustomS:YES dark:YES ansi:kStdAnsi],
        [[TerminalTheme alloc] initWithName:@"Pro"            bg:0x000000 fg:0xf2f2f2 cursor:0x8e8e93 cursorText:0x000000 selection:0x414141 hasCustomS:YES dark:YES ansi:kStdAnsi],
        [[TerminalTheme alloc] initWithName:@"Red Sands"      bg:0x7a251e fg:0xd7c9a7 cursor:0xffffff cursorText:0x7a251e selection:0x3d1916 hasCustomS:YES dark:YES ansi:redSandsAnsi],
        [[TerminalTheme alloc] initWithName:@"Silver Aerogel" bg:0xc0c0c0 fg:0x000000 cursor:0xd9d9d9 cursorText:0x000000 selection:0x656c78 hasCustomS:YES dark:NO  ansi:basicAnsi],
        [[TerminalTheme alloc] initWithName:@"Solid Colors"   bg:solidBg  fg:0x000000 cursor:0x7f7f7f cursorText:solidBg  selection:0xb5d5ff hasCustomS:YES dark:NO  ansi:basicAnsi],
    ];
}

+ (void)setCustomThemesDirectory:(NSString *)dir {
    gThemesDir = (dir && [dir length] > 0) ? [dir copy] : nil;
}

+ (NSString *)customThemesDirectory {
    if (gThemesDir && [gThemesDir length] > 0) return gThemesDir;
    return @"/var/mobileterm/themes";
}

+ (NSString *)importTerminalThemeAtURL:(NSURL *)url error:(NSString **)outError {
    if (!url || ![url isFileURL]) {
        if (outError) *outError = @"invalid url";
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data || [data length] == 0) {
        if (outError) *outError = @"empty file";
        return nil;
    }
    id obj = [NSPropertyListSerialization propertyListWithData:data
                                                       options:NSPropertyListImmutable
                                                        format:NULL
                                                         error:nil];
    if (![obj isKindOfClass:[NSDictionary class]]) {
        if (outError) *outError = @"invalid plist";
        return nil;
    }
    NSString *fallback = [[url lastPathComponent] stringByDeletingPathExtension];
    TerminalTheme *t = [self themeFromTerminalPlist:(NSDictionary *)obj fallbackName:fallback];
    if (!t) {
        if (outError) *outError = @"invalid theme";
        return nil;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [self customThemesDirectory];
    if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]) {
        dir = @"/var/mobile/Library/MobileTerminal/themes";
        if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]) {
            if (outError) *outError = @"cannot create themes dir";
            return nil;
        }
    }

    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/\\:"];
    NSString *base = [[t.name componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
    base = [base stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([base length] == 0) base = [fallback length] ? fallback : @"Imported";
    NSString *dest = [dir stringByAppendingPathComponent:[base stringByAppendingPathExtension:@"terminal"]];

    NSError *werr = nil;
    if (![data writeToFile:dest options:NSDataWritingAtomic error:&werr]) {
        if (outError) *outError = [werr localizedDescription] ?: @"write failed";
        return nil;
    }

    [self reloadCustomThemes];
    return t.name;
}

+ (void)reloadCustomThemes {
    NSMutableArray *list = [NSMutableArray arrayWithArray:[self builtInThemes]];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *primary = [self customThemesDirectory];
    NSString *dir = [fm fileExistsAtPath:primary]
        ? primary
        : @"/var/mobile/Library/MobileTerminal/themes";
    NSArray *files = [[fm contentsOfDirectoryAtPath:dir error:nil]
                      sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    for (NSString *fn in files) {
        NSString *ext = [[fn pathExtension] lowercaseString];
        NSString *path = [dir stringByAppendingPathComponent:fn];
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (!data) continue;

        TerminalTheme *t = nil;
        NSString *fallback = [fn stringByDeletingPathExtension];
        if ([ext isEqualToString:@"json"]) {
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([obj isKindOfClass:[NSDictionary class]]) {
                t = [self themeFromDictionary:obj fallbackName:fallback];
            }
        } else if ([ext isEqualToString:@"terminal"]) {
            id obj = [NSPropertyListSerialization propertyListWithData:data
                                                               options:NSPropertyListImmutable
                                                                format:NULL
                                                                 error:nil];
            if ([obj isKindOfClass:[NSDictionary class]]) {
                t = [self themeFromTerminalPlist:obj fallbackName:fallback];
            }
        }

        if (t) {
            NSUInteger existing = [list indexOfObjectPassingTest:^BOOL(TerminalTheme *it, NSUInteger idx, BOOL *stop) {
                return [it.name caseInsensitiveCompare:t.name] == NSOrderedSame;
            }];
            if (existing != NSNotFound) [list replaceObjectAtIndex:existing withObject:t];
            else [list addObject:t];
        }
    }
    gAllThemes = list;
}

+ (NSArray *)allThemes {
    if (!gAllThemes) [self reloadCustomThemes];
    return gAllThemes;
}

+ (TerminalTheme *)themeAtIndex:(NSInteger)index {
    NSArray *all = [self allThemes];
    if (index < 0 || index >= (NSInteger)[all count]) index = 0;
    return [all objectAtIndex:(NSUInteger)index];
}

+ (NSInteger)indexOfThemeNamed:(NSString *)name {
    if (!name || [name length] == 0) return -1;
    NSArray *all = [self allThemes];
    for (NSUInteger i = 0; i < [all count]; i++) {
        TerminalTheme *t = [all objectAtIndex:i];
        if ([t.name caseInsensitiveCompare:name] == NSOrderedSame) return (NSInteger)i;
    }
    return -1;
}

+ (uint32_t)xterm256RGBAtIndex:(int)index {
    return Xterm256RGB(index);
}

+ (void)rgbFromColorCode:(uint32_t)rgb r:(uint8_t *)r g:(uint8_t *)g b:(uint8_t *)b {
    if (r) *r = (uint8_t)((rgb >> 16) & 0xFF);
    if (g) *g = (uint8_t)((rgb >> 8) & 0xFF);
    if (b) *b = (uint8_t)(rgb & 0xFF);
}

@end
