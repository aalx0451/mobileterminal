#import "Settings.h"
#import "Themes.h"
#import <CoreText/CoreText.h>
#import <UIKit/UIKit.h>
#include <fcntl.h>
#include <unistd.h>

static NSString *const kMobileTermBaseDir    = @"/var/mobileterm";
static NSString *const kMobileTermConfigPath = @"/var/mobileterm/config.json";
static NSString *const kMobileTermFontsDir   = @"/var/mobileterm/fonts";
static NSString *const kMobileTermKeysPath   = @"/var/mobileterm/keys.json";
static NSString *const kMobileTermSocketPath = @"/var/mobileterm/control.sock";

NSString *const kAppSettingsDidReloadNotification = @"AppSettingsDidReloadNotification";

static NSString *const kFallbackBaseDir = @"/var/mobile/Library/MobileTerminal";

static NSMutableSet *gRegisteredFontURLs = nil;
static NSArray *gCachedMonoFonts = nil;

@interface AppSettings ()
{
    NSString *_activeConfigDir;
    NSString *_activeConfigPath;
    NSString *_activeThemesDir;
    NSString *_activeFontsDir;
    NSString *_activeKeysPath;
    NSString *_activeSocketPath;
    BOOL _customFontsScanned;
    BOOL _customThemesScanned;

    NSMutableArray *_watchSources;
    BOOL _reloadPending;
    NSTimeInterval _lastSelfSaveTime;
}
@end

@implementation AppSettings

- (NSString *)activeConfigDir { return _activeConfigDir ?: kMobileTermBaseDir; }
- (NSString *)activeSocketPath { return _activeSocketPath ?: kMobileTermSocketPath; }

+ (instancetype)sharedSettings {
    static AppSettings *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[AppSettings alloc] init];
    });
    return instance;
}

+ (NSString *)defaultFontName {
    if ([UIFont fontWithName:@"Courier-Bold" size:13.0f]) return @"Courier-Bold";
    if ([UIFont fontWithName:@"Courier" size:13.0f]) return @"Courier";
    return @"CourierNewPSMT";
}

+ (CGFloat)defaultFontSize {
    return (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) ? 13.5f : 11.0f;
}

- (void)resolveStoragePaths {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *attrs = @{ NSFilePosixPermissions: @(0755) };

    BOOL primaryOK = [fm fileExistsAtPath:kMobileTermBaseDir];
    if (!primaryOK) {
        primaryOK = [fm createDirectoryAtPath:kMobileTermBaseDir
                  withIntermediateDirectories:YES
                                   attributes:attrs
                                        error:nil];
    }
    if (primaryOK && ![fm isWritableFileAtPath:kMobileTermBaseDir]) {
        primaryOK = NO;
    }

    if (primaryOK) {
        _activeConfigDir = kMobileTermBaseDir;
    } else {
        [fm createDirectoryAtPath:kFallbackBaseDir
      withIntermediateDirectories:YES
                       attributes:attrs
                            error:nil];
        _activeConfigDir = kFallbackBaseDir;
    }

    _activeConfigPath = [_activeConfigDir stringByAppendingPathComponent:@"config.json"];
    _activeThemesDir  = [_activeConfigDir stringByAppendingPathComponent:@"themes"];
    _activeFontsDir   = [_activeConfigDir stringByAppendingPathComponent:@"fonts"];
    _activeKeysPath   = [_activeConfigDir stringByAppendingPathComponent:@"keys.json"];
    _activeSocketPath = [_activeConfigDir stringByAppendingPathComponent:@"control.sock"];
}

- (void)ensureConfigDirectory {
    if (!_activeConfigDir) [self resolveStoragePaths];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *attrs = @{ NSFilePosixPermissions: @(0755) };
    [fm createDirectoryAtPath:_activeConfigDir withIntermediateDirectories:YES attributes:attrs error:nil];
    [fm createDirectoryAtPath:_activeThemesDir withIntermediateDirectories:YES attributes:attrs error:nil];
    [fm createDirectoryAtPath:_activeFontsDir withIntermediateDirectories:YES attributes:attrs error:nil];
}

