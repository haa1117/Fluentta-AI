#import "AdmostFlutterPlugin.h"
#import "AdmostInterstitialPlugin.h"
#import "AdmostRewardedVideoPlugin.h"
#import <admost_flutter_plugin/admost_flutter_plugin-Swift.h>

@implementation AdmostFlutterPlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
    [AdmostSDKPlugin registerWithRegistrar: registrar];
    [AdmostInterstitialPlugin registerWithRegistrar: registrar];
    [AdmostRewardedVideoPlugin registerWithRegistrar: registrar];
    [AdmostRemoteConfig registerWithRegistrar:registrar];
}

@end
