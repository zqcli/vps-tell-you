import Flutter
import Foundation
import WidgetKit

final class RenewalChannel {
  private let writes = DispatchQueue(label: "com.zqcli.vpstellyou.renewals.write")
  private var channel: FlutterMethodChannel?
  private var ready = false
  private var pending: RenewalRoute?

  func open(_ route: RenewalRoute) {
    guard ready, let channel else {
      pending = route
      return
    }
    channel.invokeMethod("open", arguments: route.destination)
  }

  func connect(_ messenger: FlutterBinaryMessenger) {
    ready = false
    let channel = FlutterMethodChannel(name: "com.zqcli.vpstellyou/renewals", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "takePending":
        // Dart installs its open handler before taking the cold-start route.
        self.ready = true
        let route = self.pending
        self.pending = nil
        result(route?.destination)
      case "update":
        guard let json = call.arguments as? String else { return result(false) }
        self.writes.async {
          let saved = Self.save(json)
          DispatchQueue.main.async {
            if saved { WidgetCenter.shared.reloadTimelines(ofKind: RenewalSnapshot.kind) }
            result(saved)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func save(_ json: String) -> Bool {
    guard let file = RenewalSnapshot.file,
      let snapshot = RenewalSnapshot.decode(Data(json.utf8))
    else { return false }
    do {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      // Re-encode only the widget fields; never persist arbitrary Dart keys.
      try JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtection])
      return true
    } catch {
      return false
    }
  }
}
