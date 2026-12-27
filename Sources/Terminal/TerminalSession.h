/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "vt_term.h"

@class TerminalSession;
@class TerminalTheme;

@protocol TerminalSessionDelegate <NSObject>
@optional
- (void)terminalSessionNeedsRedraw:(TerminalSession *)session;
- (void)terminalSessionTitleChanged:(TerminalSession *)session title:(NSString *)title;
- (void)terminalSessionBell:(TerminalSession *)session;
- (void)terminalSessionDidExit:(TerminalSession *)session status:(int)status;
- (void)terminalSessionProgressChanged:(TerminalSession *)session state:(int)state progress:(int)progress;
- (void)terminalSession:(TerminalSession *)session
requestClipboardReadForSelection:(char)selection
               decision:(void (^)(BOOL allow))decision;
@end

@interface TerminalSession : NSObject

@property (nonatomic, weak) id<TerminalSessionDelegate> delegate;
@property (nonatomic, assign, readonly) int tabId;
@property (nonatomic, assign, readonly) vt_term_t *vt;
@property (nonatomic, assign, readonly) BOOL running;
@property (nonatomic, assign, readonly) BOOL hasExited;
@property (nonatomic, assign, readonly) int exitStatus;
@property (nonatomic, assign, readonly) BOOL hasUnreadBell;
@property (nonatomic, assign, readonly) int progressState;
@property (nonatomic, assign, readonly) int progressValue;
@property (nonatomic, assign, readonly) pid_t childPid;
@property (nonatomic, copy, readonly) NSString *oscTitle;
@property (nonatomic, copy, readonly) NSString *displayTitle;
@property (nonatomic, copy, readonly) NSString *foregroundProcess;
@property (nonatomic, copy, readonly) NSString *cwd;
@property (nonatomic, copy) NSString *overrideTitle;
@property (nonatomic, copy) NSString *themeName;
@property (nonatomic, copy) NSArray *directArgv;
@property (nonatomic, assign) BOOL formatManOverstrike;
@property (nonatomic, assign) BOOL scrollToTopOnExit;

@property (nonatomic, assign, readonly) NSUInteger paletteVersion;
@property (nonatomic, assign, readonly) uint32_t *paletteOverrides;
@property (nonatomic, assign, readonly) BOOL *hasPaletteOverrides;
@property (nonatomic, assign, readonly) uint32_t fgOverride;
@property (nonatomic, assign, readonly) BOOL hasFgOverride;
@property (nonatomic, assign, readonly) uint32_t bgOverride;
@property (nonatomic, assign, readonly) BOOL hasBgOverride;
@property (nonatomic, assign, readonly) uint32_t cursorOverride;
@property (nonatomic, assign, readonly) BOOL hasCursorOverride;

- (instancetype)initWithTabId:(int)tabId
                         cols:(int)cols
                         rows:(int)rows
                scrollbackMax:(int)scrollbackMax
               initialCommand:(NSString *)cmd
                   initialCwd:(NSString *)cwd;
- (void)start;
- (void)restart;
- (void)close;
- (void)clearUnreadBell;
- (void)refreshSmartTitle;
- (NSString *)runningForegroundProcessName;
- (void)resizeCols:(int)cols rows:(int)rows pixelWidth:(int)pxW pixelHeight:(int)pxH;
- (void)writeBytes:(const char *)bytes length:(size_t)len;
- (void)writeString:(NSString *)str;
- (void)sendPasteString:(NSString *)str;
- (void)sendKey:(vt_key_t)key mods:(unsigned)mods;
- (void)sendMouseEvent:(vt_mouse_event_t)ev button:(int)button col:(int)col row:(int)row mods:(unsigned)mods;
- (void)sendFocusEvent:(BOOL)focused;
- (NSString *)linkURIAtId:(uint16_t)linkId;
- (NSInteger)effectiveThemeIndex;
- (void)setScrollbackMax:(int)scrollbackMax;
- (NSString *)extractPlainTextFromRow:(int)startRow col:(int)startCol
                                toRow:(int)endRow col:(int)endCol;
- (NSString *)extractScreenText;
- (NSString *)extractAllText;

@end
