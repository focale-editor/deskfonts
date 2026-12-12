import FlutterMacOS
import Foundation

/// Transfers bounded Core Text results without blocking the platform UI thread.
public final class DeskFontsPlugin: NSObject, FlutterPlugin {
  /// Serializes Core Text lookups off the UI thread.
  private let queue = DispatchQueue(label: "app.focaleeditor.deskfonts", qos: .userInitiated)

  /// Registers one channel per Flutter engine.
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "app.focaleeditor/deskfonts", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(DeskFontsPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "families" {
      queue.async {
        let names = DesktopFontPrograms.families()
        DispatchQueue.main.async { result(names) }
      }
      return
    }
    guard call.method == "resolve" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let arguments = call.arguments as? [String: Any],
      let family = arguments["family"] as? String,
      let weight = arguments["weight"] as? Int,
      let italic = arguments["italic"] as? Bool
    else {
      result(FlutterError(code: "invalid_font_request", message: "Invalid font request", details: nil))
      return
    }
    let text = arguments["text"] as? String
    let allowAlternateFallbacks = arguments["allowAlternateFallbacks"] as? Bool ?? true
    queue.async {
      let face = DesktopFontPrograms.resolve(family: family, weight: weight, italic: italic, text: text, allowAlternateFallbacks: allowAlternateFallbacks)
      let value: [String: Any]? = face.map { face in
        ["family": face.family, "tables": Dictionary(uniqueKeysWithValues: face.tables.map {
          (Int64($0.key), FlutterStandardTypedData(bytes: $0.value))
        })]
      }
      DispatchQueue.main.async { result(value) }
    }
  }
}
