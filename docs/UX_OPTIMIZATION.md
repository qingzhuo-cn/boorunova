# BooruNova 体验优化方案（大更新）

> 目标：在不推翻现有架构（Riverpod + go_router + Hive + 引擎层）的前提下，把「用起来卡手的地方」
> 逐个修掉，并把已有能力补齐成**一致、可见、可配置**的体验。
> 分三批：**P0 硬伤 → P1 能力 → P2 打磨**。每批结束以 `flutter analyze --fatal-infos` +
> `flutter test` 全绿为准，独立提交、可单独回退。

## 进度

| 批次 | 条目 | 状态 |
| --- | --- | --- |
| B1 | 长按恢复快捷菜单/多选（4.1） | ✅ 已完成 + 测试 |
| B1 | 主题拆档：AMOLED / 玻璃与动效解耦 / 列数统一（4.2） | ✅ 已完成 + 测试 |
| B1 | DoH 与 hosts 并存（4.4） | ✅ 已完成 + 测试 |
| B1 | 下载中心三态 + 失败原因 + 判重修复（4.3） | ✅ 三态下载中心、失败原因、判重、存储用量与批量暂停/继续/取消 |
| B1 | 站点整理与添加（4.5） | ✅ onboarding/整行切站/偏好摘要/搜索/添加出路/置顶/引擎家族分组折叠 |
| B2 | 保存的搜索 + 历史升级（5.1） | ✅ 保存的搜索 + 历史升级（排序/评级/站点/置顶/编辑/一键重搜） |
| B2 | 随机一图 + 探索内容块（5.2） | ✅ 随机一图/随机收藏/热门标签/每日热门/收藏速览 |
| B2 | 图集进度/跳转/位置记忆（5.3） | ✅ 含列表封面（首帖懒加载）与详情首图预览 |
| B2 | 查看器信息层/隐藏 UI/填充方式（5.4） | ✅ 含相邻页预加载（张数可调 0–3）与幻灯片循环 |
| B2 | 手势扩展（5.5） | ✅ 关闭方向可选 + 边缘横滑切站 + 网格长按可配置 + 手势页分组/冲突提示/恢复默认 |
| B2 | 设置页可用性（5.6） | ✅ 当前值/恢复默认/两行副标题/设置搜索 |
| B2 | 组合搜索输入 | ✅ 建议插入光标、键盘上下选中、最近组合、回车/搜索按钮提交 |
| B3 | 存储可见性（下载体积） | ✅ formatBytes + 记录体积 |
| B3 | 字号缩放 uiScale / .part 清理 | ✅ |
| B3 | 数据占用明细（图片缓存 / 下载文件 / 数据库分项） | ✅ |
| B3 | 收藏页/历史页统一 Timeline + 长按快捷菜单 | ✅（历史保留评级/时间 caption 与单条删除） |
| B3 | 返回位置保持（首页/探索按 serverId+query+rating 存 offset） | ✅ |
| B3 | 离线缓存浏览（最近成功列表快照 + 离线提示/重试） | ✅ |
| B3 | 边缘横滑切站（默认关闭，手势页可开） | ✅ |
| B3 | HTTP / SOCKS5 代理（接口/探测/下载/图片链路，含认证） | ✅ |
| B3 | 备份导出 ZIP（JSON + 图片清单，导入兼容 JSON/ZIP） | ✅ |
| B3 | 批量下载进度更新聚合（100ms 窗口） | ✅ |
| B3 | 图片解码尺寸复核（瓦片/详情/收藏预览/图标统一口径） | ✅ |
| B3 | 首屏预取（首屏 4 行缩略图）+ 启动阶段耗时埋点 | ✅ |
| B3 | 下载通知 + 可选前台服务（常驻通知/进程保活，默认关闭） | ✅ |
| B3 | 图片链路接管 hosts / DoH / 代理（全局 HttpOverrides） | ✅ |
| B3 | 设计令牌收口 + 文本缩放夹紧 + 点按尺寸/多行标题补漏 | ✅ |
| B3 | 网格长按动作可配置（快捷菜单 / 速览 / 无） | ✅ |
| B3 | 下载中心批量暂停 / 继续 / 取消 | ✅ |
| B3 | 站点按引擎家族分组 / 折叠 | ✅ |
| B3 | 收藏搜索与评级筛选（新功能迭代） | ✅ |
| B3 | 下载记录搜索与多选删除（新功能迭代） | ✅ |
| B3 | 站点多选批量删除（新功能迭代） | ✅ |
| B3 | 图集列表封面（新功能迭代） | ✅ |
| B3 | 热门标签组合搜索（新功能迭代） | ✅ |
| B3 | 跟随系统语言显示解析结果/未知语言说明（新功能迭代） | ✅ |
| B3 | 图集详情首图预览（新功能迭代） | ✅ |
| B3 | 站点健康概览卡片（新功能迭代） | ✅ |
| B3 | 站点健康详情弹窗（新功能迭代） | ✅ |
| B3 | 下载失败原因筛选（新功能迭代） | ✅ |
| B3 | 收藏批量选择与取消收藏（新功能迭代） | ✅ |
| B3 | 搜索历史筛选与批量删除（新功能迭代） | ✅ |
| B3 | 收藏批量分享/导出（新功能迭代） | ✅ |
| B3 | 收藏批量下载所选（新功能迭代） | ✅ |
| B3 | 收藏 JSON 导入恢复（新功能迭代） | ✅ |
| B3 | 图集封面首帖快速预览（新功能迭代） | ✅ |
| B3 | 下载失败条目快速诊断（新功能迭代） | ✅ |
| B3 | 图集批量收藏/下载（新功能迭代） | ✅ |
| B3 | 图集批量分享/导出（新功能迭代） | ✅ |
| B3 | 收尾：全量回归、文档与发布说明 | ✅ |
| B3 | B3 计划项已全部完成，进入回归与文档收尾 | 待做 |



