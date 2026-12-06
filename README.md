# Harvest iOS 原生版

Harvest 的 SwiftUI 客户端，与 `harvest_flutter` 共用后端。支持 iOS 17 及以上，iOS 26 及以上使用系统 Liquid Glass 导航。

当前版本为 **2026.1206.01 (305)**，App 与两个 Safari 扩展的版本一致。

## 下载安装

1. 从 [GitHub Releases](https://github.com/xiaojun5270/harvest-SwiftUI-ios/releases) 下载版本 IPA，也可在 [GitHub Actions](https://github.com/xiaojun5270/harvest-SwiftUI-ios/actions/workflows/build-unsigned-ipa.yml) 下载构建产物。
2. 使用兼容的侧载工具为未签名 IPA 签名并安装。
3. 打开 App，填写 Harvest 后端的 HTTP 或 HTTPS 地址并登录。

安装后的版本可在「设置 → 关于 → App 更新」检查更新、查看记录和下载安装包。下载经 SHA-256 校验后，可通过系统分享交给签名工具。

## 功能

- **仪表盘**　查看上传、下载、实时速度、月度对比和站点分布。卡片支持隐藏和排序，常用页面优先显示本地缓存。
- **站点**　搜索、多条件筛选、排序、签到、等级查看、配置编辑和批量导入。支持自定义图标、GIF 和 WebKit 内置浏览器。
- **下载器**　管理 qBittorrent 和 Transmission，查看实时速度、任务统计和种子详情，支持分类、限速和批量替换 Tracker 域名。
- **搜索与资讯**　资源搜索支持增量结果、筛选和推送到下载器。TMDB、豆瓣资讯可在设置中启用。
- **任务与管理**　查看计划任务、执行记录和消息，支持备份与日志管理。AI 管理与 RSS 订阅可在「功能开关」启用。App 附带收割机助手与 CookieCloud Safari 扩展。

## Telegram 签到

部署 `harvest-tg-checkin` 后，在「站点 → TG 签到 → 账号」填写服务地址和容器配置中的 `TG_SERVICE_TOKEN`。完成 Telegram 授权后可识别或导入 Bot、编辑签到命令、手动签到和查看执行记录。

定时签到、代理和企业微信通知由 Docker 服务负责。容器运行时，App 关闭后定时计划仍会执行。[服务部署文档](https://github.com/xiaojun5270/harvest-tg-checkin)

## 开发与构建

- 使用 macOS 和 Xcode 26 或更高版本。打开 `Harvest.xcodeproj`，选择 `Harvest` 方案和模拟器。真机调试时配置 Apple 开发团队。
- 推送 `main` 会触发未签名 IPA 构建，产物保留 30 天。发布标签使用 `v<版本号>` 或 `v<版本号>+<构建号>`，与 IPA 内版本一致。Release 会附上 IPA、SHA-256、`update.json` 和对应的更新日志。[构建工作流](.github/workflows/build-unsigned-ipa.yml)

## 最新更新

**2026.1206.01 (305) · 2026-12-06**

- 优化站点列表滑动、图标加载和快照写入。
- 种子详情支持单条 Tracker 编辑。种子列表加载失败时可重试，详情概览保留状态、进度等信息。
- 种子页加入上传和下载速度曲线，并优化实时更新与大列表排序。

## 使用声明

Harvest iOS 是独立客户端。第三方站点、服务及商标归各自权利人所有。请仅用于你有权访问的账号、服务器和资源，并遵守适用法律、版权和站点规则。软件按 [MIT 许可证](LICENSE) 的条款提供。

## 相关文档

- [完整更新记录](CHANGELOG.md)
- [功能迁移与验证清单](MIGRATION_AUDIT.md)
- [第三方资源声明](THIRD_PARTY_NOTICES.md)
- [隐私说明](PRIVACY.md)
