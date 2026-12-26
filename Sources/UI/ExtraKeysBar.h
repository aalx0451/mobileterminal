#import <UIKit/UIKit.h>
#import "vt_term.h"

@class ExtraKeysBar;

@protocol ExtraKeysBarDelegate <NSObject>
- (void)extraKeysBar:(ExtraKeysBar *)bar didPressKey:(vt_key_t)key;
- (void)extraKeysBar:(ExtraKeysBar *)bar didPressText:(NSString *)text;
- (void)extraKeysBar:(ExtraKeysBar *)bar ctrlChanged:(BOOL)active;
- (void)extraKeysBar:(ExtraKeysBar *)bar altChanged:(BOOL)active;
@end

@interface ExtraKeysBar : UIView <UIInputViewAudioFeedback>

@property (nonatomic, weak) id<ExtraKeysBarDelegate> delegate;
@property (nonatomic, assign) BOOL ctrlActive;
@property (nonatomic, assign) BOOL altActive;
@property (nonatomic, assign) BOOL ctrlLocked;
@property (nonatomic, assign) BOOL altLocked;

- (void)reloadKeyLayout;
- (void)consumeOneShotModifiers;
- (void)resetModifiers;

@end