## 最终状态（v1.8.8 收尾）

- 三批 B1 / B2 / B3 计划项全部完成；
- `flutter analyze --fatal-infos`：0 issue；
- `flutter test`：665 passed，39 skipped；
- `flutter build apk --debug`：构建通过；
- 发布说明见 `docs/release_notes/v1.8.8.md`；工程优化项总览见 `docs/OPTIMIZATION_AND_PLUS.md` 的「实施状态」。

---

## 0. 三条主线与取舍

| 主线 | 含义 | 典型条目 |
| --- | --- | --- |
| **少一步** | 同一件事的入口/步骤越少越好 | 长按直接出菜单、搜索条件可保存复用、站点一键切换 |
| **看得见** | 状态、原因、占用、进度都要能在界面上读到 | 下载中心三态、失败原因、存储用量、健康角标 |
| **连得上** | 网络层的解析/重试/缓存可解释、可干预 | DoH 与 hosts 并存、解析测试、连接诊断 |

原则：

1. **先修「功能死」，再加新功能**——例如目前长按被速览占用，多选/批量入口其实不可达。
2. 任何设置都满足三件事：持久化、有默认值、有「恢复默认」；改 schema 必须能读老数据。
3. 同一个交互在所有列表里语义一致（首页/探索/图集/收藏共用同一套手势与布局）。
4. 新增能力必须带测试；涉及网络的要有失败路径用例。
5. 不引入服务端；需要平台能力时优先用纯 Dart 方案。

---

## 1. 审计结论（问题 → 证据）

### 1.1 交互与手势

| 问题 | 证据 | 影响 |
| --- | --- | --- |
| **长按被「速览」独占，多选/批量实际不可达** | `timeline.dart:254` 长按只在 `!selectionMode` 时走 peek，而 `selectionMode` 只能由「已有选中」推出（`home_content.dart:167`） | 批量下载/批量操作整块功能失效 |
| 时间线长按=速览、查看器长按=可配置动作 | `timeline.dart:254`、`post_viewer.dart:366` | 同一手势两套含义 |
| 首页横向滑开抽屉与瀑布流斜向滚动竞争 | `home_page.dart:416` | 误开抽屉 |
| 下滑关闭只有「关闭/详情」两档，无上滑、无边缘切站 | `gestures_page.dart:21-34` | 单手操作覆盖不全 |
| 查看器缺信息层、无「点按隐藏 UI」、无 fit 切换 | `post_viewer.dart` | 看图时的信息与沉浸感不足 |

### 1.2 主题与外观

