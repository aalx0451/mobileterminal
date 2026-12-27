#import <UIKit/UIKit.h>
#import <stdint.h>

@interface TerminalTheme : NSObject

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, strong, readonly) UIColor *background;
@property (nonatomic, strong, readonly) UIColor *foreground;
@property (nonatomic, strong, readonly) UIColor *cursor;
@property (nonatomic, strong, readonly) UIColor *cursorText;
@property (nonatomic, strong, readonly) UIColor *selection;
@property (nonatomic, assign, readonly) BOOL isDark;
@property (nonatomic, assign, readonly) BOOL isCustom;

- (UIColor *)ansiColorAtIndex:(int)index;
- (uint32_t)ansiRGBAtIndex:(int)index;
- (uint32_t)foregroundRGB;
- (uint32_t)backgroundRGB;
- (uint32_t)cursorRGB;

+ (instancetype)themeFromDictionary:(NSDictionary *)dict fallbackName:(NSString *)fallbackName;
+ (NSString *)importTerminalThemeAtURL:(NSURL *)url error:(NSString **)outError;
+ (NSArray *)allThemes;
+ (void)reloadCustomThemes;
+ (TerminalTheme *)themeAtIndex:(NSInteger)index;
+ (NSInteger)indexOfThemeNamed:(NSString *)name;
+ (uint32_t)xterm256RGBAtIndex:(int)index;
+ (void)rgbFromColorCode:(uint32_t)rgb r:(uint8_t *)r g:(uint8_t *)g b:(uint8_t *)b;
+ (UIColor *)colorFromRGB:(uint32_t)rgb;

@end
