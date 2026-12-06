# iOS Native Migration Audit

Audit date: 2026-12-06

Reference: the Flutter implementation in the parent repository and its active
UI/service call sites.

## Scope and Current Status

This audit maps the active Flutter mobile workflows to native iOS screens and
service calls. It is a living source-level checklist, not a certification that
the two clients are already identical at runtime. The native target declares 87
`APIPath` entries and currently references 86 of them, including all three
first-run setup endpoints.
Flutter constants not mirrored as product screens are interceptor-only auth
routes, inactive feature constants, or alternate trailing-slash forms.

The confirmed gaps found in the latest comparison have been implemented below.
An authoritative 1:1 result still requires an Xcode 26 build, API integration
pass, and device testing against a reachable Harvest server.

## 2026-12-06 下载器同步

- 对比 Flutter `f969ef40` 到 `b4685658` 的 11 个提交。
- 在原生种子详情接入 qBittorrent 单条 Tracker 修改与 Transmission 列表修改，补齐种子列表加载失败重试和详情刷新保留数据。
- 按条目合并实时种子数据，预计算排序键，合并高频速度帧，复用列表已有的下载器匹配逻辑、稳定标识和搜索防抖。
- 种子刷新区域增加当前下载器速度历史，列表保留已有的进度百分比。桌面侧栏、并排详情面板和鼠标提示对应桌面布局。
- App 和两个 Safari 扩展统一为 `2026.1206.01+305`。

## 2026-12-06 原生同步

- 对比 Flutter `c90ac389` → `f969ef40` 的 5 个提交。
- 站点筛选新增架构多选，读取后端站点配置的 `structure` 字段，并与已有筛选条件一起生效。
- 站点编辑同步 9 个字段的复制和清空快捷操作。复制内容只保存在本机剪贴板，5 分钟后过期。
- App 和两个 Safari 扩展统一为 `2026.1205.01+304`。本次 Flutter 的 Android 构建号修正和 macOS Intel 重新签名属于对应平台的发布流程。

## 2026-12-02 原生同步

- 对比 Flutter `52f9f7c4` → `c90ac389` 的 9 个提交。
- 下载页与种子列表已接入 `PUT /api/option/downloaders/trackers/replace-domain`，支持多下载器或锁定当前下载器。提交携带明确的 `downloader_ids`，取消全选会禁用提交。确认后显示异步任务回执。
- Flutter 侧边栏的授权信息折叠、日期显示与服务器地址复制，落在 iOS 的设置页账号区。
- App 和两个 Safari 扩展均为 `2026.1202.01+303`。Flutter SDK、依赖锁文件、Impeller 和 macOS 安装脚本属于 Flutter 构建链路。

## 2026-11-01 原生同步

对比范围：Flutter `b2e4c7f2` → `52f9f7c4`，共 14 个提交；没有改动 Flutter 源码。

| Flutter 新增能力 | iOS 对应实现 |
| --- | --- |
| AI/RSS 本机持久化开关，默认关闭 | 设置页功能开关与条件入口，qB RSS 菜单跟随 RSS 开关 |
| AI 配置、测试、助手、历史日期与分页、用量、诊断 | `AIManagementFeatures.swift`，全部对应后端路径与 HTTP 方法 |
| 102 个服务预设、8 个快捷指令 | `AIServicePresets.json` 与原生快捷指令；预设数量和名称顺序与 Flutter 校验一致 |
| RSS 源、标签、方案、订阅、历史 | `RSSManagementFeatures.swift`，原生编辑表单与关联选择 |
| 源预览/刷新、默认标签、匹配预览、执行、历史推送 | 与 Flutter 相同的 feeds/tags/plans/subscriptions/history/run 接口 |
| qB RSS 源/文件夹、文章、规则、自动下载、RSS 处理 | `QBRSSManagementFeatures.swift`，含移动、地址更新、已读、重命名和规则匹配接口 |
| 发布版本与 build | 三个原生目标均为 `2026.1101.01+302` |