| 问题 | 证据 | 影响 |
| --- | --- | --- |
| `system` 的深色被隐式当成「午夜」，无法「跟随系统 + 普通深色」 | `app_theme.dart:35-43` | 主题语义不清 |
| 午夜是 `#121212`，不是纯黑 | `app_theme.dart:69/76` | OLED 省电/纯黑观感做不到 |
| 「减少动画」同时关掉了玻璃模糊 | `glass.dart:56/108`、`router.dart:46` | 想省电就得连动效一起关 |
| 列数只在首页搜索栏循环按钮里，收藏页固定 3 列、Explore 自适应 | `search_bar.dart:99`、`favorites_page.dart:62`、`timeline.dart:48` | 同一用户三套密度 |
| 强调色 6 个写死值，无自定义/无动态取色 | `appearance_page.dart:11` | 个性化不足 |
| 设置入口副标题是固定描述，不是当前值 | `settings_page.dart:142-163` | 想确认当前状态要逐页点进去 |

### 1.3 下载与存储

| 问题 | 证据 | 影响 |
| --- | --- | --- |
| 无「下载中心」：进度只在查看器图标，终态 3s 清扫 | `download_progress.dart` | 切页后不知道在下什么 |
| 失败只报总数，原因不落库、不可回看 | `batch_ops.dart`、`download_feedback.dart` | 失败无从排查 |
| `_alreadySaved` 只看记录不看文件 | `image_downloader.dart:124` | 文件被系统清了仍报「已保存过」 |
| 存储占用看不见；数据页缓存统计非递归，漏 `<temp>/cacheimage`；`.part` 无清理入口 | `data_storage_page.dart`、`image_downloader.dart` | 空间去哪了说不清 |
| 批量无暂停/继续/取消 | `batch_ops.dart`（有 CancelToken，UI 未接） | 只能等或离开页面 |
| 下载记录不可搜索、不可多选删除 | `downloads_page.dart` | 记录多了难管理 |

### 1.4 站点管理

| 问题 | 证据 | 影响 |
| --- | --- | --- |
| 站点多了没有分组、置顶、搜索 | `server_page.dart` | 长列表难找 |
| 添加流程分散在「模板页 / 扫描页 / 手动编辑」 | `server_page.dart:153`、`server_scan` 路由 | 添加路径不统一 |
| 无批量导入/导出、无重复检测提示 | `user_server_repo.dart` | 迁移与整理成本高 |
| 健康/hosts/引擎信息没有聚合成一眼能读的卡片 | `server_page.dart:196` | 排查靠点进去 |

### 1.5 搜索 / 探索 / 图集

| 问题 | 证据 | 影响 |
| --- | --- | --- |
| 无「保存的搜索」，历史是单串、不记排序与评级 | `search_history_repo.dart` | 常用条件每次重输 |
| 点建议直接提交，不能组合多标签 | `search_page.dart:267` | 组合查询要手打 |
| 无「随机一图」；`order:random` 在不支持的站点会回退默认列表 | `explore_page.dart:131-149` | 探索三 tab 可能内容相同 |
| 图集无封面、无进度、无阅读位置记忆 | `pools_page.dart:161`、`pool_detail_page.dart` | 看不完就找不到上次位置 |
| 探索页没有标签云/每日热门/随机收藏 | `explore_page.dart` | 内容入口单薄 |

### 1.6 网络（hosts）

| 问题 | 证据 | 影响 |
| --- | --- | --- |
| 只有静态 hosts 映射，没有加密 DNS；被污染/解析失败时无解 | `hosts_interceptor.dart`、`dio_factory.dart:239` | 部分网络环境下整个站点不可用 |
| 图片链路用自己的 HttpClient，hosts/DoH 是否生效不直观 | `extended_image_library` 静态 `HttpClient` | 行为不一致 |
| 连接失败只有一句「网络错误」 | `dio_factory.dart`、`download_feedback.dart` | 无法判断是 DNS、代理还是站点问题 |

---

## 2. 技术底座（已具备 / 需要补 / 不需要）

**已具备（本机与仓库）**

- Flutter 3.24.0 / Dart 3.5；JDK 21；Android SDK 34/36；`flutter analyze --fatal-infos` 可用。
- `dio` 5 + `IOHttpClientAdapter`：项目**已经接管 `HttpClient.connectionFactory`**（`dio_factory.dart:250`），
  DoH 可以直接挂在这条链路上，不需要平台通道。
