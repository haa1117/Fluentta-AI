//
//  AdmostInterstitialPlugin.h
//  admost_flutter_plugin
//
//  Created by Mehmet Karagöz on 6.12.2019.
//

#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

@interface AdmostInterstitialPlugin : NSObject<FlutterPlugin>
@property (nonatomic, strong) NSObject<FlutterPluginRegistrar> *pluginRegistrar;
+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar;
@end

NS_ASSUME_NONNULL_END