静态检查覆盖新增 Swift 语法树、Xcode 对象/源文件/资源引用、预设 JSON、版本与端点清单。
Windows 无法执行 Xcode/SwiftUI 类型检查；本次没有连接真实后端执行写操作，接口联调和真机验证仍需进行。

## Latest Corrections

- The Flutter delta from `a5801bcb` through release `b2e4c7f2` was reviewed.
  It rewrites Flutter's custom sheet route to remove layered overlays, applies
  Flutter theme tokens to the site-filter panel, and adds a SafeArea around the
  mobile Flutter search toolbar. Native iOS already uses system SwiftUI sheets,
  native theme controls, and navigation-managed safe areas, so no product or API
  code applies. App and both Safari extension targets are synchronized to
  `2026.1021.01+301`.

- The Flutter delta from `3559697e` through release `a5801bcb` was reviewed.
  It hardens an Android-only `flutter_inappwebview_android` ProGuard patch, fixes
  the exported class name in the Web-only fetch SSE implementation, refreshes
  Flutter dependency locks, and bumps the release. Native SwiftUI uses URLSession
  streaming and a separate unsigned-iOS workflow, so no product code applies.
  App and both Safari extension targets are synchronized to `2026.1013.02+300`.

- The Flutter delta from `afd4be55` through release `3559697e` was reviewed.
  Flutter's fixes keep GoRouter as a single instance to avoid duplicate
  `GlobalKey`s, defer a Riverpod scroll-controller cleanup during widget disposal,
  and add `Stack` ancestors for Flutter `OverlayEntry`/`Positioned` rendering.
  Native SwiftUI has no GoRouter, Riverpod provider disposal, or Flutter overlay
  parent-data path, so no product code was copied. App and both Safari extension
  targets are synchronized to `2026.1011.01+298`.

- The Flutter delta from `96268b5e` through release `afd4be55` was reviewed.
  Its cross-platform product change adds the Douban now-playing endpoint, model,
  cache provider, and first-page section. Native iOS now exposes
  `/api/option/douban/now_playing` as the first Douban collection, parses its nested
  cover/rating/subtitle/line-watch fields through the shared media model, and uses
  the existing concurrent cache-first catalog loader and detail workflow. Flutter's
  Material dependency removal and Web-only fetch SSE split do not apply to native
  SwiftUI/URLSession. App and both Safari extension targets are synchronized to
  `2026.1009.01+297`.

- Telegram check-in Bot definitions now support ordered multi-command workflows
  and configurable panel-button matching. Incoming TDLib reply keyboards are
  handled by sending the selected button text, while inline callback keyboards
  submit their callback payload and wait for the final Bot response. Legacy
  single-command records remain readable; password, Web App, payment, and other
  unsafe interactive button types are reported instead of being activated.
  Retries now apply only to the command that timed out or failed, so completed
  commands are never repeated. Successful and already-completed check-in replies
  are forwarded once through the backend's configured `wechat_work_push` channel;
  notification delivery errors are logged without changing the check-in result.
  Separately persisted counters now feed compact metrics inside each Bot card,
  retaining per-Bot totals beyond the capped execution-history list and migrating
  existing snapshots by deriving their initial counters from history. No global
  cumulative panel is shown above the Bot list.
  Bot setup can also discover private Bot accounts from the loaded Telegram main
  and archive chat lists, with searchable multi-selection, duplicate detection,
  and cached chat identifiers; manual creation remains available.
  Telegram schedule settings now live in the Tasks center's dedicated TG section;
  pulling to refresh the Sites TG list only refreshes chat metadata and never
  starts a check-in run.
  Scheduling is now owned by the app lifecycle and an iOS `BGAppRefreshTask`, so
  opening the Sites or Tasks screen is no longer required to submit or check a
  due run. iOS still controls background wake timing and may defer execution.
  TDLib is lazily initialized only when a TG screen is opened or a background task
  actually wakes the app; ordinary app launch/activation does not create a TDLib
  manager, and foreground polling stops when those screens disappear.