- Hive（`hive_ce`）、Riverpod、go_router、extended_image 8.3、video_player、gal、
  flutter_secure_storage、file_picker 已就位。
- 构建/门禁工具：bash、PowerShell、Python、Node 均可用（资源生成、i18n/预置断言脚本）。

**需要补（按需，尽量少）**

| 依赖 | 用途 | 说明 |
| --- | --- | --- |
| `connectivity_plus` | 「仅 Wi-Fi 下载」、弱网降并发 | P1，只做网络类型判断；无网络权限新增 |
| `dynamic_color` | Material You 动态取色 | P1，可选开关，失败回退当前色板 |
| `archive` | 备份导出 zip（含图片清单） | P2，可选 |

**不需要**：Kotlin/Java 平台通道（DoH 纯 Dart 可做）、新状态管理库、新 UI 框架、服务端。

---

## 3. 批次总览

| 批次 | 主题 | 条目 | 主要文件 | 风险 |
| --- | --- | --- | --- | --- |
| **B1（P0）** | 修硬伤 + 底线能力 | 长按/多选、主题拆档、下载中心、DoH、站点整理 | timeline、app_theme/app_settings、downloads、dio_factory、server_page | 中（设置 schema、网络链路） |
| **B2（P1）** | 能力补齐 | 保存搜索、随机一图/探索内容、图集进度、查看器信息层、手势扩展、设置可用性 | search、explore、pools、post_viewer、gestures、settings | 中 |
| **B3（P2）** | 打磨与扩展 | 字号密度、离线缓存、代理、下载通知、多语言、收藏页统一、性能 | 全局 | 低 |

---

## 4. B1 详情（本轮实施）

### 4.1 长按恢复多选 + 快捷菜单（P0）

**做法**

1. `Timeline` 增加 `longPressMode`：`peek`（默认，纯浏览页）与 `menu`（首页/探索/图集）两档；
   `menu` 下长按弹 `showModalBottomSheet`：
   - 收藏 / 取消收藏（复用现有 repo）
   - 下载（单张，复用现有入口）
   - 复制标签 / 复制链接
   - 屏蔽标签（加入黑名单，复用 `tags_blocker_state`）
   - 「选择」→ 进入多选模式
2. 多选入口显式化：底部批量条常驻「选择」按钮（当前只在有选中时出现）；`AppBar` 显示「已选 N」。
3. 速览保留在纯浏览场景（如从收藏页打开时），由参数决定，不再靠「有没有选中」推断。

**验收**：首页长按出菜单；「选择」可进入多选并批量下载；速览仍可用；新增 widget 测试。

### 4.2 主题拆档：AMOLED / 玻璃与动效解耦 / 列数统一（P0）

**设置 schema（新增字段，老数据取默认）**

```
amoledBlack: bool = false          // 午夜 + 纯黑（#000000）
glassBlur: bool = true             // 独立于动效
motionLevel: 'full'|'reduced'       // 由 reduceAnimations 迁移；默认读系统 disableAnimations
gridColumns: 已在（2–6，默认 3）
```

- 主题模式语义固定：`system` = 跟随系统明暗，**不再隐式等于午夜**；午夜作为独立外观（`midnight`）保留。
- `app_theme.dart` 去掉两个与设置不一致的默认强调色；强调色统一从设置读。
- `glass.dart` 读 `glassBlur`；`router.dart` 读 `motionLevel`；系统「减少动画」作为默认值。
- 列数进「外观」页：滑杆 2–6；首页瀑布流、收藏页、探索页、图集详情统一读同一个值
  （`timeline.dart` 的按屏宽自适应改为「用户未显式设置时才自适应」）。

**验收**：三种深色观感可区分；关玻璃不再关转场；改列数三处同步；老设置能正常读入；新增主题测试。

### 4.3 下载中心三态 + 失败原因 + 判重修复（P0）

**数据模型**（新增 `TransferRepo`，Hive `transfers`）

```
id, postId, url, serverId, title, thumbUrl,
state: queued|running|paused|failed|done,
receivedBytes, totalBytes, errorCode, updatedAt
```

**行为**

