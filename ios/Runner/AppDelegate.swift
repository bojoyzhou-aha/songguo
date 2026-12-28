import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pending: FlutterResult?
  private var access = [String: URL]()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    guard let registrar = registry.registrar(forPlugin: "SongguoDocuments") else { return }
    let channel = FlutterMethodChannel(name: "songguo/document", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "pick":
        guard self.pending == nil, let presenter = registrar.viewController,
          presenter.presentedViewController == nil else {
          result(FlutterError(code: "busy", message: nil, details: nil))
          return
        }
        var types: [UTType] = [.movie, .video]
        if let mkv = UTType(filenameExtension: "mkv") { types.append(mkv) }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.delegate = self
        self.pending = result
        presenter.present(picker, animated: true)
      case "release":
        if let key = call.arguments as? String {
          self.access.removeValue(forKey: key)?.stopAccessingSecurityScopedResource()
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pending?(nil)
    pending = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = pending else { return }
    pending = nil
    guard let url = urls.first, url.isFileURL else {
      result(FlutterError(code: "unreadable", message: nil, details: nil))
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    guard FileManager.default.isReadableFile(atPath: url.path) else {
      if scoped { url.stopAccessingSecurityScopedResource() }
      result(FlutterError(code: "denied", message: nil, details: nil))
      return
    }
    if scoped { access[url.absoluteString] = url }
    result(url.absoluteString)
  }
}