- (void)ensureConfigFilesInBackground {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        [self ensureConfigDirectory];
        NSFileManager *fm = [NSFileManager defaultManager];

        NSString *readmePath = [self->_activeConfigDir stringByAppendingPathComponent:@"README.txt"];
        if (![fm fileExistsAtPath:readmePath]) {
            NSString *readme =
                @"MobileTerminal configuration\n\n"
                @"config.json       preferences\n"
                @"themes/*.terminal macOS Terminal profiles\n"
                @"themes/*.json     JSON color profiles\n"
                @"fonts/            .ttf, .otf, or .ttc fonts\n"
                @"keys.json         custom extra keys\n"
                @"control.sock      socket for /usr/bin/mterm\n\n"
                @"Changes are reloaded automatically.\n";
            [readme writeToFile:readmePath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }

        if (![fm fileExistsAtPath:self->_activeConfigPath]) {
            [self save];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [self startWatchingConfigDirectory];
        });
    });
}

- (void)scheduleWatchedReload {
    if (_reloadPending) return;
    if ([NSDate timeIntervalSinceReferenceDate] - _lastSelfSaveTime < 0.6) return;
    _reloadPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        self->_reloadPending = NO;
        [self reloadAll];
        [[NSNotificationCenter defaultCenter] postNotificationName:kAppSettingsDidReloadNotification object:self];
    });
}

- (void)watchDirectory:(NSString *)dirPath {
    int fd = open([dirPath fileSystemRepresentation], O_EVTONLY);
    if (fd < 0) return;
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE,
                                                   (uintptr_t)fd,
                                                   DISPATCH_VNODE_WRITE | DISPATCH_VNODE_EXTEND | DISPATCH_VNODE_ATTRIB | DISPATCH_VNODE_RENAME,
                                                   dispatch_get_main_queue());
    if (!src) {
        close(fd);
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(src, ^{
        [weakSelf scheduleWatchedReload];
    });
    dispatch_source_set_cancel_handler(src, ^{
        close(fd);
    });
    dispatch_resume(src);
    [_watchSources addObject:src];
}

- (void)startWatchingConfigDirectory {
    if (_watchSources) return;
    [self ensureConfigDirectory];
    _watchSources = [NSMutableArray array];
    [self watchDirectory:_activeConfigDir];
    [self watchDirectory:_activeThemesDir];
    [self watchDirectory:_activeFontsDir];
}

- (void)dealloc {
    for (dispatch_source_t src in _watchSources) {
        dispatch_source_cancel(src);
    }
}

- (void)registerCustomFonts {
    if (!gRegisteredFontURLs) gRegisteredFontURLs = [NSMutableSet set];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = [fm contentsOfDirectoryAtPath:_activeFontsDir error:nil];
    NSInteger count = 0;
    for (NSString *fn in files) {
        NSString *ext = [[fn pathExtension] lowercaseString];
        if (![ext isEqualToString:@"ttf"] && ![ext isEqualToString:@"otf"] && ![ext isEqualToString:@"ttc"])
            continue;
        NSString *path = [_activeFontsDir stringByAppendingPathComponent:fn];
        NSURL *url = [NSURL fileURLWithPath:path];
        if (![gRegisteredFontURLs containsObject:url]) {
            CFErrorRef err = NULL;
            if (CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, &err)) {
                [gRegisteredFontURLs addObject:url];
            } else if (err) {
                CFRelease(err);
            }
        }
        count++;
    }
    _loadedCustomFontCount = count;
    _customFontsScanned = YES;
    gCachedMonoFonts = nil;
}

- (void)loadDefaults {
    _fontName = [AppSettings defaultFontName];
    _fontSize = [AppSettings defaultFontSize];
    _lineSpacing = 1.0f;
    _themeName = @"Basic";
    _themeIndex = 0;
    _cursorStyle = 0;
    _cursorBlink = YES;
    _boldIsBright = YES;
    _scrollbackLines = 5000;
    _bellMode = BellModeSound;
    _clipboardReadMode = ClipboardReadAsk;
    _exitAction = ExitActionLine;
    _tabBarThemeMode = TabBarThemeAdaptive;
    _showTabBar = YES;
    _showExtraKeys = YES;
    _pinchToZoom = YES;
    _loginUser = @"mobile";
}