- 四个下载入口统一写入 transfers；队列续跑读同一份数据。
- 下载页顶部三 Tab：进行中（含暂停/继续/取消）/ 已完成 / 失败（重试全部、仅重试失败）。
- `errorCode` 枚举：`permission / network / notFound / forbidden / rateLimited / diskFull / stalled / playlist / invalidName / unknown`，
  与 `download_feedback.dart` 共用一份文案映射（人话：例如「磁盘空间不足」「站点限流，稍后再试」）。
- 修 `_alreadySaved`：只有「记录存在 **且** `localPath` 文件仍存在」才算已保存；文件丢失时重下并刷新记录。
- 记录增加 `sizeBytes`；下载页显示总占用与单条体积。

**验收**：断网/无权限/404/429 四类失败能显示原因并可重试；文件被删后可重下；新增 repo 与页面测试。

### 4.4 DoH（与 hosts 并存）（P0）

**优先级**：`hosts 显式映射 > DoH > 系统 DNS`（hosts 永远优先，DoH 只接管「没有映射」的域名）。

**实现**（纯 Dart，无新依赖）

- 新增 `lib/foundation/network/doh_resolver.dart`：
  - 手写 DNS 查询报文（A / AAAA），`POST https://<endpoint>/dns-query`，
    `content-type: application/dns-message`；解析 answer 取 IP + TTL。
  - 内存缓存按 TTL（下限 60s、上限 1h）；失败负缓存 15s；同一域名的并发请求合并成一个 in-flight。
  - 超时 1.2s；失败返回 `null` → 调用方回退系统解析（**不阻断请求**）。
- 接入 `createHostsHttpClient`：新增 `DohResolver? doh` 参数；在 `connectionFactory` 内
  `hosts 命中 → 直连 IP`；未命中且 DoH 开启 → `await doh.resolve(host)` 命中则连 IP，
  **SNI / 证书校验仍用原始域名**（与现有 hosts 实现同一套 TLS 逻辑，`dio_factory.dart:265-282`）。
- 图片链路：`extended_image` 的 `HttpClient` 是静态单例（`extended_image_library .../network_image_io.dart:375`），
  在 `image_cache_manager` / 图片 provider 初始化时注入 `createHostsHttpClient(...)`，
  让「接口 / 图片 / 视频 / 下载」四条链路走同一份解析策略。
- 设置：`dohEnabled`、`dohEndpoint`（预设 Cloudflare / Google / AdGuard / Quad9 / 自定义 URL）。
  放在「设置 → hosts」页顶部「域名解析」区块：开关、服务商、**解析测试**（输入域名 → 显示 IP 与耗时）、清空缓存。
- 诊断：hosts 页显示「当前解析链路」；失败原因写入诊断日志（已有 `diagnostic_log`）。

**验收**：关闭 DoH 行为与现在完全一致；开启后 `hosts` 命中的域名仍走 hosts；DoH 端点不可达时自动回落系统 DNS；
新增 `doh_resolver_test`（报文编码/解析、TTL 缓存、并发合并、失败回退）。

### 4.5 站点整理与添加（P0）

- **修 onboarding 选择键（功能缺陷）**：现在按 `BooruType` 勾选，勾「Konachan」会连 yande.re 一起选、
  勾「Gelbooru」一次塞进 5 个镜像站。改成按模板 `baseUrl` 勾选，URL 去重。
- **探测失败给出路**：自动识别失败时，底部除「重试」外提供「手动选引擎」与「从剪贴板粘贴 URL」；
  探测命中后原地展开名称/引擎/凭据表单，一键保存（不再跳一次编辑页）。
- **列表信息与入口**：卡片两行副标题（引擎名 · 能力 chip · 偏好摘要），**整行点击=切到该站**，
  `tune` 直进站点偏好，`⋮` 只留编辑/删除；顶部搜索框按名称/域名/引擎过滤。
- **整理**：置顶（`pinned`）、按引擎家族分组（可折叠）、组内拖拽排序（复用已有 `reorder`）、
  多选批量删除；接上已有的 `defaultServerId`（现在是死代码）做「设为默认」。
- **删除分级 + 5s 撤销**：弹窗写明会一并删除凭据、站点偏好与 hosts 映射；软删后 SnackBar 可撤销。
- **单站复制**：`⋮` 增加「复制站点」（名称 + URL，不含凭据），多设备迁移不用手敲。

**验收**：onboarding 勾一个模板只加一个站；探测失败可手动/粘贴继续；20 个站点时可搜索/分组/置顶；
整行可切站；删除可撤销；新增 repo 与页面测试。

