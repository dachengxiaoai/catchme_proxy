# 「你追我呀」(CatchMe Proxy) 全平台技术架构设计文档

- **核心技术栈**：Flutter 3.x (Dart 3) + sing-box (Go 1.22+ / libbox)
- **状态管理与依赖注入**：Riverpod 2.x + Freezed + GoRouter
- **本地存储**：Drift (SQLite，存储订阅、节点、自定义规则与历史流量记录) + FlutterSecureStorage (存储敏感凭据与 V2 Token)

---

## 1. 总体分层架构图

```mermaid
flowchart TB
    subgraph UI["表现层 Presentation Layer (Flutter 自适应四端 UI)"]
        AdaptiveShell["Adaptive Shell (桌面侧边栏 NavigationRail / 移动底部 NavigationBar)"]
        Pages["Dashboard | 节点策略组 | 订阅中心 | 实时连接 | 规则与设置 | (V2预留: 账号/商店)"]
    end

    subgraph Domain["领域与状态层 Domain & Application Layer (Riverpod)"]
        ProxyController["ProxyLifecycleNotifier (连接状态机 / 模式切换)"]
        ProfileManager["ProfileService (订阅拉取 / 多格式统一解析器 / 定时更新)"]
        TelemetryStream["TelemetryService (实时上下行速率 / Clash API WebSocket / gRPC 流)"]
        AuthFacade["Auth & Billing Facade (V1: LocalNoAuth | V2: Xboard/V2Board Adapter)"]
    end

    subgraph Bridge["跨语言与平台桥接层 Core & Platform Bridge"]
        ConfigBuilder["SingBoxConfigGenerator (将统一节点模型+路由规则+DNS编译为标准 sing-box JSON)"]
        DesktopBridge["Desktop Engine Bridge (gRPC / Named Pipe + Privileged Helper Service + 系统代理/托盘)"]
        AndroidBridge["Android Engine Bridge (MethodChannel + EventChannel -> VpnService + libbox.aar)"]
        IOSBridge["iOS Engine Bridge (NetworkExtension PacketTunnelProvider + App Group IPC + Libbox.xcframework)"]
    end

    subgraph Core["代理内核层 Core Engine (Go / sing-box)"]
        SingBox["sing-box Core (VLESS/VMess/HY2/TUIC/Trojan/SS/WG/Naive + Fake-IP DNS + SRS Rules + TUN Stack)"]
    end

    UI --> Domain
    Domain --> Bridge
    Bridge --> Core
```

---

## 2. 四端内核集成与系统权限方案（核心难点攻克）

桌面端与移动端的操作系统安全沙盒完全不同，因此桥接层采用 **统一抽象接口 `CoreEnginePlatform`，双轨底层实现**：

### 2.1 Windows & macOS（守护进程 + 双模式架构）
桌面端支持 **系统代理 (System Proxy)** 与 **虚拟网卡 (TUN)** 两种接管方式：
1. **系统代理模式（免管理员权限）**：
   - Flutter 主进程以普通权限拉起内置 `sing-box` 子进程（开启 `mixed` HTTP/SOCKS5 本地入站端口，默认 `127.0.0.1:7890`），并通过系统 API 设置系统代理（Windows 修改注册表 `Internet Settings` 并调用 `InternetSetOption` 立即生效；macOS 调用 `networksetup`）。
2. **TUN 模式（需管理员/Root 权限）**：
   - 避免每次打开软件都触发烦人的 UAC / 密码弹窗，设计一个极简的 Go 编写系统级守护服务 **`catchme-helper-service`**：
     - **Windows**：注册为 Windows Service (`LocalSystem` 权限开机随系统待命)，通过仅限当前登录用户 SID 访问的 **Named Pipe (`\\.\pipe\catchme_service`)** 与 Flutter UI 安全通信（做二进制签名路径校验，防止本地提权攻击）。
     - **macOS**：通过 `SMAppService` / `PrivilegedHelperTools` 注册后台守护进程，通过 Unix Domain Socket 通信。
   - 开启 TUN 时，UI 将生成的 `sing-box` JSON 配置发给守护服务，由守护服务创建 `wintun.dll`（Windows）或 `utun`（macOS）虚拟网卡接管全系统 TCP/UDP。
3. **异常断网自愈保护**：
   - 独立守护协程监听 UI 主进程心跳；若 UI 被任务管理器强杀或断电重启，守护进程自动清理残留系统代理注册表项与路由表，确保用户不会出现“关了软件上不了网”的情况。

