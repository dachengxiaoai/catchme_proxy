# sing-box Binary Rule-Set (.srs) Assets Directory

在生产打包时，通过 `core_builder/fetch_rules.ps1`（或 `Makefile`）自动拉取最新精简版二进制规则集：
- `geosite-cn.srs`（大陆常见域名直连）
- `geoip-cn.srs`（大陆 IP 段直连）
- `geosite-geolocation-!cn.srs`（海外域名智能代理）
- `geosite-category-ads-all.srs`（全平台隐私追踪与广告拦截）

使用 `.srs` 预编译规则集可将 iOS `PacketTunnelProvider` 峰值内存控制在 28MB 以内（远低于 iOS 50MB 内存上限）。
