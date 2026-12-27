/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import <UIKit/UIKit.h>

@interface RootViewController : UIViewController

- (void)closeAllSessions;
- (void)stopControlServer;
- (void)refreshActiveView;
- (void)setApplicationFocused:(BOOL)focused;
- (void)applyAllSettings;
- (void)handleImportedThemeURL:(NSURL *)url;

@end