### 2.2 Android（VpnService + Gomobile `libbox.aar`）
1. 使用官方 `sing-box/experimental/libbox` 通过 `gomobile bind` 编译生成 `libbox.aar`（包含 `arm64-v8a`, `armeabi-v7a`, `x86_64`）。
2. Android 原生层（Kotlin）实现 `CatchMeVpnService : VpnService()`, 实现 `libbox.PlatformInterface`：
   - **`openTun()`**：调用 `VpnService.Builder()` 配置虚拟网卡 IP（如 `172.19.0.1/30`）、路由、DNS，并根据用户的 **分应用代理设置** 调用 `addAllowedApplication` / `addDisallowedApplication`，最后 `establish()` 拿到 `ParcelFileDescriptor.detachFd()` 传回 Go 内核。
   - **`autoDetectInterfaceControl(fd)`**：调用 `VpnService.protect(fd)` 保护代理节点自身的出站 Socket，防止代理流量死循环再次进入 TUN。
   - 前台常驻通知（Foreground Service Notification）实时更新上下行速率，并提供 `TileService` 下拉通知栏快捷磁贴。

### 2.3 iOS（NetworkExtension + App Group + 50MB 极限内存优化）
1. 使用 `gomobile` 编译生成 `Libbox.xcframework`。
2. Xcode 工程包含两个 Target：
   - **`Runner` (Flutter 主应用)**：负责 UI 交互、扫码、订阅拉取与解析、配置生成，将最终 JSON 写入 **App Group 共享目录** (`group.com.catchme.proxy`)。
   - **`PacketTunnel` (NetworkExtension Target, Swift)**：继承 `NEPacketTunnelProvider`，读取 App Group 中的配置并启动 `LibboxNewService`。
3. **跨进程实时通信（App <-> Extension）**：
   - `libbox` 内置基于 App Group Unix Socket 的 `CommandServer` / `CommandClient`：当主 App 在前台打开时，直接连接该本地 Socket 实时订阅毫秒级上下行网速、节点测速结果、活跃连接列表与内核日志。
4. **突破 iOS 50MB 内存限制专项措施**：
   - 严禁加载传统的 `.dat` (v2ray geoip/geosite) 大文件，全面使用 sing-box 预编译二进制规则集 **`.srs` (Rule-Set)**。
   - 在 Extension 进程启动时设置 Go 运行时软内存上限：`debug.SetMemoryLimit(38 * 1024 * 1024)` 并调优 `GOGC=50`，确保峰值物理内存稳定在 28~36MB。

---

## 3. 全协议订阅解析与统一配置编译器 (`UnifiedProfileParser`)

为了兼容市面上所有机场和自建脚本，客户端内置纯 Dart 实现的多格式解析与转换引擎：

```mermaid
flowchart LR
    Input["输入源 (URL / 二维码 / 剪贴板 / 本地文件)"] --> Sniffer["格式嗅探器 FormatSniffer"]
    Sniffer -->|原生 JSON| SBJson["sing-box JSON 校验与标准化"]
    Sniffer -->|YAML 特征| ClashConv["Clash / Mihomo YAML 转换器"]
    Sniffer -->|Base64 / URI Scheme| UriParser["通用 URI 解析器 (vless/vmess/hy2/tuic/trojan/ss/wg/socks)"]
    Sniffer -->|SIP008| SipParser["SIP008 JSON 解析器"]

    SBJson --> UnifiedIR["统一中间表示层 UnifiedProfileIR (OutboundNodes + ProxyGroups + SubscriptionMeta)"]
    ClashConv --> UnifiedIR
    UriParser --> UnifiedIR
    SipParser --> UnifiedIR

    UnifiedIR --> Compiler["SingBoxConfigCompiler (注入 Inbound + Fake-IP DNS + SRS 分流规则 + ClashAPI 控制端)"]
    Compiler --> FinalConfig["最终可执行 config.json"]
```

- **Clash API 兼容层妙用**：在生成的 `sing-box` 配置中默认启用 `experimental.clash_api`（监听本地随机或指定回环端口并携带随机 Secret Token），使得桌面端和移动端均可通过标准 WebSocket 流（`/traffic`、`/memory`、`/connections`、`/logs`）以及 REST 接口（`/proxies/{name}/delay` 并发 URL-Test 测速、无感热切换节点）与内核高效交互，无需每次切节点都重启整个 TUN 网卡！

---

## 4. DNS 防泄漏与智能分流架构

默认生成的 `sing-box` DNS 与路由流水线设计如下，兼顾**国内秒开不减速**与**海外零污染防泄漏**：

1. **DNS 服务器池**：
   - `dns-remote`：通过当前代理出站访问 `https://1.1.1.1/dns-query`（解析海外域名）。
   - `dns-direct`：本地直连访问 `https://223.5.5.5/dns-query`（解析国内域名与代理服务器自身域名 `outbound`）。
   - `dns-fakeip`：`198.18.0.0/15`（IPv4）与 `fc00::/18`（IPv6）虚拟 IP 池。