- An iOS-only Telegram check-in workflow was added without extending the Harvest
  backend contract. The Sites screen now includes a Telegram Bot card list with
  local CRUD, Telegram user authorization through TDLib, manual and bulk command
  execution, response keyword matching, timeout/retry handling, persistent run
  history, and foreground schedule checks. API credentials and the TDLib database
  encryption key are held in Keychain; TDLib session data is persisted locally and
  excluded from backup. Scheduled execution is intentionally documented as
  foreground-only because iOS cannot guarantee a permanent client process.

- The Flutter delta from `5e3e3c09` through release `96268b5e` was reviewed.
  It only updates the Android AGP/Kotlin toolchain, refreshes Flutter dependency
  locks, and removes waits on a shadcn menu-overlay close future that stalls on
  Android. Native SwiftUI downloader menu actions update sheet state directly
  and have no equivalent blocking path. No API, model, or product workflow
  changes were introduced. All app and Safari extension configurations are
  synchronized to `2026.0930.01+296`.

- Native downloader presentation was aligned with Flutter after the delta
  review: cards now show both address and torrent path, menu actions expose
  parameter, speed, connection, category, and tag workflows separately, and
  category/tag management uses dedicated large sheets. The editor preserves
  sort order without exposing the Flutter-hidden field, while advanced settings
  retain the same backend preferences API with user-facing labels only.

- Native site editing now mirrors Flutter's configured-mirror workflow. It
  loads website configuration for both new and existing sites, exposes every
  configured URL as a selectable option, matches configuration keys without
  case sensitivity, and retains a custom mirror-address field for values that
  are not present in the configuration list.

- Downloader live metrics now follow Flutter's exact payload semantics instead
  of recursively accepting count aliases. Active, paused, and total counts use
  the live `activeTorrentCount`, `pausedTorrentCount`, and
  `torrentCount`/`torrent_count` fields; qB and Transmission session totals use
  their respective response structures, and current zero values replace stale
  cached counts rather than being discarded.

- The Flutter delta from `c510eeaa` through release `5e3e3c09` was reviewed.
  It contains no API, service, or data-model changes. Native resource search now
  prioritizes the title with more CJK characters, search settings can filter
  sites by name/code/nickname and configured URL hosts, and downloader tools use
  a large mobile sheet. Flutter Material/shadcn migrations do not apply to the
  native SwiftUI target. All app and Safari extension configurations are
  synchronized to `2026.0928.01+295`.

- The Flutter delta from `462ad326` through release `c510eeaa` was reviewed.
  Android build fixes and Flutter Material/shadcn menu changes do not apply to
  the native target. Native SwiftUI already uses the Scene lifecycle, restores
  notice state and the system badge when becoming active, provides native
  long-press context menus, uses primary text colors for site cards, and keeps
  the site editor compact. Notice list/detail titles now explicitly use the
  primary foreground color for dark-mode parity. All native app and Safari
  extension configurations are synchronized to `2026.0918.01+294`.

- The Flutter delta from `6803c5e1` through release `462ad326` was reviewed.
  It only changes Android build tooling and the Flutter iOS CocoaPods/SPM
  plugin-generation pipeline; it adds no backend contract, data-model, or
  product workflow changes. The native project has no Flutter or CocoaPods
  dependency, so those platform-specific build files are intentionally not
  copied. All native app and Safari extension configurations are synchronized
  to Flutter release `2026.0915.02+292`.

- The Flutter delta from `9257e64c` through release `6803c5e1` was rechecked.
  Its September changes migrate Flutter-only dependencies and APIs
  (`shadcn_flutter`, `liquid_glass_easy`, `file_picker`, generated Riverpod/
  Freezed code, and desktop context menus) without changing active backend
  contracts, source data-model fields, or mobile product workflows. Native iOS
  already uses SwiftUI dialogs, menus/context menus, `fileImporter`, and native
  Liquid Glass, so no compatibility shim was ported. The native marketing
  version and build were synchronized to Flutter at `2026.0915.01+290`.

