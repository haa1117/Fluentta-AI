//
//  AdmostSDKPlugin.swift
//  admost_flutter_plugin
//
//  Created by Taha Tosun on 21.02.2024.
//

import Foundation
import Flutter
import AMRSDK
import AppTrackingTransparency

public class AdmostSDKPlugin: NSObject, FlutterPlugin {

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "admost_flutter", binaryMessenger: registrar.messenger())
        let instance = AdmostSDKPlugin()
        registrar.addMethodCallDelegate(instance, channel: channel)

        let bannerFactory = AdmostBannerFactory(messenger: registrar.messenger())
        registrar.register(bannerFactory, withId: "admost_flutter/banner")
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let parameters = call.arguments as? NSDictionary

        // SET CCPA
        if let subjectToCCPA = parameters?["subjectToCCPA"] as? Bool {
            NSLog("ccpa%@", subjectToCCPA)
            AMRSDK.subject(toCCPA: subjectToCCPA)
        }

        // SET GDPR
        if let subjectToGDPR = parameters?["subjectToGDPR"] as? Bool {
            NSLog("GDPR%@", subjectToGDPR)
            AMRSDK.subject(toGDPR: subjectToGDPR)
        }

        // SET userConsent
        if let userConsent = parameters?["userConsent"] as? Bool {
            NSLog("userConsent%@", userConsent)
            AMRSDK.setUserConsent(userConsent)
        }


        switch call.method {
            case "initialize":
                guard let appId = parameters?["appId"] as? String else {
                    result(FlutterError(code: "APPID",
                                        message: "appId cannot be null!",
                                        details: "Admost initialize error"))
                    return
                }

                AMRSDK.start(withAppId: appId) { error in
                    if let error {
                        let flutterError = FlutterError(code: "\(error.errorCode.rawValue)",
                                                 message: error.errorDescription,
                                                 details: "Admost initialize error")
                        result(flutterError)
                        return
                    }

                    result(true)
                }

            case "startTestSuite":
                guard let appId = parameters?["appId"] as? String else {
                    result(FlutterError(code: "APPID",
                                        message: "appId cannot be null!",
                                        details: "Admost initialize error"))
                    return
                }

                AMRSDK.startTesterInfo(withAppId: appId)
            case "setCanRequestAds":
                if let canRequestAds = parameters?["canRequestAds"] as? Bool {
                    AMRSDK.canRequestAds(canRequestAds)
                }

            case "setCustomVendors":
                if let vendors = parameters?["vendors"] as? [AnyHashable : Any] {
                    AMRSDK.setTCFVendors(vendors)
                }

            case "trackIAP":
                guard let amount = parameters?["amount"] as? Double,
                      let id = parameters?["identifier"] as? String,
                      let currencyCode = parameters?["currencyCode"] as? String
                else {
                    return
                }

                var tags: [Any] = []

                if let paramTags = parameters?["tags"] as? [Any] {
                    tags = paramTags
                }

                AMRSDK.trackIAP(id, currencyCode: currencyCode, amount: amount, tags: tags)

            case "setUserId":
                if let userId = parameters?["userId"] as? String {
                    AMRSDK.setUserId(userId)
                }

            case "requestTrackingAuthorization":
                if #available(iOS 14, *) {
                    ATTrackingManager.requestTrackingAuthorization { status in
                        result(Int(status.rawValue))
                    }
                } else {
                    result(0)
                }
            case "getTrackingAuthorizationStatus":
                if #available(iOS 14, *) {
                    let status = ATTrackingManager.trackingAuthorizationStatus
                    result(Int(status.rawValue))
                } else {
                    result(0)
                }

            // FORK ADDITION (not in upstream 1.3.12).
            // Warms a banner/native zone before its widget mounts. The loaded
            // AMRBanner is held by AdmostBannerCache and adopted by the
            // platform view when it is finally created.
            case "preloadBanner":
                guard let zoneId = parameters?["adUnitId"] as? String else {
                    result(FlutterError(code: "ZONEID",
                                        message: "adUnitId cannot be null!",
                                        details: "Admost preloadBanner error"))
                    return
                }
                let tag = parameters?["tag"] as? String
                let isNative = (parameters?["isNativeAd"] as? String) == "true"
                let xibName = parameters?["xibName"] as? String
                var size = CGSize.zero
                if let adSize = parameters?["adSize"] as? [String: Any],
                   let width = adSize["width"] as? Double,
                   let height = adSize["height"] as? Double {
                    size = CGSize(width: width, height: height)
                }
                AdmostBannerCache.shared().preload(zoneId: zoneId,
                                                   tag: tag,
                                                   isNative: isNative,
                                                   xibName: xibName,
                                                   size: size)
                result(true)

            // FORK ADDITION: "none" | "loading" | "loaded" | "failed".
            case "bannerPreloadStatus":
                guard let zoneId = parameters?["adUnitId"] as? String else {
                    result("none")
                    return
                }
                let tag = parameters?["tag"] as? String
                result(AdmostBannerCache.shared().status(zoneId: zoneId, tag: tag))

            // FORK ADDITION: true when a warm (or in-flight) entry exists.
            case "isBannerPreloaded":
                guard let zoneId = parameters?["adUnitId"] as? String else {
                    result(false)
                    return
                }
                let tag = parameters?["tag"] as? String
                result(AdmostBannerCache.shared().hasEntry(zoneId: zoneId, tag: tag))

            case "isPrivacyConsentRequired":
                AMRSDK.isPrivacyConsentRequired { status in
                    switch status {
                        case .none:
                            result("None")
                        case .GDPR:
                            result("GDPR")
                        case .CCPA:
                            result("CCPA")
                        @unknown default:
                            result("UNKNOWN")
                    }
                }
            default:
                result(FlutterMethodNotImplemented);
        }
    }
}