---

## 5. B2 详情（P1，后续批次）

1. **保存的搜索**：新 `SavedSearchRepo`（name/query/sort/rating/serverId）；搜索页顶部「我的搜索」；
   当前查询一键收藏；历史升级为带排序/评级/站点，可编辑、置顶、一键重搜。
2. **组合输入**：点建议改为在光标处追加标签，回车才搜索；键盘上下选中；最近组合。
3. **随机一图**：右抽屉与搜索栏入口；`order:random` 不支持时随机页号直开查看器。
4. **探索内容块**：热门标签云（`trendingTagsProvider`）、每日热门（`order:score date:1d`，能力不支持则隐藏）、
   随机收藏（本地 6 张）。
5. **图集**：列表封面；详情显示「已加载 x / 共 M」；「跳到第 N 张」；按 poolId 记忆阅读位置。
6. **查看器**：fit(contain/cover) 切换、点按隐藏 UI、信息层（标签/作者/尺寸/评分/来源）、预加载张数、循环播放。
7. **手势扩展**：关闭方向可选（上/下）、网格与查看器长按分开配、边缘 24dp 横滑切站、
   手势页按「网格 / 查看器」分组并给冲突提示与「恢复默认」。
8. **设置页**：入口副标题显示当前值；设置搜索；每页「恢复默认」；可访问性一轮（48dp 色块、去 maxLines:1、语义标签）。
9. **语言**：默认 `system`；语言页显示系统解析结果；未知语言明确回落并在页面说明。

## 6. B3 详情（P2，后续批次）

- 字号/密度 token（`uiScale` + `MediaQuery.withClampedTextScaling`）、圆角/间距统一进 `app_dimens`。
- 离线缓存浏览（最近帖子元数据 + 图片缓存命中时可直接看）。
- 代理设置（HTTP/SOCKS5，复用 `connectionFactory` 的 proxy 分支）。
- 下载前台服务/通知（需新增插件与 `POST_NOTIFICATIONS`，单独评估 Android 后台限制）。
- 收藏页/历史页统一用 `Timeline`；返回位置保持（按 serverId+query 存 offset）。
- 备份导出 zip；数据占用明细（图片缓存 / 下载 / 数据库分项）。
- 性能：列表复用与图片解码尺寸复核、首屏预取、启动耗时。

---

## 7. 验收与测试

- 每批：`flutter analyze --fatal-infos` 0 issue；`flutter test` 全绿；新增用例必须覆盖失败路径。
- 新增测试清单（B1）：
  - `test/timeline_long_press_test.dart`：长按菜单 / 选择入口 / 速览仍可用。
  - `test/theme_variants_test.dart`：amoled/玻璃/动效/列数组合渲染不溢出，老设置迁移正确。
  - `test/transfer_repo_test.dart`：三态迁移、失败原因枚举、文件丢失重下判定。
  - `test/doh_resolver_test.dart`：DNS 报文、TTL 缓存、并发合并、失败回退；hosts 优先级的连接层用例。
  - `test/server_management_test.dart`：分组/置顶/重复检测/批量删除。
- 真机核对（`docs/DEVICE_VERIFICATION.md` 追加）：DoH 开关与解析测试、下载失败四类文案、主题三档观感。

## 8. 风险与回退

| 风险 | 处理 |
| --- | --- |
| 设置 schema 变更破坏老数据 | 新字段全部有默认值；读入时 clamp；备份导入走同一 `fromJson` |
| DoH 拖慢首连 | 1.2s 超时 + 失败回退 + in-flight 合并 + TTL 缓存；默认关闭 |
| 图片链路注入 HttpClient 影响缓存 | 先小范围（仅 image provider）接入，失败可一键退回系统解析 |
| 下载中心改造面大 | 先做「状态模型 + UI」，工作池/暂停继续单独提交，保证每步可回退 |
| 长按改菜单破坏速览 | 用 `longPressMode` 参数区分页面，默认行为不变 |

## 9. 实施顺序

**本轮（B1）**：4.1 长按/多选 → 4.2 主题拆档 → 4.4 DoH → 4.3 下载中心 → 4.5 站点整理。
每项独立提交，先测试后提交；全部完成后统一跑 analyze + test，并更新 README 的「更新」与发布说明。
