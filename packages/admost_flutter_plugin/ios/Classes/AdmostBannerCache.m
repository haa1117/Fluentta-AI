//
//  AdmostBannerCache.m
//  admost_flutter_plugin
//
//  FORK ADDITION (not in upstream 1.3.12). See AdmostBannerCache.h.
//

#import "AdmostBannerCache.h"

/// Google expires banner/native creatives about an hour after fill, and AdMob
/// policy discourages holding an unrendered ad longer than that. Stay under it.
static const NSTimeInterval kAdmostPreloadTTL = 50 * 60;

#pragma mark - AdmostPreloadedBanner

@implementation AdmostPreloadedBanner

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _createdAt = [NSDate date];
    _revenues = [NSMutableArray array];
    return self;
}

- (void)didReceiveBanner:(AMRBanner *)banner {
    self.isLoaded = YES;
    self.isFailed = NO;
    self.loadedArgs = @{
        @"network": banner.networkName ?: @"",
        @"ecpm": banner.ecpm ?: @0,
    };
}

// The platform view reports revenue from this callback (see AdmostBanner.m);
// one that fires while the ad is still cached is kept for the adopting view.
- (void)didShowBanner:(AMRBanner *)banner {
    [self.revenues addObject:@{
        @"network": banner.networkName ?: @"",
        @"revenue": banner.revenue ?: @0,
        @"currency": banner.currency ?: @"",
    }];
}

- (void)didFailToReceiveBanner:(AMRBanner *)banner error:(AMRError *)error {
    self.isLoaded = NO;
    self.isFailed = YES;
    self.failedArgs = @{
        @"errorCode": [NSNumber numberWithInteger:error.errorCode],
        @"errorMessage": error.errorDescription ?: @"",
    };
}

@end

#pragma mark - AdmostBannerCache

@implementation AdmostBannerCache {
    NSMutableDictionary<NSString *, AdmostPreloadedBanner *> *_entries;
}

+ (instancetype)shared {
    static AdmostBannerCache *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[self alloc] init];
    });
    return shared;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _entries = [NSMutableDictionary dictionary];
    return self;
}

- (NSString *)keyForZoneId:(NSString *)zoneId tag:(NSString *)tag {
    NSString *safeTag = ([tag isKindOfClass:[NSString class]] && tag.length > 0) ? tag : @"";
    return [NSString stringWithFormat:@"%@|%@", zoneId ?: @"", safeTag];
}

- (void)preloadZoneId:(NSString *)zoneId
                  tag:(NSString *)tag
             isNative:(BOOL)isNative
              xibName:(NSString *)xibName
                 size:(CGSize)size {
    if (![zoneId isKindOfClass:[NSString class]] || zoneId.length == 0) return;

    [self purgeExpired];

    NSString *key = [self keyForZoneId:zoneId tag:tag];
    AdmostPreloadedBanner *existing = _entries[key];
    if (existing != nil) {
        if (!existing.isFailed) {
            // Already warm or still loading — a second request would just
            // burn another ad request against the same zone.
            return;
        }
        // A warm ad that failed to load is useless; replace it so a retry can
        // actually run instead of being ignored forever.
        existing.banner.delegate = nil;
        [existing.banner.bannerView removeFromSuperview];
        existing.banner = nil;
        [_entries removeObjectForKey:key];
    }

    AdmostPreloadedBanner *entry = [[AdmostPreloadedBanner alloc] init];
    AMRBanner *banner = [AMRBanner bannerForZoneId:zoneId];
    if (isNative) {
        if ([xibName isKindOfClass:[NSString class]]) {
            banner.customeNativeXibName = xibName;
        }
        banner.customNativeSize = size;
    }
    // The cache is the delegate until a platform view adopts the entry, so a
    // load that finishes with no widget on screen is still recorded.
    banner.delegate = entry;
    entry.banner = banner;
    _entries[key] = entry;

    if ([tag isKindOfClass:[NSString class]] && tag.length > 0) {
        [banner loadBannerWithTag:tag];
    } else {
        [banner loadBanner];
    }
}

- (AdmostPreloadedBanner *)takeForZoneId:(NSString *)zoneId tag:(NSString *)tag {
    [self purgeExpired];

    NSString *key = [self keyForZoneId:zoneId tag:tag];
    AdmostPreloadedBanner *entry = _entries[key];
    if (entry == nil) return nil;

    [_entries removeObjectForKey:key];
    return entry;
}

- (NSString *)statusForZoneId:(NSString *)zoneId tag:(NSString *)tag {
    AdmostPreloadedBanner *entry = _entries[[self keyForZoneId:zoneId tag:tag]];
    if (entry == nil) return @"none";
    if (entry.isFailed) return @"failed";
    if (entry.isLoaded) return @"loaded";
    return @"loading";
}

- (BOOL)hasEntryForZoneId:(NSString *)zoneId tag:(NSString *)tag {
    return _entries[[self keyForZoneId:zoneId tag:tag]] != nil;
}

- (void)purgeExpired {
    NSDate *now = [NSDate date];
    NSMutableArray<NSString *> *stale = [NSMutableArray array];
    [_entries enumerateKeysAndObjectsUsingBlock:^(NSString *key,
                                                  AdmostPreloadedBanner *entry,
                                                  BOOL *stop) {
        if ([now timeIntervalSinceDate:entry.createdAt] > kAdmostPreloadTTL) {
            [stale addObject:key];
        }
    }];
    for (NSString *key in stale) {
        AdmostPreloadedBanner *entry = _entries[key];
        entry.banner.delegate = nil;
        [entry.banner.bannerView removeFromSuperview];
        entry.banner = nil;
        [_entries removeObjectForKey:key];
    }
}

@end
