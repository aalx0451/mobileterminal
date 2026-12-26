#import <UIKit/UIKit.h>

@interface SkeuoBarView : UIView
@property (nonatomic, assign) BOOL isDark;
@property (nonatomic, assign) BOOL topBevel;
@property (nonatomic, assign) BOOL bottomBevel;
@end

@interface SkeuoKeyButton : UIButton
@property (nonatomic, assign) BOOL isDark;
@property (nonatomic, assign) BOOL stickyActive;
@end

@interface SkeuoHUD : NSObject
+ (void)showInView:(UIView *)parent text:(NSString *)text duration:(NSTimeInterval)duration;
+ (void)showInView:(UIView *)parent title:(NSString *)title message:(NSString *)message duration:(NSTimeInterval)duration;
+ (void)showInView:(UIView *)parent icon:(UIImage *)icon duration:(NSTimeInterval)duration;
@end

UIImage *SkeuoIconPlus(CGFloat size, UIColor *color, UIColor *shadow);
UIImage *SkeuoIconGear(CGFloat size, UIColor *color, UIColor *shadow);
UIImage *SkeuoIconClose(CGFloat size, UIColor *color);
UIImage *SkeuoIconDownArrow(CGFloat size, UIColor *color);
UIImage *SkeuoIconBell(CGFloat size, UIColor *color);
