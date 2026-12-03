# 你追我呀 (CatchMe Proxy) — 全平台代理客户端

支持 **Windows / macOS / iOS / Android** 四端一套代码的现代高颜值网络代理产品（**Flutter 3.x + sing-box 全协议内核**）。

---

## 核心特性一览

1. **市面上主流与前沿协议全覆盖**：
   - `VLESS` (XTLS-Vision / Reality / WS / gRPC / HTTPUpgrade)
   - `Hysteria 2`、`TUIC v5`、`AnyTLS`、`Trojan`、`VMess`
   - `Shadowsocks` (含 `SS-2022` 全系列)、`WireGuard` (含 WARP 链式配置)、`NaiveProxy`、`SOCKS5 / HTTP`
2. **多源灵活导入**：
   - **地址与剪贴板导入**：全自动嗅探识别通用 Base64 订阅、Clash / Mihomo YAML、sing-box 原生 JSON、SIP008、单行或多行分享 URI。
   - **二维码识别**：移动端摄像头实时扫码 + 桌面端/移动端本地截图二维码图片一键识别。
   - **手动可视化节点配置**：表单化新建全协议自建节点。
3. **透明可观测的延迟与消耗统计**：
   - 并发 `URL-Test`（端到端 HTTPS `generate_204` 真连接延迟）+ 4格动态信号色标。
   - 三次贝塞尔平滑双轨实时上下行速率面积图 + 本次会话总消耗 + 单节点累计消耗 + 机场订阅 `Subscription-Userinfo` 剩余套餐流量进度条与到期日提醒。
4. **完备的系统流量接管与防泄漏**：
   - 分流模式支持：**智能规则分流（非全局：国内直连 / 海外走代理 / 广告拦截）**、**全局代理**、**全局直连**。
   - 接管方式支持：**系统代理模式 (HTTP/SOCKS5)** 与 **TUN 虚拟网卡增强模式**（接管终端命令行与全端游 UDP）。
   - **Fake-IP + DoH 防 DNS 污染/泄漏**、**Android 分应用绕过国内常用 App**、**iOS 50MB NetworkExtension 低内存优化**、**桌面端异常断网自动恢复保护**。
5. **三套高定毛玻璃主题皮肤 + V2 商业化面板平滑扩展**：
   - 内置 **极光暗夜 / 纯净冰川 / 赛博霓虹** 三套皮肤；同时已预留 `V2BoardXboardAuthAdapter`，后期无需重构即可切换为带账号登录与套餐商城的商业客户端。

---

## 项目目录说明

- [docs/PRD.md](docs/PRD.md)：完整产品需求规格书
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)：四端架构设计与 V2 商业演进方案
- [docs/prototype.html](docs/prototype.html)：可直接双击在浏览器打开体验的双形态高保真交互原型
- `lib/core/parser/`：全协议 URI / Base64 / Clash YAML / sing-box JSON 统一解析引擎
- `lib/core/config_compiler/`：`sing-box` 1.10+ 标准配置编译器（含 Fake-IP DNS 与 `.srs` 分流规则）
- `lib/core/engine/` & `lib/core/clash_api/`：跨四端内核生命周期桥接与实时速率/延迟/连接监控客户端
- `lib/features/`：仪表盘、全协议节点页、订阅与扫码导入弹窗、活跃连接矩阵、防泄漏设置页与 V2 套餐商城
- `android/` & `ios/` & `core_builder/`：Android `VpnService`、iOS `PacketTunnelProvider` 与桌面端 TUN 提权守护服务源码
- [.github/workflows/build_all_platforms.yml](.github/workflows/build_all_platforms.yml)：一键云端自动构建 Win / macOS / Android / iOS 四端安装包流水线

---

## 快速启动指南

### 1. 本机运行调试（以 Windows 为例）
安装 Flutter SDK (3.22+) 后，在项目根目录执行：

```powershell
# 补齐 Flutter 各平台标准构建宿主文件（不会覆盖已编写的业务与原生桥接代码）
flutter create . --platforms=windows,macos,android,ios

# 拉取依赖并运行单元测试
flutter pub get
flutter test

# 启动 Windows 桌面客户端
flutter run -d windows
```

> **内核自动识别**：客户端在 Windows 下会自动查找应用同级 `cores/sing-box.exe`（也会自动兼容本机已有的 `D:\Tools\v2rayN-windows-64\bin\sing_box\sing-box.exe`），连接时即刻驱动真实 `sing-box` 隧道！

### 2. 免 Mac 电脑一键打包四端客户端
将本仓库推送至 GitHub，进入 **Actions -> Build All 4 Platforms -> Run workflow**，即可全自动并行编译并下载：
- `CatchMeProxy-Windows-x64`（含内置 `sing-box.exe`）
- `CatchMeProxy-macOS-App`
- `CatchMeProxy-Android-APK`（分架构精简安装包）
- `CatchMeProxy-iOS-Unsigned`（可通过 AltStore / TrollStore / 企业证书签名安装）
