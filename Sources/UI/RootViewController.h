#import <UIKit/UIKit.h>

@interface RootViewController : UIViewController

- (void)closeAllSessions;
- (void)stopControlServer;
- (void)refreshActiveView;
- (void)setApplicationFocused:(BOOL)focused;
- (void)applyAllSettings;
- (void)handleImportedThemeURL:(NSURL *)url;

@end
