import Carbon
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var statusItem: NSStatusItem?
  private var desktop: FlutterMethodChannel?
  private var originalFrame: NSRect?
  private var keyRef: EventHotKeyRef?
  private var handlerRef: EventHandlerRef?
  private var applicationObserver: NSObjectProtocol?
  private var previousApp: String?

  override func awakeFromNib() {
    let controller = FlutterViewController()
    let windowFrame = frame
    contentViewController = controller
    setFrame(windowFrame, display: true)
    title = "GhostThread"
    RegisterGeneratedPlugins(registry: controller)

    desktop = FlutterMethodChannel(name: "ghostthread/desktop", binaryMessenger: controller.engine.binaryMessenger)
    desktop?.setMethodCallHandler { [weak self] call, reply in
      guard let self else { reply(nil); return }
      switch call.method {
      case "hotkey":
        self.setHotkey(call.arguments as? Bool ?? false)
        reply(nil)
      case "restoreWindow":
        if let frame = self.originalFrame { self.setFrame(frame, display: true, animate: true) }
        self.originalFrame = nil
        reply(nil)
      case "activeApp":
        reply(self.previousApp)
      default:
        reply(FlutterMethodNotImplemented)
      }
    }

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "GhostThread")
    let menu = NSMenu()
    let capture = NSMenuItem(title: "Capture thought", action: #selector(quickCapture), keyEquivalent: "")
    capture.target = self
    menu.addItem(capture)
    menu.addItem(NSMenuItem(title: "Quit GhostThread", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    item.menu = menu
    statusItem = item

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

  @objc private func quickCapture() {
    guard originalFrame == nil else { return }
    originalFrame = frame
    setContentSize(NSSize(width: 460, height: 420))
    makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    desktop?.invokeMethod("capture", arguments: nil)
  }

  private func setHotkey(_ enabled: Bool) {
    if let keyRef { UnregisterEventHotKey(keyRef); self.keyRef = nil }
    if let handlerRef { RemoveEventHandler(handlerRef); self.handlerRef = nil }
    guard enabled else { return }
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
      guard let data else { return noErr }
      let window = Unmanaged<MainFlutterWindow>.fromOpaque(data).takeUnretainedValue()
      window.quickCapture()
      return noErr
    }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
    let id = EventHotKeyID(signature: 0x47485354, id: 1)
    RegisterEventHotKey(UInt32(kVK_ANSI_G), UInt32(cmdKey | shiftKey), id,
                        GetApplicationEventTarget(), 0, &keyRef)
  }

  deinit {
    if let keyRef { UnregisterEventHotKey(keyRef) }
    if let handlerRef { RemoveEventHandler(handlerRef) }
    if let applicationObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(applicationObserver)
    }
  }
}