2. **工作流（Fake-IP 开启时）**：
   - 当浏览器或游戏发起域名查询：
     1. 若命中 `geosite-cn` 或私有域名 -> 直接由 `dns-direct` 返回真实国内 IP，后续连接走 `DIRECT`。
     2. 若命中广告规则 `geosite-category-ads-all` -> 直接阻断返回 `rcode://refused`。
     3. 其他域名 -> 立即毫秒级返回一个 Fake-IP（如 `198.18.0.25`）并在内核建立映射表；当应用向 `198.18.0.25` 发起连接时，sing-box 自动还原真实域名并通过远端代理节点进行无污染解析与转发，彻底消灭本地 DNS 抢答污染与 WebRTC/DNS 泄漏。

---

## 5. 目录结构规划（Monorepo 四端一体 + V2 插件化预留）

```text
catchme_proxy/
├── docs/                           # PRD、架构设计与协议规范文档
├── core_builder/                   # Go 编译脚本与守护服务源码 (编译各端 sing-box 二进制 / libbox.aar / xcframework)
│   ├── service_daemon/             # Win/Mac 提权 TUN 守护服务源码
│   └── Makefile                    # 一键交叉编译四端内核产物
├── lib/
│   ├── main.dart                   # 应用入口与全局异常捕获
│   ├── app/
│   │   ├── router/                 # GoRouter 路由表与桌面/移动自适应外壳 AdaptiveScaffold
│   │   └── theme/                  # 深色/浅色主题 Token 与自适应排版
│   ├── core/
│   │   ├── engine/                 # CoreEnginePlatform 抽象接口及 Desktop / Android / iOS 实现
│   │   ├── clash_api/              # 对接 sing-box 内置 Clash API 的实时速率/测速/连接管控客户端
│   │   ├── parser/                 # 多协议 URI (vless/vmess/hy2/tuic/ss/trojan/wg) 与 Clash YAML 解析器
│   │   ├── config_compiler/        # sing-box 完整 JSON 配置生成器 (DNS/TUN/Rules/Outbounds)
│   │   ├── qrcode/                 # 移动端相机扫码 + 桌面端屏幕截图二维码识别器
│   │   └── storage/                # Drift 数据库表结构与本地配置持久化
│   ├── features/
│   │   ├── dashboard/              # 首页大开关、模式切换、实时流量波形图、IP归属检测
│   │   ├── proxies/                # 策略组、节点列表、并发 URL-Test 延迟测速、节点可视化编辑表单
│   │   ├── profiles/               # 订阅列表、已用流量/到期进度条、二维码/URL导入弹窗
│   │   ├── connections/            # 活跃连接实时监控、按进程/域名过滤、一键断开
│   │   ├── rules_settings/         # 分流规则编辑、Android 分应用代理、DNS/TUN/端口/开机自启设置、日志中心
│   │   └── commercial_v2/          # [V2 商业化预留模块]
│   │       ├── auth_adapter.dart   # 抽象 AuthProvider (V1 默认 LocalGuestAdapter，V2 切换 XboardV2BoardAdapter)
│   │       ├── store/              # 套餐购买与支付预留视图
│   │       └── ticket/             # 工单与系统公告预留视图
├── windows/                        # Windows 原生壳、系统托盘、注册表代理与 WinTun 集成
├── macos/                          # macOS 原生壳、MenuBar 状态栏与 Network Helper
├── android/                        # Android VpnService、QuickSettings Tile、分应用列表读取
└── ios/                            # iOS 主工程 + PacketTunnel NetworkExtension Target + App Group 配置
```

---

## 6. V1 -> V2 商业化零重构升级路径说明

为了让前期工具版代码干净纯粹，同时后期接面板时不推翻重来：
1. **配置驱动 (`AppFlavorConfig`)**：
   - `AppMode.standaloneTool`（V1 当前激活）：隐藏登录墙与商城入口，开放全部自定义导入、节点手动编辑与分享二维码功能。
   - `AppMode.brandedCommercial`（V2 后期开启）：启动时校验 `AuthRepository`，登录后调用面板 `/api/v1/user/getSubscribe` 自动注入官方托管订阅卡片，并可根据运营策略开启 `encryptManagedNodes: true`（在 UI 上隐藏官方节点的底层 IP/端口详情，仅展示地区名、负载倍率与延迟）。
2. **面板协议适配层**：已抽象 `PanelApiClient` 接口，后期只需实现 `V2BoardApiClient` 或 `XboardApiClient` 即可在 2~3 天内完成商业版闭环交付。
