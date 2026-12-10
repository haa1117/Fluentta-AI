//
//  AdmostInterstitialDelegate.h
//  admost_flutter_plugin
//
//  Created by Mehmet Karagöz on 6.12.2019.
//

#import <Flutter/Flutter.h>
#import <AMRSDK/AMRSDK.h>

NS_ASSUME_NONNULL_BEGIN

@interface AdmostInterstitialDelegate : NSObject <AMRInterstitialDelegate>
+ (instancetype)delegateWithChannel:(FlutterMethodChannel *)channel;
@end

NS_ASSUME_NONNULL_END
