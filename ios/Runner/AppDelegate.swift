import Flutter
import UIKit
import flutter_local_notifications
import PushKit
import CallKit
import AVFAudio
import flutter_callkit_incoming
import GoogleMaps

@main
@objc class AppDelegate: FlutterAppDelegate, PKPushRegistryDelegate {
  private var voipRegistry: PKPushRegistry?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GMSServices.provideAPIKey("AIzaSyDDp0l6jJqFbpSzfX7tBN2nsFkSY9x_5RU")
    // Register background isolate for flutter_local_notifications
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { (registry) in
      GeneratedPluginRegistrant.register(with: registry)
    }

    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    }

    GeneratedPluginRegistrant.register(with: self)

    // Register Apple PushKit for incoming VoIP calls in background/terminated states
    let voipRegistry = PKPushRegistry(queue: .main)
    voipRegistry.delegate = self
    voipRegistry.desiredPushTypes = [.voIP]
    self.voipRegistry = voipRegistry

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didUpdate pushCredentials: PKPushCredentials,
    for type: PKPushType
  ) {
    guard type == .voIP else { return }
    let deviceToken = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(deviceToken)
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didInvalidatePushTokenFor type: PKPushType
  ) {
    guard type == .voIP else { return }
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    guard type == .voIP else {
      completion()
      return
    }

    let dict = payload.dictionaryPayload
    let rawId = (dict["callId"] as? String) ?? (dict["id"] as? String) ?? UUID().uuidString
    let callUUID = UUID(uuidString: rawId)?.uuidString.lowercased() ?? UUID().uuidString.lowercased()
    let callerName = (dict["callerName"] as? String)
      ?? (dict["nameCaller"] as? String)
      ?? "Customer"
    let callerImageUrl = (dict["callerImageUrl"] as? String) ?? ""
    let handle = (dict["handle"] as? String) ?? callerName

    let data = flutter_callkit_incoming.Data(
      id: callUUID,
      nameCaller: callerName,
      handle: handle,
      type: 0
    )
    data.appName = "My Shop"
    data.avatar = callerImageUrl
    data.duration = 60000
    data.supportsVideo = false
    data.maximumCallGroups = 2
    data.maximumCallsPerCallGroup = 1
    data.audioSessionMode = "voiceChat"
    data.audioSessionActive = true
    data.iconName = "AppIcon"
    data.extra = [
      "callId": rawId,
      "callerName": callerName,
      "callerImageUrl": callerImageUrl,
      "userId": (dict["userId"] as? String) ?? "",
      "shopId": (dict["shopId"] as? String) ?? "",
      "direction": "incoming"
    ] as NSDictionary

    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.showCallkitIncoming(
      data,
      fromPushKit: true
    ) {
      completion()
    }
  }
}
