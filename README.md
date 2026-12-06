# Harvest iOS 原生版

Harvest 的 SwiftUI 客户端，与 `harvest_flutter` 共用后端。支持 iOS 17 及以上，iOS 26 及以上使用系统 Liquid Glass 导航。

当前版本为 **2026.1205.01 (304)**，App 与两个 Safari 扩展的版本一致。

## 下载安装

1. 从 [GitHub Releases](https://github.com/xiaojun5270/harvest-SwiftUI-ios/releases) 下载版本 IPA，也可在 [GitHub Actions](https://github.com/xiaojun5270/harvest-SwiftUI-ios/actions/workflows/build-unsigned-ipa.yml) 下载构建产物。
2. 使用兼容的侧载工具为未签名 IPA 签名并安装。
3. 打开 App，填写 Harvest 后端的 HTTP 或 HTTPS 地址并登录。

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
- 推送 `main` 会触发未签名 IPA 构建，产物保留 30 天。推送 `v*` 标签时发布 Release 和 SHA-256 校验文件。[构建工作流](.github/workflows/build-unsigned-ipa.yml)

## 最新更新

**2026.1205.01 (304) · 2026-12-06**

- 消息按日期分组，支持筛选未读。站点、TG 签到和任务消息使用不同图标，摘要去掉重复标题。
- 站点新增架构多选筛选，条件会保存在本机。
- 影视资讯补齐 TMDB 最新电影与剧集，TMDB 列表、豆瓣热门及榜单支持加载后续页，豆瓣电影和剧集可分别选择标签。
- 站点编辑新增一键复制与清空，覆盖用户 ID、用户名、邮箱、Passkey、Authkey、Cookie、LocalStorage、User-Agent 和代理地址。

## 相关文档

- [完整更新记录](CHANGELOG.md)
- [功能迁移与验证清单](MIGRATION_AUDIT.md)
- [第三方资源声明](THIRD_PARTY_NOTICES.md)
