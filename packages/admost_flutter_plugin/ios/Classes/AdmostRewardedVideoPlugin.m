//
//  AdmostRewardedVideoPlugin.m
//  admost_flutter_plugin
//
//  Created by Mehmet Karagöz on 9.12.2019.
//

#import "AdmostRewardedVideoPlugin.h"
#import "AdmostRewardedVideoDelegate.h"
#import <AMRSDK/AMRSDK.h>

/// `UIApplication.keyWindow` is deprecated for multi-scene apps (returns a
/// window across all connected scenes, not necessarily the active one).
/// This app's deployment target (iOS 15) and scene-based lifecycle
/// (`SceneDelegate`) both postdate `UIWindowScene`, so there's no need for
/// an older-OS fallback.
static UIWindow *ARF_activeKeyWindow(void) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        for (UIWindow *window in windowScene.windows) {
            if (window.isKeyWindow) return window;
        }
    }
    return nil;
}

@implementation AdmostRewardedVideoPlugin {
    NSMutableDictionary <NSString*, AMRRewardedVideo*> *_rewardedVideos;
    NSMutableDictionary <NSString*, AdmostRewardedVideoDelegate*> *_delegates;
}

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
    AdmostRewardedVideoPlugin *instance = [[AdmostRewardedVideoPlugin alloc] init];
    instance.pluginRegistrar = registrar;

    FlutterMethodChannel *defaultChannel = [FlutterMethodChannel methodChannelWithName:@"admost_flutter/rewarded"
                                                                       binaryMessenger:registrar.messenger];
    [registrar addMethodCallDelegate:instance channel:defaultChannel];
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
    NSDictionary *args = (NSDictionary *)call.arguments;
    if (!args) return;
    int rID = args[@"id"] ? [args[@"id"] intValue] : 0;
    NSString *key = [NSString stringWithFormat:@"%@", @(rID)];
    NSString *zoneId = args[@"zoneId"];

    if (!_rewardedVideos) {
        _rewardedVideos = [NSMutableDictionary new];
    }

    if (!_delegates) {
        _delegates = [NSMutableDictionary new];
    }

    if ([call.method isEqualToString:@"setListener"]) {
        FlutterMethodChannel *channel = [FlutterMethodChannel methodChannelWithName:[NSString stringWithFormat:@"admost_flutter/rewarded_%@", @(rID)]
                                                                    binaryMessenger:self.pluginRegistrar.messenger];
        AMRRewardedVideo *rewardedVideo = _rewardedVideos[key];
        AdmostRewardedVideoDelegate *delegate = [AdmostRewardedVideoDelegate delegateWithChannel:channel];
        rewardedVideo.delegate = delegate;
        [_delegates setObject:delegate forKey:key];
    } else if ([call.method isEqualToString:@"load"]) {
        if ([_rewardedVideos objectForKey:key]) {
            [_rewardedVideos[key] loadRewardedVideo];
        } else {
            AMRRewardedVideo *rewardedVideo = [AMRRewardedVideo rewardedVideoForZoneId:zoneId];
            [_rewardedVideos setObject:rewardedVideo forKey:key];
            [rewardedVideo loadRewardedVideo];
        }
        result(nil);
    } else if ([call.method isEqualToString:@"isLoaded"]) {
        if ([_rewardedVideos objectForKey:key]) {
            result(@(_rewardedVideos[key].isLoaded));
        } else {
            result(@(NO));
        }
    } else if ([call.method isEqualToString:@"show"]) {
        if ([_rewardedVideos objectForKey:key]) {
            AMRRewardedVideo *rewardedVideo = _rewardedVideos[key];
            if (rewardedVideo.isLoaded) {
                if ([args[@"tag"] isKindOfClass: [NSNull class]] || args[@"tag"] == nil) {
                    [rewardedVideo showFromViewController:ARF_activeKeyWindow().rootViewController];
                } else {
                    [rewardedVideo showFromViewController:ARF_activeKeyWindow().rootViewController withTag:args[@"tag"]];
                }
            }
        }
    } else if ([call.method isEqualToString:@"dispose"]) {
        [_rewardedVideos removeObjectForKey:key];
        [_delegates removeObjectForKey:key];
    } else {
        result(FlutterMethodNotImplemented);
    }
}

@end