- (void)loadFast {
    [self resolveStoragePaths];
    [self loadDefaults];

    NSData *data = [NSData dataWithContentsOfFile:_activeConfigPath];
    if (data) {
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([obj isKindOfClass:[NSDictionary class]]) {
            NSDictionary *d = (NSDictionary *)obj;
            id v;
            if ((v = d[@"fontName"]) && [v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0)
                _fontName = [v copy];
            if ((v = d[@"fontSize"]) && [v respondsToSelector:@selector(floatValue)])
                _fontSize = [v floatValue];
            if ((v = d[@"lineSpacing"]) && [v respondsToSelector:@selector(floatValue)])
                _lineSpacing = [v floatValue];
            if ((v = d[@"theme"]) && [v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0)
                _themeName = [v copy];
            if ((v = d[@"cursorStyle"]) && [v respondsToSelector:@selector(integerValue)])
                _cursorStyle = [v integerValue];
            if ((v = d[@"cursorBlink"]) && [v respondsToSelector:@selector(boolValue)])
                _cursorBlink = [v boolValue];
            if ((v = d[@"boldIsBright"]) && [v respondsToSelector:@selector(boolValue)])
                _boldIsBright = [v boolValue];
            if ((v = d[@"scrollbackLines"]) && [v respondsToSelector:@selector(integerValue)])
                _scrollbackLines = [v integerValue];
            if ((v = d[@"bellMode"]) && [v respondsToSelector:@selector(integerValue)])
                _bellMode = (BellMode)[v integerValue];
            if ((v = d[@"clipboardReadMode"]) && [v respondsToSelector:@selector(integerValue)])
                _clipboardReadMode = (ClipboardReadMode)[v integerValue];
            if ((v = d[@"exitAction"]) && [v respondsToSelector:@selector(integerValue)])
                _exitAction = (ExitAction)[v integerValue];
            if ((v = d[@"tabBarThemeMode"]) && [v respondsToSelector:@selector(integerValue)])
                _tabBarThemeMode = (TabBarThemeMode)[v integerValue];
            if ((v = d[@"showTabBar"]) && [v respondsToSelector:@selector(boolValue)])
                _showTabBar = [v boolValue];
            if ((v = d[@"showExtraKeys"]) && [v respondsToSelector:@selector(boolValue)])
                _showExtraKeys = [v boolValue];
            if ((v = d[@"pinchToZoom"]) && [v respondsToSelector:@selector(boolValue)])
                _pinchToZoom = [v boolValue];
            if ((v = d[@"loginUser"]) && [v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0)
                _loginUser = [v copy];
        }
    }

    if (_fontSize < 7.0f || _fontSize > 32.0f) _fontSize = [AppSettings defaultFontSize];
    if (_lineSpacing < 0.0f || _lineSpacing > 10.0f) _lineSpacing = 1.0f;
    if (_scrollbackLines < 500) _scrollbackLines = 500;
    if (_scrollbackLines > 20000) _scrollbackLines = 20000;
    if (_cursorStyle < 0 || _cursorStyle > 2) _cursorStyle = 0;
    if (_bellMode < 0 || _bellMode > 3) _bellMode = BellModeSound;
    if (_clipboardReadMode < 0 || _clipboardReadMode > 2) _clipboardReadMode = ClipboardReadAsk;
    if (_exitAction < 0 || _exitAction > 3) _exitAction = ExitActionLine;
    if (_tabBarThemeMode < 0 || _tabBarThemeMode > 4) _tabBarThemeMode = TabBarThemeAdaptive;

    NSInteger idx = [TerminalTheme indexOfThemeNamed:_themeName];
    if (idx < 0) {
        [TerminalTheme reloadCustomThemes];
        _customThemesScanned = YES;
        idx = [TerminalTheme indexOfThemeNamed:_themeName];
    }
    _themeIndex = (idx >= 0) ? idx : 0;
    _themeName = [[TerminalTheme themeAtIndex:_themeIndex].name copy];

    if (![UIFont fontWithName:_fontName size:12.0f]) {
        [self registerCustomFonts];
        if (![UIFont fontWithName:_fontName size:12.0f]) {
            _fontName = [AppSettings defaultFontName];
        }
    }

    NSData *kdata = [NSData dataWithContentsOfFile:_activeKeysPath];
    if (kdata) {
        id kobj = [NSJSONSerialization JSONObjectWithData:kdata options:0 error:nil];
        _customKeyDefs = [kobj isKindOfClass:[NSArray class]] ? kobj : nil;
    } else {
        _customKeyDefs = nil;
    }
}

- (void)reloadAll {
    [self resolveStoragePaths];
    [self ensureConfigDirectory];
    [self registerCustomFonts];
    [TerminalTheme reloadCustomThemes];
    _customThemesScanned = YES;
    [self loadFast];
    if (![[NSFileManager defaultManager] fileExistsAtPath:_activeConfigPath]) {
        [self save];
    }
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self loadFast];
    }
    return self;
}

- (void)setThemeIndex:(NSInteger)themeIndex {
    _themeIndex = themeIndex;
    _themeName = [[TerminalTheme themeAtIndex:themeIndex].name copy];
}

- (void)save {
    [self ensureConfigDirectory];
    _lastSelfSaveTime = [NSDate timeIntervalSinceReferenceDate];
    NSDictionary *dict = @{
        @"fontName": _fontName ?: [AppSettings defaultFontName],
        @"fontSize": @((double)_fontSize),
        @"lineSpacing": @((double)_lineSpacing),
        @"theme": [TerminalTheme themeAtIndex:_themeIndex].name ?: @"Basic",
        @"cursorStyle": @(_cursorStyle),
        @"cursorBlink": @(_cursorBlink),
        @"boldIsBright": @(_boldIsBright),
        @"scrollbackLines": @(_scrollbackLines),
        @"bellMode": @((NSInteger)_bellMode),
        @"clipboardReadMode": @((NSInteger)_clipboardReadMode),
        @"exitAction": @((NSInteger)_exitAction),
        @"tabBarThemeMode": @((NSInteger)_tabBarThemeMode),
        @"showTabBar": @(_showTabBar),
        @"showExtraKeys": @(_showExtraKeys),
        @"pinchToZoom": @(_pinchToZoom),
        @"loginUser": _loginUser ?: @"mobile",
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        NSError *err = nil;
        if (![data writeToFile:_activeConfigPath options:NSDataWritingAtomic error:&err]) {
            NSLog(@"MobileTerminal: failed to save %@: %@", _activeConfigPath, err);
        }
    }
}

- (void)resetToDefaults {
    [self loadDefaults];
    [self save];
}

+ (NSArray *)availableMonospaceFonts {
    AppSettings *s = [AppSettings sharedSettings];
    if (!s->_customFontsScanned) {
        [s registerCustomFonts];
    }
    if (gCachedMonoFonts) return gCachedMonoFonts;

    NSMutableArray *mono = [NSMutableArray array];
    NSArray *families = [[UIFont familyNames] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    for (NSString *family in families) {
        NSArray *names = [[UIFont fontNamesForFamilyName:family] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
        for (NSString *fontName in names) {
            UIFont *font = [UIFont fontWithName:fontName size:14.0f];
            if (!font) continue;
            CGFloat wi = [@"iiiiii" sizeWithFont:font].width;
            CGFloat wm = [@"WWWWWW" sizeWithFont:font].width;
            if (fabs(wi - wm) < 0.5f) {
                [mono addObject:fontName];
            }
        }
    }
    if ([mono count] == 0) [mono addObject:@"Courier-Bold"];
    gCachedMonoFonts = [mono copy];
    return gCachedMonoFonts;
}

@end
