/*
 * Copyright (C) 2008-2010 MobileTerminal contributors
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-26
 */

#import <UIKit/UIKit.h>
#import "AppDelegate.h"
#import "Settings.h"
#include <signal.h>

int main(int argc, char *argv[]) {
    @autoreleasepool {
        signal(SIGPIPE, SIG_IGN);
        if (argc >= 2) {
            NSMutableArray *parts = [NSMutableArray array];
            for (int i = 1; i < argc; i++) {
                NSString *arg = [NSString stringWithUTF8String:argv[i]];
                if (arg && ![arg hasPrefix:@"--launchedFromSB"]) {
                    [parts addObject:arg];
                }
            }
            if ([parts count] > 0) {
                [AppSettings sharedSettings].launchArgs = [parts componentsJoinedByString:@" "];
            }
        }
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
