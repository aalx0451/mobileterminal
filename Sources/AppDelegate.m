/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import "AppDelegate.h"
#import "RootViewController.h"
#import "Settings.h"
#import <AVFoundation/AVFoundation.h>

static NSData *CreateSilentWavData(void) {
    uint32_t sampleRate = 8000;
    uint16_t numChannels = 1;
    uint16_t bitsPerSample = 16;
    uint32_t dataSize = sampleRate * numChannels * (bitsPerSample / 8);
    uint32_t riffSize = 36 + dataSize;
    uint32_t fmtSize = 16;
    uint16_t audioFmt = 1;
    uint32_t byteRate = sampleRate * numChannels * (bitsPerSample / 8);
    uint16_t blockAlign = numChannels * (bitsPerSample / 8);

    NSMutableData *wav = [NSMutableData dataWithCapacity:44 + dataSize];
    [wav appendBytes:"RIFF" length:4];
    [wav appendBytes:&riffSize length:4];
    [wav appendBytes:"WAVEfmt " length:8];
    [wav appendBytes:&fmtSize length:4];
    [wav appendBytes:&audioFmt length:2];
    [wav appendBytes:&numChannels length:2];
    [wav appendBytes:&sampleRate length:4];
    [wav appendBytes:&byteRate length:4];
    [wav appendBytes:&blockAlign length:2];
    [wav appendBytes:&bitsPerSample length:2];
    [wav appendBytes:"data" length:4];
    [wav appendBytes:&dataSize length:4];
    [wav increaseLengthBy:dataSize];
    return wav;
}

@interface AppDelegate ()
{
    RootViewController *_root;
    UIBackgroundTaskIdentifier _bgTask;
    AVAudioPlayer *_silentPlayer;
    BOOL _audioActive;
}
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    _bgTask = UIBackgroundTaskInvalid;
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    _root = [[RootViewController alloc] init];
    self.window.rootViewController = _root;
    [self.window makeKeyAndVisible];
    NSURL *launchURL = [launchOptions objectForKey:UIApplicationLaunchOptionsURLKey];
    if (launchURL && [launchURL isFileURL] &&
        [[[launchURL pathExtension] lowercaseString] isEqualToString:@"terminal"]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self->_root handleImportedThemeURL:launchURL];
        });
    }
    return YES;
}

- (BOOL)application:(UIApplication *)application
            openURL:(NSURL *)url
  sourceApplication:(NSString *)sourceApplication
         annotation:(id)annotation {
    if (url && [url isFileURL] &&
        [[[url pathExtension] lowercaseString] isEqualToString:@"terminal"]) {
        [_root handleImportedThemeURL:url];
        return YES;
    }
    return NO;
}

- (void)startSilentAudio {
    if (_audioActive && _silentPlayer && _silentPlayer.isPlaying) return;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    NSError *err = nil;
    [session setCategory:AVAudioSessionCategoryPlayback
             withOptions:AVAudioSessionCategoryOptionMixWithOthers
                   error:&err];
    if (![session setActive:YES error:&err]) return;
    _audioActive = YES;

    if (!_silentPlayer) {
        _silentPlayer = [[AVAudioPlayer alloc] initWithData:CreateSilentWavData() error:nil];
        _silentPlayer.numberOfLoops = -1;
        _silentPlayer.volume = 0.0f;
        [_silentPlayer prepareToPlay];
    }
    [_silentPlayer play];
}

- (void)stopSilentAudio {
    if (!_audioActive) return;
    _audioActive = NO;
    if (_silentPlayer) {
        [_silentPlayer stop];
    }
    [[AVAudioSession sharedInstance] setActive:NO error:nil];
}

- (void)endBgTask {
    if (_bgTask != UIBackgroundTaskInvalid) {
        [[UIApplication sharedApplication] endBackgroundTask:_bgTask];
        _bgTask = UIBackgroundTaskInvalid;
    }
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    [self endBgTask];
    _bgTask = [application beginBackgroundTaskWithExpirationHandler:^{
        [self endBgTask];
    }];
    [_root setApplicationFocused:NO];
    [self startSilentAudio];
}

- (void)applicationWillEnterForeground:(UIApplication *)application {
    [self stopSilentAudio];
    [self endBgTask];
    [_root refreshActiveView];
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    [self stopSilentAudio];
    [self endBgTask];
    [_root refreshActiveView];
    [_root setApplicationFocused:YES];
}

- (void)applicationWillTerminate:(UIApplication *)application {
    [self stopSilentAudio];
    [self endBgTask];
    [_root stopControlServer];
    [_root closeAllSessions];
}

@end
