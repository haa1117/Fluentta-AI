//
//  AdmostBannerCache.h
//  admost_flutter_plugin
//
//  FORK ADDITION (not in upstream 1.3.12).
//
//  Upstream creates the AMRBanner and calls loadBanner inside the platform
//  view's `view` getter, so a banner/native ad cannot start loading until its
//  Flutter widget is mounted. This cache decouples the two: Dart can ask for a
//  zone to be warmed ahead of time, and when the widget finally mounts the
//  platform view adopts the already-loaded AMRBanner instead of starting over.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AMRSDK/AMRSDK.h>

NS_ASSUME_NONNULL_BEGIN

/// One warmed ad plus whatever the SDK has already reported about it.
///
/// This object is the AMRBanner's delegate while the ad is in the cache, so a
/// load that completes before any widget mounts is still captured. Once a
/// platform view adopts the entry it takes over as delegate and replays the
/// recorded outcome to Dart.
@interface AdmostPreloadedBanner : NSObject <AMRBannerDelegate>

@property (nonatomic, strong, nullable) AMRBanner *banner;
@property (nonatomic, assign) BOOL isLoaded;
@property (nonatomic, assign) BOOL isFailed;
@property (nonatomic, strong, nullable) NSDictionary *loadedArgs;
@property (nonatomic, strong, nullable) NSDictionary *failedArgs;
/// Revenue the SDK reported (didShowBanner) while the ad sat in the cache,
/// replayed by the adopting view so it is logged for that view's placement.
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *revenues;
@property (nonatomic, strong) NSDate *createdAt;

@end

@interface AdmostBannerCache : NSObject

+ (instancetype)shared;

/// Starts warming `zoneId` (optionally tagged) if it is not already warm or
/// in flight. Safe to call repeatedly — duplicate calls are ignored.
- (void)preloadZoneId:(NSString *)zoneId
                  tag:(nullable NSString *)tag
             isNative:(BOOL)isNative
              xibName:(nullable NSString *)xibName
                 size:(CGSize)size
    NS_SWIFT_NAME(preload(zoneId:tag:isNative:xibName:size:));

/// Hands ownership of a warmed entry to a platform view, removing it from the
/// cache. Returns nil when nothing is warm for this zone/tag.
- (nullable AdmostPreloadedBanner *)takeForZoneId:(NSString *)zoneId
                                              tag:(nullable NSString *)tag;

/// "none", "loading", "loaded" or "failed" for this zone/tag.
- (NSString *)statusForZoneId:(NSString *)zoneId tag:(nullable NSString *)tag
    NS_SWIFT_NAME(status(zoneId:tag:));

/// True when a warm (or in-flight) entry exists for this zone/tag.
- (BOOL)hasEntryForZoneId:(NSString *)zoneId tag:(nullable NSString *)tag
    NS_SWIFT_NAME(hasEntry(zoneId:tag:));

/// Drops entries older than the freshness window.
- (void)purgeExpired;

@end

NS_ASSUME_NONNULL_END