- Torrent filtering now mirrors Flutter's mobile semantics instead of relying
  on broad status-string matches: queued downloads remain under downloading,
  queued uploads remain under seeding, and waiting is limited to checking and
  check-wait states. The native sort picker now exposes all 25 Flutter fields,
  with the same queue-order ascending default, and decodes the required size,
  peer, transfer, limit, path, ratio, and timestamp values. Those values are
  retained in the persistent snapshot, so restored data can still be sorted.
- Uncategorized torrents now expose cumulative download-path categories like
  Flutter. Torrent-to-site matching also consumes website-config Tracker
  domains, including wildcard, multi-host, and host-alias forms, instead of
  depending only on the added site's main URL. The minimal non-sensitive
  matching config is included in the account-scoped download snapshot.
- The compact downloads page still renders downloader modules only, but every
  downloader menu now opens its complete torrent list. That previously
  unreachable native workflow includes persistent cache restoration,
  WebSocket updates, search, status/category/tag/site filters, sorting, detail,
  files, Trackers, `.torrent` export, long-press selection, select-all, bulk
  controls, advanced qBittorrent/Transmission actions, safe data deletion, and
  torrent add/push workflows. A downloader opened from its card remains a locked scope;
  this scope is hidden from the filter count and survives filter reset.
- The not-yet-added site catalog now opens as a searchable native sheet instead
  of a long picker. Search supports case/diacritic folding and the same
  punctuation-insensitive matching used by the main site list, preserves the
  current selection, and applies the selected config defaults immediately.
- Authenticated site browsing now implements native JavaScript alert, confirm,
  and text-input panels instead of dropping dialogs required by some login,
  exchange, posting, and account workflows. Browser navigation exposes an
  in-page loading state plus a recoverable failure view. File inputs retain
  WebKit's enabled-by-default system picker across all supported iOS versions;
  the app does not replace the platform's source or multi-selection behavior.
- Site refresh, sign-in, repeat, create, edit, delete, feature-toggle, import, and
  generated-config save flows now bypass the backend's stale site-list cache
  before updating the persistent snapshot. Saving a generated TOML config also
  refreshes the shared site/config model, and list/detail icons resolve public
  absolute, protocol-relative, and site-relative logos from website configs.
- Site search now keeps Flutter's symbol-insensitive fallback, so compact terms
  such as `mteam` still match names such as `M-Team`. Username and email filters
  normalize surrounding whitespace on both stored and selected values.
- WebKit LocalStorage injection now follows the configured site's base,
  `www`, and mobile host aliases. Token-backed M-Team/Rousi sessions install
  the same narrowly scoped fetch/XHR authorization bridge as Flutter, while a
  per-origin cleared marker prevents the configured credentials from being
  silently restored after the user clears current-site browser data.
- Bonus exchange now exposes completed/total progress, remaining balance, the
  inter-submit countdown, pause/resume, and stop controls throughout a batch.
  Cancellation exits without reporting a request failure and reloads the page
  so the displayed balance can be refreshed.
- Transmission settings now expose and submit only the writable fields used by
  Flutter instead of echoing version, free-space, and other read-only session
  status values. Known qBittorrent and Transmission enums use typed pickers
  while booleans, numbers, text, and structured values retain their native
  editors.
- Browser profile extraction is now available when `page_user` supplies only a
  `{}` UID placeholder, matching Flutter's URL-based UID fallback even when no
  explicit `my_uid_rule` exists.
- Single browser/manual pushes now include a parsed `ids` value just like
  Flutter; the field is no longer deferred until the monkey-push batch branch.
  This preserves the torrent identity needed by generated-link workflows even
  when only one detail URL was intercepted or extracted.
- First-run setup now consumes `database_defaults` from `/api/setup/status`,
  recognizes PostgreSQL aliases, reapplies the correct values when switching
  database type, validates the full TCP port range, and sends the same minimal
  administrator payload as Flutter.
- Dashboard, site-list, and TMDB/Douban catalog responses now use persistent,
  account-scoped session caches. Cached content appears immediately with its
  timestamp, refreshes in the background, survives partial endpoint failures,
  and is removed by the matching local-data cleanup actions.
