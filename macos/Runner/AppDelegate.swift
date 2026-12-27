import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate, NSWindowDelegate {
  private weak var mainWindow: NSWindow?
  private var windowChannel: FlutterMethodChannel?
  private var statusItem: NSStatusItem?
  private var statusMenuItem: NSMenuItem?
  private var toggleConnMenuItem: NSMenuItem?
  private var routingRuleItem: NSMenuItem?
  private var routingGlobalItem: NSMenuItem?
  private var routingDirectItem: NSMenuItem?
  private var inboundProxyItem: NSMenuItem?
  private var inboundTunItem: NSMenuItem?
  private var allowTerminate = false
  private var wakeObserverRegistered = false
  private var proxyActivityToken: NSObjectProtocol?
  private var lastTrayStateKey: String = ""
  private var lastTraySpeedTitle: String = ""
  private lazy var traySpeedFont: NSFont = {
    if #available(macOS 10.15, *) {
      return NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    } else {
      return NSFont.systemFont(ofSize: 11, weight: .medium)
    }
  }()

  deinit {
    if let token = proxyActivityToken {
      ProcessInfo.processInfo.endActivity(token)
      proxyActivityToken = nil
    }
    if wakeObserverRegistered {
      NSWorkspace.shared.notificationCenter.removeObserver(
        self,
        name: NSWorkspace.didWakeNotification,
        object: nil
      )
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    showMainWindow()
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  func setupWindowAndTray(window: NSWindow, controller: FlutterViewController) {
    self.mainWindow = window
    window.delegate = self

    let channel = FlutterMethodChannel(
      name: "com.catchme.proxy/window",
      binaryMessenger: controller.engine.binaryMessenger
    )
    self.windowChannel = channel

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "hideToTray":
        DispatchQueue.main.async {
          self.mainWindow?.orderOut(nil)
          NSApp.setActivationPolicy(.accessory)
          result(true)
        }
      case "showMainWindow":
        DispatchQueue.main.async {
          self.showMainWindow()
          result(true)
        }
      case "exitApp":
        DispatchQueue.main.async {
          self.allowTerminate = true
          self.updateAppNapAssertion(connected: false)
          if let item = self.statusItem {
            NSStatusBar.system.removeStatusItem(item)
            self.statusItem = nil
          }
          result(true)
          NSApp.terminate(nil)
        }
      case "updateTraySpeed":
        let args = call.arguments as? [String: Any]
        let connected = args?["connected"] as? Bool ?? false
        let showSpeed = args?["showSpeed"] as? Bool ?? true
        let downKB = (args?["downKB"] as? NSNumber)?.doubleValue ?? 0.0
        let upKB = (args?["upKB"] as? NSNumber)?.doubleValue ?? 0.0
        let routingMode = args?["routingMode"] as? String ?? "rule"
        let inboundMode = args?["inboundMode"] as? String ?? "systemProxy"
        DispatchQueue.main.async {
          self.applyTraySpeed(
            connected: connected,
            showSpeed: showSpeed,
            downKB: downKB,
            upKB: upKB,
            routingMode: routingMode,
            inboundMode: inboundMode
          )
          result(true)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    setupStatusItem()
    registerWakeObserver()
  }

  private func registerWakeObserver() {
    guard !wakeObserverRegistered else { return }
    wakeObserverRegistered = true
    NSWorkspace.shared.notificationCenter.addObserver(
      self,
      selector: #selector(handleSystemWake(_:)),
      name: NSWorkspace.didWakeNotification,
      object: nil
    )
  }

  @objc private func handleSystemWake(_ notification: Notification) {
    DispatchQueue.main.async {
      self.windowChannel?.invokeMethod("onSystemWake", arguments: "macos_didWake")
    }
  }

  private func updateAppNapAssertion(connected: Bool) {
    if connected {
      if proxyActivityToken == nil {
        proxyActivityToken = ProcessInfo.processInfo.beginActivity(
          options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
          reason: "Maintain active proxy telemetry and tunnel stability"
        )
      }
    } else if let token = proxyActivityToken {
      ProcessInfo.processInfo.endActivity(token)
      proxyActivityToken = nil
    }
  }

  private func setupStatusItem() {
    guard statusItem == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let button = item.button {
      if #available(macOS 11.0, *),
         let img = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "CatchMe Proxy") {
        img.isTemplate = true
        button.image = img
        button.imagePosition = .imageLeading
      } else {
        button.title = "⚡"
      }
      button.toolTip = "你追我呀 Proxy"
    }

    let menu = NSMenu()
    let infoItem = NSMenuItem(title: "你追我呀 Proxy · 待命", action: nil, keyEquivalent: "")
    infoItem.isEnabled = false
    self.statusMenuItem = infoItem
    menu.addItem(infoItem)
    menu.addItem(NSMenuItem.separator())

    let openItem = NSMenuItem(title: "打开主界面", action: #selector(handleOpenMainWindow), keyEquivalent: "")
    openItem.target = self
    menu.addItem(openItem)

    let toggleItem = NSMenuItem(title: "开启代理连接", action: #selector(handleTrayToggleConnection), keyEquivalent: "")
    toggleItem.target = self
    self.toggleConnMenuItem = toggleItem
    menu.addItem(toggleItem)

    menu.addItem(NSMenuItem.separator())

    let ruleItem = NSMenuItem(title: "智能规则分流", action: #selector(handleTrayRoutingRule), keyEquivalent: "")
    ruleItem.target = self
    self.routingRuleItem = ruleItem
    menu.addItem(ruleItem)

    let globalItem = NSMenuItem(title: "全局代理模式", action: #selector(handleTrayRoutingGlobal), keyEquivalent: "")
    globalItem.target = self
    self.routingGlobalItem = globalItem
    menu.addItem(globalItem)

    let directItem = NSMenuItem(title: "全局直连模式", action: #selector(handleTrayRoutingDirect), keyEquivalent: "")
    directItem.target = self
    self.routingDirectItem = directItem
    menu.addItem(directItem)

    menu.addItem(NSMenuItem.separator())

    let proxyItem = NSMenuItem(title: "系统代理模式", action: #selector(handleTrayInboundProxy), keyEquivalent: "")
    proxyItem.target = self
    self.inboundProxyItem = proxyItem
    menu.addItem(proxyItem)

    let tunItem = NSMenuItem(title: "TUN 虚拟网卡模式", action: #selector(handleTrayInboundTun), keyEquivalent: "")
    tunItem.target = self
    self.inboundTunItem = tunItem
    menu.addItem(tunItem)

    menu.addItem(NSMenuItem.separator())

    let exitItem = NSMenuItem(title: "完全退出（断开代理）", action: #selector(handleTrayExit), keyEquivalent: "q")
    exitItem.target = self
    menu.addItem(exitItem)

    item.menu = menu
    self.statusItem = item
  }

  private func applyTraySpeed(
    connected: Bool,
    showSpeed: Bool,
    downKB: Double,
    upKB: Double,
    routingMode: String,
    inboundMode: String
  ) {
    updateAppNapAssertion(connected: connected)
    guard let button = statusItem?.button else { return }

    let stateKey = "\(connected)|\(routingMode)|\(inboundMode)"
    if stateKey != lastTrayStateKey {
      lastTrayStateKey = stateKey
      let modeLabel: String
      let symbolName: String
      let modeColor: NSColor
      if !connected {
        modeLabel = "待命"
        symbolName = "bolt.slash.fill"
        modeColor = NSColor(srgbRed: 0.39, green: 0.45, blue: 0.55, alpha: 1.0)
      } else if routingMode == "global" {
        modeLabel = "全局代理"
        symbolName = "globe"
        modeColor = NSColor(srgbRed: 0.23, green: 0.51, blue: 0.96, alpha: 1.0)
      } else if routingMode == "direct" {
        modeLabel = "全局直连"
        symbolName = "arrow.right.circle.fill"
        modeColor = NSColor(srgbRed: 0.96, green: 0.62, blue: 0.04, alpha: 1.0)
      } else {
        modeLabel = "智能规则"
        symbolName = "bolt.fill"
        modeColor = NSColor(srgbRed: 0.06, green: 0.73, blue: 0.51, alpha: 1.0)
      }
      let engineSuffix = connected ? (inboundMode == "tun" ? " · TUN" : " · 系统代理") : ""
      statusMenuItem?.title = "你追我呀 Proxy · \(modeLabel)\(engineSuffix)"
      toggleConnMenuItem?.title = connected ? "断开代理连接" : "开启代理连接"
      routingRuleItem?.state = routingMode == "rule" ? .on : .off
      routingGlobalItem?.state = routingMode == "global" ? .on : .off
      routingDirectItem?.state = routingMode == "direct" ? .on : .off
      inboundProxyItem?.state = inboundMode == "systemProxy" ? .on : .off
      inboundTunItem?.state = inboundMode == "tun" ? .on : .off

      if #available(macOS 11.0, *),
         var img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "CatchMe Proxy") {
        if #available(macOS 12.0, *), connected {
          let config = NSImage.SymbolConfiguration(paletteColors: [modeColor])
          if let colored = img.withSymbolConfiguration(config) {
            img = colored
          }
          img.isTemplate = false
        } else {
          img.isTemplate = true
        }
        button.image = img
      }
    }

    let speedTitle = (connected && showSpeed)
      ? " ↓\(formatCompactSpeed(downKB)) ↑\(formatCompactSpeed(upKB))"
      : ""
    if speedTitle != lastTraySpeedTitle {
      lastTraySpeedTitle = speedTitle
      if !speedTitle.isEmpty {
        button.attributedTitle = NSAttributedString(
          string: speedTitle,
          attributes: [.font: traySpeedFont]
        )
        if #available(macOS 11.0, *), button.image != nil {
          button.imagePosition = .imageLeading
        }
      } else {
        button.attributedTitle = NSAttributedString(string: "")
        if #available(macOS 11.0, *), button.image != nil {
          button.imagePosition = .imageOnly
        } else {
          button.title = "⚡"
        }
      }
    }
  }

  private func formatCompactSpeed(_ kb: Double) -> String {
    if kb <= 0.5 { return "0K" }
    if kb >= 1024.0 {
      return String(format: "%.1fM", kb / 1024.0)
    }
    return "\(Int(kb.rounded()))K"
  }

  @objc private func handleOpenMainWindow() {
    showMainWindow()
  }

  @objc private func handleTrayToggleConnection() {
    windowChannel?.invokeMethod("onTrayToggleConnection", arguments: nil)
  }

  @objc private func handleTrayRoutingRule() {
    windowChannel?.invokeMethod("onTraySetRoutingMode", arguments: "rule")
  }

  @objc private func handleTrayRoutingGlobal() {
    windowChannel?.invokeMethod("onTraySetRoutingMode", arguments: "global")
  }

  @objc private func handleTrayRoutingDirect() {
    windowChannel?.invokeMethod("onTraySetRoutingMode", arguments: "direct")
  }

  @objc private func handleTrayInboundProxy() {
    windowChannel?.invokeMethod("onTraySetInboundMode", arguments: "systemProxy")
  }

  @objc private func handleTrayInboundTun() {
    windowChannel?.invokeMethod("onTraySetInboundMode", arguments: "tun")
  }

  @objc private func handleTrayExit() {
    windowChannel?.invokeMethod("onTrayExitRequested", arguments: nil)
  }

  private func showMainWindow() {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    mainWindow?.makeKeyAndOrderFront(nil)
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if allowTerminate {
      return true
    }
    windowChannel?.invokeMethod("onCloseRequested", arguments: nil)
    return false
  }
}
