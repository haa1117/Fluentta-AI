//
//  AdmostBannerFactory.h
//  admost_flutter_plugin
//
//  Created by Mehmet Karagöz on 9.12.2019.
//

#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

@interface AdmostBannerFactory : NSObject<FlutterPlatformViewFactory>
+ (instancetype)bannerFactoryWithMessenger:(NSObject<FlutterBinaryMessenger>*)messenger;
@end

NS_ASSUME_NONNULL_END
