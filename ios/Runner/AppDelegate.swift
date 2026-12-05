import UIKit
import Flutter
import NetworkExtension

@main
@objc class AppDelegate: FlutterAppDelegate {
    private let appGroupId = "group.com.catchme.proxy"

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        if let controller = window?.rootViewController as? FlutterViewController {
            let channel = FlutterMethodChannel(
                name: "com.catchme.proxy/vpn",
                binaryMessenger: controller.binaryMessenger
            )

            channel.setMethodCallHandler { [weak self] call, result in
                guard let self = self else { return }
                switch call.method {
                case "startVpn":
                    let args = call.arguments as? [String: Any]
                    let configJson = args?["configJson"] as? String ?? "{}"
                    UserDefaults(suiteName: self.appGroupId)?.set(configJson, forKey: "active_singbox_config")
                    self.startPacketTunnel(configJson: configJson, result: result)
                case "stopVpn":
                    self.stopPacketTunnel(result: result)
                case "openUrl":
                    let args = call.arguments as? [String: Any]
                    if let urlString = args?["url"] as? String, let url = URL(string: urlString) {
                        DispatchQueue.main.async {
                            UIApplication.shared.open(url, options: [:]) { success in
                                result(success)
                            }
                        }
                    } else {
                        result(false)
                    }
                default:
                    result(FlutterMethodNotImplemented)
                }
            }
        }
        GeneratedPluginRegistrant.register(with: self)
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    private func startPacketTunnel(configJson: String, result: @escaping FlutterResult) {
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if error != nil {
                result(false)
                return
            }
            let manager = managers?.first ?? NETunnelProviderManager()
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = "com.catchme.proxy.PacketTunnel"
            proto.serverAddress = "CatchMe Proxy Core"
            manager.protocolConfiguration = proto
            manager.localizedDescription = "你追我呀 Proxy"
            manager.isEnabled = true

            manager.saveToPreferences { saveErr in
                if saveErr != nil {
                    result(false)
                    return
                }
                manager.loadFromPreferences { _ in
                    do {
                        try manager.connection.startVPNTunnel(options: [
                            "configJson": configJson as NSString
                        ])
                        result(true)
                    } catch {
                        result(false)
                    }
                }
            }
        }
    }

    private func stopPacketTunnel(result: @escaping FlutterResult) {
        NETunnelProviderManager.loadAllFromPreferences { managers, _ in
            managers?.first?.connection.stopVPNTunnel()
            result(true)
        }
    }
}
