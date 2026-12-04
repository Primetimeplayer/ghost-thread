import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var applicationObserver: NSObjectProtocol?
  private var previousApp: String?

  override func awakeFromNib() {
    let controller = FlutterViewController()
    let windowFrame = frame
    contentViewController = controller
    setFrame(windowFrame, display: true)
    title = "GhostThread"
    RegisterGeneratedPlugins(registry: controller)
    LanBonjour().attach(controller.engine.binaryMessenger)

    let desktop = FlutterMethodChannel(name: "ghostthread/desktop", binaryMessenger: controller.engine.binaryMessenger)
    desktop.setMethodCallHandler { [weak self] call, reply in
      if call.method == "activeApp" { reply(self?.previousApp) }
      else { reply(FlutterMethodNotImplemented) }
    }
    applicationObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] notification in
      if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
         app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
        self?.previousApp = app.localizedName
      }
    }
    super.awakeFromNib()
  }

  deinit {
    if let applicationObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(applicationObserver)
    }
  }
}