- The login form now restores the latest matching server, username, and
  Keychain password. History selection restores all three fields before direct
  login, while deleting a history entry also deletes its saved password.
- Download refresh now persists the enabled state, 1-60 second interval, and
  1-60 minute automatic-stop duration. The page exposes its countdown, manual
  pause/resume, immediate refresh, and reconnects WebSockets when settings
  change instead of using hard-coded subscription intervals.
- Site detail now edits all ten Flutter feature flags with optimistic rollback
  and a complete-site PUT. Its full status view covers daily and monthly
  totals, deltas, activity, share ratio, seeding volume/days, bonus per hour,
  and expandable history records.
- IPA fallback links now resolve to the native repository at
  `xiaojun5270/harvest-ios` when the update payload supplies a release file name
  without an absolute URL.
- Downloader listeners now reconcile after refresh, external list changes,
  enable/disable, editing, and deletion. Cancelled listeners cannot clear the
  connection state of their replacements, and one unavailable downloader no
  longer discards the others' torrent data.
- TMDB and Douban searches fail independently and discard stale query results,
  matching the Flutter search serial behavior.
- Search submissions now cancel the previous URLSession/SSE task on resubmit,
  clear, mode change, explicit stop, and view dismissal. Resource batches appear
  while the stream is active and duplicate rows are discarded by stable
  site/torrent identity.
- Site mail and announcements remain separate, the full active Flutter
  condition/sort set is available, and keep-account/graduation filters use the
  loaded site-level configuration.
- Site availability, condition, sort field, and direction now persist with the
  same default-direction rules as Flutter and are included in local UI-data
  cleanup.
- Authorization management now provides the same 20-1000 row page-size choices,
  result ranges, and previous/next paging as Flutter.
- Pausing logs now stops the active poll/SSE task instead of silently discarding
  frames. Resuming reloads a current snapshot before reconnecting, so entries
  produced during the pause are recovered.
- Starting a new media search now clears the previous media result set before
  loading, matching Flutter's submitted-search state. Local UI-data cleanup also
  resets live site/search screens and removes persisted search scope settings.
- TMDB and Douban now use Flutter's disabled-by-default entry behavior, including
  hiding the News tab when both sources are disabled. Site-timeline title mode
  and all seven optional fields now persist with Flutter's defaults and grouping.
- M-Team pushes now lock download-link generation on, and qBittorrent's default
  advanced push parameters are submitted even when the editor section is folded.
- Site decoding now follows Flutter's false defaults for absent availability,
  info, and freeleech flags, while the create form still enables a new site by
  default as Flutter does.
- The site-config generator now offers grouped structured fields, switches, and
  add/edit/delete level controls while retaining a raw TOML mode. Fallback TOML
  generation supports nested tables.
- Site detail, site creation support data, task data, and downloader tool data
  load independently so one optional endpoint cannot erase successful sibling
  results.
- Task-result actions now match Flutter's complete state table: queued results
  can be terminated, only completed results expose record deletion, and status
  aliases share the same waiting/running/success/failure labels.
- Missing managed-user activation flags now default to disabled, and server log
  warning filters send `WARN` while still matching native `WARNING` app records.

## 2026-08-13 Protocol Recheck

- Authentication was rechecked from login through session restoration: HTTP
  and HTTPS server URLs are accepted, ATS explicitly allows HTTP, token pairs
  are found in bare or nested `data`/`result`/`token`/`tokens` payloads, profile
  loading uses the access token, and a 401 refresh submits `refresh` before one
  retry. Login-history removal also removes the matching Keychain password.
- First-run setup and migration payloads match Flutter: database setup sends
  `database_type`, `debug`, and the selected SQLite/PostgreSQL fields; admin
  setup sends `admin_user` and `admin_pass`; TOML import sends `overwrite` plus
  repeated `files` parts; backup, PTPP, PT-depiler, and SQLite imports send the
  expected single `file` part.
- Site create/edit preserves the server object and writes Flutter's complete
  editable field set, including all ten capability switches. Browser storage,
  dialogs, page shortcuts, file inputs, torrent interception, level detail,
  sign history, status charts, and timeline entry points were checked for
  reachability from the native UI.
