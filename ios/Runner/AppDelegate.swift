import Flutter
import UIKit
import UserMessagingPlatform

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FluentaConsent") {
      registerConsentChannel(registrar.messenger())
    }
  }

  // MARK: - Google UMP (ad consent) for lib/core/consent/consent_service.dart

  private func registerConsentChannel(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "fluenta/consent", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "gatherConsent":
        ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { error in
          if let error = error {
            result(error.localizedDescription)
            return
          }
          DispatchQueue.main.async {
            ConsentForm.loadAndPresentIfRequired(from: self?.topViewController()) { error in
              result(error?.localizedDescription)
            }
          }
        }
      case "state":
        // Where UMP stores the IAB TCF answers.
        let defaults = UserDefaults.standard
        result([
          "canRequestAds": ConsentInformation.shared.canRequestAds,
          "privacyOptionsRequired":
            ConsentInformation.shared.privacyOptionsRequirementStatus == .required,
          "gdprApplies": defaults.integer(forKey: "IABTCF_gdprApplies") == 1,
          "purposeConsents": defaults.string(forKey: "IABTCF_PurposeConsents") ?? "",
        ] as [String: Any])
      case "showPrivacyOptions":
        ConsentForm.presentPrivacyOptionsForm(from: self?.topViewController()) { _ in
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func topViewController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    return (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
  }
}
