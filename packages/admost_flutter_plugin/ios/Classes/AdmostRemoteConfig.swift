//
//  AdmostRemoteConfig.swift
//  admost_flutter_plugin
//
//  Created by Taha Tosun on 21.02.2024.
//

import Foundation
import Flutter
import AMRSDK

public class AdmostRemoteConfig: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "admost_flutter/remote_config", binaryMessenger: registrar.messenger())
        let instance = AdmostRemoteConfig()
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? NSDictionary,
              let key = args["key"] as? String
        else {
            result(nil)
            return
        }

       let defaultValue = args["defaultValue"];

        switch call.method {
            case "getBoolean":
                result(AMRSDK.getConfigForKey(key)?.boolValue() ?? defaultValue)
            case "getString":
                result(AMRSDK.getConfigForKey(key)?.stringValue() ?? defaultValue)
            case "getNum":
                result(AMRSDK.getConfigForKey(key)?.number() ?? defaultValue)
            default:
                result(FlutterMethodNotImplemented)
        }
    }
}
