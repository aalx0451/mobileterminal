/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-26
 */

#import <Foundation/Foundation.h>

@protocol ControlServerDelegate <NSObject>
- (NSDictionary *)controlHandleCommand:(NSDictionary *)request;
@end

@interface ControlServer : NSObject

@property (nonatomic, weak) id<ControlServerDelegate> delegate;
@property (nonatomic, assign, readonly) BOOL running;

- (BOOL)startAtPath:(NSString *)socketPath;
- (void)stop;

@end