- Torrent control request bodies were checked command by command against
  `torrent_control_provider.dart`: qBittorrent uses `torrent_hashes`,
  Transmission uses `ids`, and start/pause/recheck/reannounce, queue movement,
  location, category/labels, force start, auto management, super seeding,
  upload/share limits, Tracker replacement, export, and delete flags use the
  same command names and parameter units. Single and monkey-batch push payloads
  also match Flutter's URL/ID, site, Cookie, tags, and advanced-option rules.
- The mobile torrent toolbar was rechecked against `TorrentFilter`,
  `TorrentSort`, `availableCategoriesProvider`, and `TorrentSiteMatcher`: all
  six status choices, all 25 sort choices, path-derived categories, tags, and
  website-config Tracker matching now have native equivalents.
- APP update proxy enablement, selected proxy, and probe results are persisted.
  Copy/download use the effective proxied GitHub URL while browser opening keeps
  the original release URL. Log source paging, filtering, pause/resume snapshot
  recovery, and bounded reconnect behavior were rechecked as reachable.
- The log center now keeps Flutter's three level concepts separate: local/server
  content filtering supports `ALL` through `ERROR`, including `VERBOSE`/`TRACE`
  and `WARN`/`WARNING` aliases; server paging and SSE retain their own query
  threshold; and the persisted APP console threshold exposes
  `VERBOSE/DEBUG/INFO/WARN/ERROR/OFF`. Changing a presentation filter does not
  discard local records or reconnect the server stream. Clear now resets only
  the current view, so reload can recover retained records, while share exports
  the complete persisted APP log as a standard ZIP archive. Copy retains the
  complete currently loaded source even when a display filter is active.
- Persistent torrent snapshots now retain sanitized save paths and Tracker
  announce URLs. Restored results therefore keep path-derived categories,
  save-path and Tracker sorting, and site matching without retaining Tracker
  credential query values or URL user information.

## Performance and Persistent Cache Pass (2026-08-11)

- Removed eager dashboard long-image rendering from startup, pull-to-refresh,
  automatic refresh, cache clearing, and quick actions. The image is now
  rendered only after the share command is selected.
- Replaced downloader and server-monitor one-second `@Published` countdowns
  with deadline-based tasks and localized `TimelineView` labels, preventing the
  full dashboard/download hierarchy from being diffed every second.
- Downloader list data now restores from an account-scoped safe snapshot,
  loads enabled clients concurrently, pre-indexes site domains, caches filtered
  and sorted results, batches speed updates, and ignores unchanged torrent
  WebSocket frames. Live snapshot persistence is throttled.
- Site filtering/sorting is recomputed only after data or filter changes. Log
  filtering is evaluated once per render, while complete log text is built only
  when copy/share is requested.
- Replaced all `AsyncImage` use with a shared public-image cache backed by
  `NSCache` and bounded `URLCache`. URLs containing token, passkey, authkey,
  API-key, signature, secret, or credential query fields use an ephemeral
  memory-only session.
- Added stale-while-revalidate snapshots for downloads, scheduled tasks, and
  notices. Task arguments/result bodies and notice bodies are intentionally
  excluded from those snapshots.
- Persistent business cache entries are isolated by server and username,
  limited to 12 MiB each and 48 MiB total, expire after 45 days, and are
  excluded from backups. Existing cache files are sanitized on first access;
  passwords, Cookie/LocalStorage, authorization data, keys, tokens, passkeys,
  authkeys, and credential-bearing feed URLs are removed without changing the
  original cache timestamp.
- This pass is statically verified on Windows. It does not claim measured frame
  time, memory, energy, or network improvements until Instruments and device
  testing are run from Xcode.

## Verified Functional Coverage

- HTTP and HTTPS authentication, nested token response parsing, refresh retry,
  server-provided first-run database defaults, database/admin setup, Keychain
  credentials, full login-history restoration, direct account switching,
  logout, and complete persistent-data cleanup.
