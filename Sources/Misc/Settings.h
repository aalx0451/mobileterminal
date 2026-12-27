/*
 * Copyright (C) 2008-2010 MobileTerminal contributors
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

extern NSString *const kAppSettingsDidReloadNotification;

typedef NS_ENUM(NSInteger, BellMode) {
    BellModeOff = 0,
    BellModeVisual = 1,
    BellModeSound = 2,
    BellModeBadge = 3,
};

typedef NS_ENUM(NSInteger, ClipboardReadMode) {
    ClipboardReadAsk = 0,
    ClipboardReadAllow = 1,
    ClipboardReadDeny = 2,
};

typedef NS_ENUM(NSInteger, ExitAction) {
    ExitActionLine = 0,
    ExitActionBanner = 1,
    ExitActionNone = 2,
    ExitActionClose = 3,
};

typedef NS_ENUM(NSInteger, TabBarThemeMode) {
    TabBarThemeAdaptive = 0,
    TabBarThemeDark = 1,
    TabBarThemeLight = 2,
    TabBarThemeAdaptiveDark = 3,
    TabBarThemeAdaptiveLight = 4,
};

@interface AppSettings : NSObject

@property (nonatomic, copy) NSString *fontName;
@property (nonatomic, assign) CGFloat fontSize;
@property (nonatomic, assign) CGFloat lineSpacing;
@property (nonatomic, assign) NSInteger themeIndex;
@property (nonatomic, copy) NSString *themeName;
@property (nonatomic, assign) NSInteger cursorStyle; /* 0=block, 1=underline, 2=bar */
@property (nonatomic, assign) BOOL cursorBlink;
@property (nonatomic, assign) BOOL boldIsBright;
@property (nonatomic, assign) NSInteger scrollbackLines;
@property (nonatomic, assign) BellMode bellMode;
@property (nonatomic, assign) ClipboardReadMode clipboardReadMode;
@property (nonatomic, assign) ExitAction exitAction;
@property (nonatomic, assign) TabBarThemeMode tabBarThemeMode;
@property (nonatomic, assign) BOOL showTabBar;
@property (nonatomic, assign) BOOL showExtraKeys;
@property (nonatomic, assign) BOOL pinchToZoom;
@property (nonatomic, copy) NSString *loginUser;
@property (nonatomic, copy) NSString *launchArgs;
@property (nonatomic, copy, readonly) NSString *activeConfigDir;
@property (nonatomic, copy, readonly) NSString *activeSocketPath;
@property (nonatomic, strong, readonly) NSArray *customKeyDefs;
@property (nonatomic, assign, readonly) NSInteger loadedCustomFontCount;

+ (instancetype)sharedSettings;
- (void)ensureConfigDirectory;
- (void)ensureConfigFilesInBackground;
- (void)startWatchingConfigDirectory;
- (void)reloadAll;
- (void)save;
- (void)resetToDefaults;
+ (NSArray *)availableMonospaceFonts;

@end
