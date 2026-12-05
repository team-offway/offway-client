import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 앱을 보고 있는 동안 온 알림도 배너로 띄운다.
    // 이 델리게이트가 없으면 flutter_local_notifications가 그린 알림이
    // 포그라운드에서 조용히 삼켜져, "푸시가 안 온다"로 보인다.
    //
    // **런치가 끝나기 전에 걸어야 한다** — 알림을 눌러 앱이 켜진 경우 그 응답이
    // 런치 직후에 오므로, 엔진 콜백으로 미루면 놓친다
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }
    return super.application(
      application,
      didFinishLaunchingWithOptions: launchOptions
    )
  }

  /// 엔진이 뜬 직후 — 플러그인과 채널은 여기서 건다(UIScene 수명주기, #433).
  ///
  /// 예전에는 `didFinishLaunching` 에서 `window?.rootViewController` 를 잡아
  /// 걸었다. 씬 수명주기에서는 그 시점에 창이 아직 없어 — 창은 씬이 연결될 때
  /// 생긴다 — 등록이 조용히 건너뛰어지고 Dart 쪽 호출이 전부
  /// MissingPluginException 으로 삼켜진다
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // 잠금화면·다이나믹 아일랜드 다리 — Flutter 가 값만 넘기고 화면은
    // Widget Extension(SwiftUI)이 그린다
    TripActivityBridge.register(with: engineBridge.applicationRegistrar.messenger())
  }
}
