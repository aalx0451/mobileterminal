/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import <UIKit/UIKit.h>
#import "TerminalSession.h"
#import "ExtraKeysBar.h"

@class TerminalView;

@protocol TerminalViewDelegate <NSObject>
@optional
- (void)terminalViewDidUpdateModifiers:(TerminalView *)view;
- (void)terminalViewRequestNextTab:(TerminalView *)view;
- (void)terminalViewRequestPrevTab:(TerminalView *)view;
- (void)terminalViewDidChangeFontSize:(TerminalView *)view;
- (void)terminalView:(TerminalView *)view openFileURL:(NSURL *)url;
- (void)terminalView:(TerminalView *)view openManPage:(NSString *)page section:(NSString *)section;
@end

@interface TerminalView : UIView <UIKeyInput, UITextInputTraits, ExtraKeysBarDelegate>

@property (nonatomic, weak) id<TerminalViewDelegate> delegate;
@property (nonatomic, strong) TerminalSession *session;
@property (nonatomic, strong) ExtraKeysBar *extraKeysBar;
@property (nonatomic, assign) BOOL ctrlActive;
@property (nonatomic, assign) BOOL altActive;

- (void)applySettings;
- (void)reloadKeyLayout;
- (void)estimatedCols:(int *)outCols rows:(int *)outRows;
- (void)recalculateGridAndResizePty;
- (void)triggerVisualBell;
- (void)refreshDisplay;
- (void)scrollToBottom;
- (void)updateExitBanner;
- (void)resetSelection;

@end
