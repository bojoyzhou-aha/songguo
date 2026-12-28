import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow {
  private var access = [String: URL]()

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "songguo/document", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "pick":
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.movie, .video]
        if let mkv = UTType(filenameExtension: "mkv") { types.append(mkv) }
        panel.allowedContentTypes = types
        panel.beginSheetModal(for: self) { response in
          guard response == .OK, let url = panel.url, url.isFileURL else {
            result(nil)
            return
          }
          let scoped = url.startAccessingSecurityScopedResource()
          guard FileManager.default.isReadableFile(atPath: url.path) else {
            if scoped { url.stopAccessingSecurityScopedResource() }
            result(FlutterError(code: "denied", message: nil, details: nil))
            return
          }
          if scoped { self.access[url.absoluteString] = url }
          result(url.absoluteString)
        }
      case "release":
        if let key = call.arguments as? String {
          self.access.removeValue(forKey: key)?.stopAccessingSecurityScopedResource()
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    super.awakeFromNib()
  }
}
