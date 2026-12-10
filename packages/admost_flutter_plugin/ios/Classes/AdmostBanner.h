//
//  AdmostBanner.h
//  admost_flutter_plugin
//
//  Created by Mehmet Karagöz on 9.12.2019.
//

#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

@interface AdmostBanner : NSObject<FlutterPlatformView>
+ (instancetype)bannerWithFrame:(CGRect)frame viewIdentifier:(int64_t)viewId arguments:(NSDictionary *)args messenger:(NSObject<FlutterBinaryMessenger> *)messenger;
@end

NS_ASSUME_NONNULL_END
