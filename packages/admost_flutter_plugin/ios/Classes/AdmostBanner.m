//
//  AdmostBanner.m
//  admost_flutter_plugin
//
//  Created by Mehmet Karagöz on 9.12.2019.
//

#import "AdmostBanner.h"
#import "AdmostBannerCache.h"
#import <AMRSDK/AMRSDK.h>

@interface AdmostBanner () <AMRBannerDelegate> @end

@implementation AdmostBanner {
    FlutterMethodChannel *_channel;
    NSObject<FlutterBinaryMessenger> *_messenger;
    CGRect _frame;
    int64_t _viewId;
    NSDictionary *_args;
    AMRBanner *_banner;
    UIView *_bannerContainer;
    // FORK: set when this view adopted a warmed ad from AdmostBannerCache.
    // Its recorded outcome is replayed to Dart once the listener is attached.
    AdmostPreloadedBanner *_adopted;
}

#pragma mark - NSObject

+ (instancetype)bannerWithFrame:(CGRect)frame viewIdentifier:(int64_t)viewId arguments:(NSDictionary *)args messenger:(NSObject<FlutterBinaryMessenger> *)messenger {
    return [[[self class] alloc] initWithFrame:frame viewIdentifier:viewId arguments:args messenger:messenger];
}

- (instancetype)initWithFrame:(CGRect)frame viewIdentifier:(int64_t)viewId arguments:(NSDictionary *)args messenger:(NSObject<FlutterBinaryMessenger> *)messenger {
    if (!(self = [super init]))
        return nil;
    _frame = frame;
    _viewId = viewId;
    _args = args;
    _messenger = messenger;
    _channel = [FlutterMethodChannel methodChannelWithName:[NSString stringWithFormat:@"admost_flutter/banner_%@", @(viewId)] binaryMessenger:_messenger];

    return self;
}

#pragma mark - FlutterPlatformView

- (nonnull UIView *)view {
    return [self bannerAdView];
}

#pragma mark - Private

- (void)dispose {
    if (_banner) {
        [_banner.bannerView removeFromSuperview];
        _banner = nil;
        [_channel setMethodCallHandler:nil];
    }
}

- (UIView *)bannerAdView {
    if (!_banner) {
        CGSize size = [self size];
        BOOL isNative = [_args[@"isNativeAd"] isEqual:@"true"];
        NSString *zoneId = _args[@"adUnitId"];
        NSString *tag = [_args[@"tag"] isKindOfClass:[NSString class]] ? _args[@"tag"] : nil;

        _bannerContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];

        __weak typeof(self) weakSelf = self;
        [_channel setMethodCallHandler:^(FlutterMethodCall * _Nonnull call, FlutterResult  _Nonnull result) {
            if ([call.method isEqualToString:@"setListener"]) {
                [weakSelf setBannerDelegate];
            } else if ([call.method isEqualToString:@"dispose"]) {
                [weakSelf dispose];
            } else {
                result(FlutterMethodNotImplemented);
            }
        }];

        // FORK: adopt a warmed ad if Dart preloaded this zone/tag, so the slot
        // fills immediately instead of starting a fresh request on mount.
        AdmostPreloadedBanner *warm = [[AdmostBannerCache shared] takeForZoneId:zoneId tag:tag];
        if (warm != nil && warm.banner != nil) {
            _adopted = warm;
            _banner = warm.banner;
            // Outcome is replayed from -setBannerDelegate, once Dart's
            // listener is attached — replaying here would be dropped.
            return _bannerContainer;
        }

        _banner = [AMRBanner bannerForZoneId:zoneId];
        if (isNative) {
            _banner.customeNativeXibName = _args[@"xibName"];
            _banner.customNativeSize = size;
        }

        if (tag == nil) {
            [_banner loadBanner];
        } else {
            [_banner loadBannerWithTag:tag];
        }
    }

    return _bannerContainer;
}

- (CGSize)size {
    if (_args[@"adSize"]) {
        return CGSizeMake([_args[@"adSize"][@"width"] doubleValue], [_args[@"adSize"][@"height"] doubleValue]);
    }

    return CGSizeMake(0, 0);
}

// FORK: the filled ad's real size in points. A zone with adaptive banners on
// fills with a screen-wide ad, larger than the 320x50 that was asked for.
- (NSDictionary *)withAdSize:(NSDictionary *)args {
    CGSize size = _banner.bannerView.bounds.size;
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:args ?: @{}];
    result[@"width"] = @(size.width);
    result[@"height"] = @(size.height);
    return result;
}

- (void)setBannerDelegate {
    _banner.delegate = self;

    // FORK: this view adopted a warmed ad. Its load already finished (or
    // failed) while it sat in the cache, so the SDK will not call us again —
    // replay the recorded outcome now that Dart's listener is live.
    AdmostPreloadedBanner *adopted = _adopted;
    _adopted = nil;
    if (adopted == nil) return;

    if (adopted.isLoaded) {
        if (_banner.bannerView != nil) {
            [_bannerContainer addSubview:_banner.bannerView];
        }
        [_channel invokeMethod:@"loaded" arguments:[self withAdSize:adopted.loadedArgs]];
    } else if (adopted.isFailed) {
        [_channel invokeMethod:@"failedToLoad" arguments:adopted.failedArgs];
    }
    // Still in flight: we are now the delegate, so the normal callbacks land.

    // Revenue paid while the ad was in the cache: logged now, under this
    // view's placement.
    for (NSDictionary *revenue in adopted.revenues) {
        [_channel invokeMethod:@"onAdRevenuePaid" arguments:revenue];
    }
    [adopted.revenues removeAllObjects];
}

#pragma mark - <AMRBannerDelegate>

- (void)didReceiveBanner:(AMRBanner *)banner {
    [_bannerContainer addSubview:banner.bannerView];
    [_channel invokeMethod:@"loaded" arguments:[self withAdSize:@{
        @"network": banner.networkName ,
        @"ecpm": banner.ecpm
    }]];
}

- (void)didFailToReceiveBanner:(AMRBanner *)banner error:(AMRError *)error {
    [_channel invokeMethod:@"failedToLoad" arguments:@{
        @"errorCode": [NSNumber numberWithInteger:error.errorCode] ,
        @"errorMessage": error.errorDescription
    }];
}

- (void)didClickBanner:(AMRBanner *)banner {
    [_channel invokeMethod:@"clicked" arguments:@{
        @"network": banner.networkName ,
    }];
}

- (void)didShowBanner:(AMRBanner *)banner {
    [_channel invokeMethod:@"onAdRevenuePaid" arguments:@{
        @"network": banner.networkName,
        @"revenue": banner.revenue,
        @"currency": banner.currency,
    }];
}


@end
