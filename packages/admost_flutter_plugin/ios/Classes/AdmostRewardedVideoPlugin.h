//
//  AdmostRewardedVideoPlugin.h
//  admost_flutter_plugin
//
//  Created by Mehmet Karagöz on 9.12.2019.
//

#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

@interface AdmostRewardedVideoPlugin : NSObject<FlutterPlugin>
@property (nonatomic, strong) NSObject<FlutterPluginRegistrar> *pluginRegistrar;
+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar;
@end

NS_ASSUME_NONNULL_END
