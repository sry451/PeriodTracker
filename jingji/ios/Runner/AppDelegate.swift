import Flutter
import UIKit
import UniformTypeIdentifiers
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pending: FlutterResult?
  private var staged: URL?

  func didInitializeImplicitFlutterEngine(_ bridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: bridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "cn.jingji/documents", binaryMessenger: bridge.applicationRegistrar.messenger())
    let reminders = FlutterMethodChannel(name: "cn.jingji/reminder", binaryMessenger: bridge.applicationRegistrar.messenger())
    reminders.setMethodCallHandler { call, result in
      let center = UNUserNotificationCenter.current()
      switch call.method {
      case "authorize":
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in DispatchQueue.main.async { result(ok) } }
      case "schedule":
        let id = "journal.next"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let ms = call.arguments as? NSNumber else { result(nil); return }
        let date = Date(timeIntervalSince1970: ms.doubleValue / 1000)
        let parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute], from: date)
        let content = UNMutableNotificationContent(); content.title = "经记"; content.body = "你的记录提醒到了"; content.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))) { error in
          DispatchQueue.main.async { if let e = error { result(FlutterError(code:"notification",message:e.localizedDescription,details:nil)) } else { result(nil) } }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard pending == nil, var presenter = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first(where: { $0.isKeyWindow })?.rootViewController }).first else {
      result(FlutterError(code: "busy", message: "无法打开文件选择器", details: nil)); return
    }
    while let next = presenter.presentedViewController { presenter = next }
    let picker: UIDocumentPickerViewController
    do {
      switch call.method {
      case "pick":
        picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
      case "save":
        guard let args = call.arguments as? [String: Any], let name = args["name"] as? String, let data = args["bytes"] as? FlutterStandardTypedData else { throw CocoaError(.fileWriteUnknown) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        staged = dir
        let file = dir.appendingPathComponent((name as NSString).lastPathComponent)
        try data.data.write(to: file, options: [.atomic, .completeFileProtection])
        picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
      default: result(FlutterMethodNotImplemented); return
      }
      pending = result
      picker.delegate = self
      presenter.present(picker, animated: true)
    } catch { cleanup(); result(FlutterError(code: "document", message: error.localizedDescription, details: nil)) }
  }
  private func cleanup() {
    if let url = staged { try? FileManager.default.removeItem(at: url) }
    staged = nil; pending = nil
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { pending?(nil); cleanup() }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { cleanup() }
    guard staged == nil, let url = urls.first else { pending?(nil); return }
    do { pending?(FlutterStandardTypedData(bytes: try Data(contentsOf: url))) }
    catch { pending?(FlutterError(code: "document", message: error.localizedDescription, details: nil)) }
  }
}
