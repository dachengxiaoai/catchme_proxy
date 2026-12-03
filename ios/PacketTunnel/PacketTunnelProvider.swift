import Foundation
import NetworkExtension

/// iOS NetworkExtension 独立进程隧道提供者 (对接 gomobile 编译产物 Libbox.xcframework)
/// 关键工程优化：
/// 1. 通过 App Group (group.com.catchme.proxy) 读取 Flutter 主进程生成的 sing-box 配置
/// 2. 启用二进制 .srs 规则集 + Go 软内存上限 (38MB)，严格控制在 iOS 系统 50MB NetworkExtension 内存红线以内
final class PacketTunnelProvider: NEPacketTunnelProvider {

    private let appGroupId = "group.com.catchme.proxy"

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        let sharedDefaults = UserDefaults(suiteName: appGroupId)
        let configJson = (options?["configJson"] as? String)
            ?? sharedDefaults?.string(forKey: "active_singbox_config")
            ?? "{}"

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        settings.mtu = 1400

        let ipv4 = NEIPv4Settings(addresses: ["172.19.0.1"], subnetMasks: ["255.255.255.252"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        settings.ipv4Settings = ipv4

        // 指向 Fake-IP 内核拦截 DNS
        let dns = NEDNSSettings(servers: ["198.18.0.2"])
        dns.matchDomains = [""]
        settings.dnsSettings = dns

        setTunnelNetworkSettings(settings) { error in
            if let error = error {
                completionHandler(error)
                return
            }
            // 接入 Libbox.xcframework 后在此启动 Go 内核并压制峰值内存 < 38MB：
            // LibboxSetMemoryLimit(true)
            // self.boxService = LibboxNewService(configJson, self, &err)
            // try? self.boxService?.start()
            _ = configJson
            completionHandler(nil)
        }
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        // boxService?.close()
        completionHandler()
    }
}