- A single root `NavigationStack`, native system `TabView`, iOS 26 Liquid Glass,
  a material fallback on iOS 17-25, plus persisted appearance, accent, density,
  and type-size controls. Modal sheets own only their independent navigation
  stacks.
- Dashboard overview, trends, server resources, distributions, privacy masking,
  configurable module visibility, refresh settings, current-screen sharing, and
  a dedicated long dashboard image. Dashboard, sites, and news restore
  account-scoped cached data before their live refresh completes.
- Site status, ten editable feature flags, daily/monthly status charts and
  history, separate mail/announcement counts, timeline, level progress, sign-in
  history, add/edit/delete, refresh/sign/repeat, full filtering/sorting, bulk
  upgrade, PTPP/PT-depiler/CookieCloud imports, TOML import, and structured or
  source-mode site-configuration generation. The add flow includes the
  not-yet-added catalog and browser-extracted profile fields.
- Authenticated WebKit browsing with Cookie, LocalStorage, complete custom
  User-Agent handling, configured page shortcuts, credential synchronization,
  torrent/profile extraction, intercepted torrent downloads, current-site
  cleanup, and bonus exchange.
- Downloader lifecycle, connectivity tests, configurable real-time refresh,
  countdown and pause/resume, WebSocket recovery, speed mode, category/tag
  management, tracker replacement, preferences, torrent detail, selection,
  file-directory trees, Tracker display/replacement, bulk controls, advanced
  qBittorrent actions, share limits, manual push, advanced push, and monkey
  push.
- Scheduled-task lifecycle, Cron editing, task results, Markdown result detail,
  active-result termination, history deletion, and torrent-migration assistance.
- TMDB movie/TV/person catalogs and details, Douban hot/rank/Top 250/tags/detail,
  search history, combined media/resource search, filters, limits, cancellable
  and deduplicated incremental SSE results, and downloader push.
- Notice read/delete lifecycle, Markdown detail, unread toolbar badge, iOS app
  badge, local notifications, foreground presentation, and notification-tap
  routing to the notice list.
- APP and server log sources, SSE reconnect, gap-free pause/resume,
  level/search filters, follow mode, font sizing, top/bottom navigation, copy,
  clear, reload, and share.
- Backend options, Telegram/WeChat tools, users, invitations, authorization,
  authorization paging, update logs, program/site updates, speed test, backup
  export/import, legacy import, cache clear, service restart, and APP version
  history.
- APP update payloads in `downloadLinks`, `download_links`, `downloads`, and
  `assets` map/list forms, iOS/IPA filtering, public update-service fallback,
  Markdown release notes, and TestFlight installation.

## Intentional Platform Differences

- Desktop sidebars, window controls, and floating log windows are not applicable
  to iOS. The desktop-only 16-state torrent filter is not mirrored; iOS uses the
  Flutter mobile client's compact status semantics. Other workflows remain
  available in native screens.
- The Flutter client's multiple visual site-card styles are replaced by one new
  native design. All card modules use the requested 24-point continuous radius.
- iOS cannot silently install an unsigned IPA. The app opens an IPA/download
  address or TestFlight; signing and installation remain external operations.
- Native system navigation and controls replace Flutter widget-level styling, so
  visual structure follows iOS conventions while preserving behavior and data.

## Endpoint Notes

- `TOKEN_VERIFY` and `LOGIN_URL` are referenced only by Flutter authentication
  interception, not by a user-facing workflow.
- `AUTH_INFO` only controls visibility of a special-email authorization entry.
- `push_torrent/` versus `push_torrent` is a trailing-slash spelling difference.
- Subscription/resource-management/Flower and several TMDB constants have no
  active Flutter UI call site and therefore are not migration gaps.

## Verification Limits

Tree-sitter syntax parsing, `git diff --check`, plist validation, Xcode project
references, API path use, and asset metadata can be checked on Windows.
SwiftUI/WebKit/UserNotifications type checking, signing, Liquid Glass rendering,
and end-to-end device behavior require Xcode 26 and an iOS 17-26 runtime. The
verification section must therefore not be read as a successful Apple SDK build.
