# BooruNova 工程优化路线

> 前接《审查问题修复方案》（AUDIT_FIXES.md）：修复是"把错的改对"，本文是"把对的做得更好"。
> 本文保留流畅度、性能、下载与质量基建路线。应用以免费 APK 发布，全部功能由用户设置控制。

---

# 工程优化路线

## 实施状态（v1.8.8 收尾）

| 范围 | 状态 | 关键落点 |
| --- | --- | --- |
| 1.1–1.7 流畅度 | ✅ | 视频播放器局部重建/静态模糊/秒级进度；根组件 select + ThemeData 缓存；查看器相邻页预取；Timeline cacheExtent 600；Hero 飞行复用缩略图；下载进度 100ms 聚合；下载缩略图 cacheWidth |
| 2.1–2.9 性能 | ✅ | 内存缓存上限 200 张/64MB；磁盘 LRU 512MB；查看器两段式解码；解析层共享 asInt/asStr；视频退后台暂停；探测并发按优先级收割；启动后 Hive compact；locale/ABI 体积治理；integration_test 帧率基准 |
| 3.1–3.8 网络与下载 | ✅ | .part 断点续传；并发 1–6；队列持久化与续跑；仅 Wi-Fi；重复下载治理；HLS 调研结论为保持可播不可存；可选下载通知/前台服务；指数退避 + Retry-After |
| 4.1–4.4 数据可靠性 | ✅ | search/hosts 迁 JsonListStore；凭据迁安全存储；诊断日志与导出；图集/探索统一分页 |
| 5.1–5.5 UX/无障碍/本地化 | ✅ | i18n 收口与跟随系统语言；主要路径 Semantics；friendlyError；站点健康面板；快捷黑名单 |
| 6.1–6.4 质量基建 | ✅ | 本地假站点/引擎仓库测试；nightly 站点协议核验；CI `pub outdated` 报告；RELEASING 升级注意项 |

**验证（本次收尾）**：`flutter analyze --fatal-infos` 0 issue；`flutter test` 626 passed / 39 skipped；
`flutter build apk --debug` 构建通过。HLS 分段下载按 `docs/HLS_DOWNLOAD_RESEARCH.md` 的结论暂缓，
不纳入本轮交付。

---

## 1. 流畅度（滚动与交互帧率）

| # | 方向 | 做法 | 工作量 |
|---|---|---|---|
| 1.1 | 视频播放器重建治理 | 审查 M18：进度条改 `AnimatedBuilder` 只重建进度区；`ImageFilter.blur` 提 `static final`（全应用统一用 `glassBlurFilter`）；position 监听节流到秒粒度 | S |
| 1.2 | 根组件订阅粒度 | 审查 M21：`MaterialApp` 对 accentColor/language/themeMode 分别 `select`，`ColorScheme.fromSeed` 按 (seed, brightness) 缓存——调列数/强调色不再整树重建 | S |
| 1.3 | 相邻页预取 | 查看器打开第 i 张时对 i±1 的 sample 图 `precacheImage`（Wi-Fi 或蜂窝均可，缩略图已在缓存）；首页对下一页首屏缩略图做同样处理 | S |
| 1.4 | 视口缓存实验 | 在 `AppSliverMasonryGrid` 的 `cacheExtent` 上做 300–800px 实测（默认 250px 偏保守），用 DevTools timeline 定值 | S |
| 1.5 | Hero 飞行优化 | 打开详情的 Hero 动画当前用 sample 图参与飞行：飞行阶段用已解码的缩略图（timeline 瓦片帧），飞行结束再切 sample，消除大图解码造成的掉帧 | M |
| 1.6 | 批量进度条更新聚合 | `download_progress.dart` 每 1% 都 `[...state]` 复制整表：批量 50 条时改成按 URL 的 `Map` + 100ms 节流批量通知 | S |
| 1.7 | 下载列表缩略图 | 审查 M28：48dp 格 `cacheWidth` 化（同一文件里 `_preview` 已有修复范本） | S |

## 2. 性能（CPU / 内存 / 电池 / 体积）

| # | 方向 | 做法 | 工作量 |
|---|---|---|---|
| 2.1 | 内存缓存上限 | extended_image 的内存缓存（cache: true 已启用）设置上限（`maxMemoryCacheCount`/自定义 LRU），大瀑布流长会话内存可预测；"清理缓存"入口保留 | S |
| 2.2 | 磁盘缓存治理 | 现有手动清理之外加**自动 LRU**：磁盘缓存超阈值（如 512MB）时后台清最旧；设置页显示当前占用 | M |
| 2.3 | 大图查看解码 | 全屏查看器对超大原图按视口 `cacheWidth` 首解码、捏合放大到 2x 后再拉原图（两段式），防 6000×5000 图一次性解码 | M |
| 2.4 | 解析层共享工具 | 审查 M5 的 `_asInt/_asStr` helper 同时是性能项：减少整页解析因单条失败的重试/异常开销 | S |
| 2.5 | 视频生命周期 | 审查 M19（退后台暂停）——既是体验也是电池项 | S |
| 2.6 | 探测并行化 | `registry.probe` 目前串行 × 15s 超时，最坏 10 引擎 ≈ 150s：改 `Future.wait` 并发 + 首个命中即返回，加站体验从"分钟级"到"秒级" | S |
| 2.7 | Hive 定期 compact | `HiveSetup.flush()`（已挂后台生命周期）顺带按低频策略 `compact()`（如每次启动后一次），长会话后 box 文件不膨胀 | S |
| 2.8 | APK 体积 | `splits.abi` 已做对；再挤出 2–4MB 的手段：语言资源限定（`resourceConfigurations += ['en','zh']`，裁掉 AGP 打进来的上百种 locale）、检查 res 下未引用的密度资源（`androidx` 与插件带来） | S |
| 2.9 | 帧率回归看板 | `integration_test` + DevTools timeline 写一个滚动 500 帧的基准脚本，CI 上手动触发留档，防止优化倒退无人察觉 | M |

## 3. 网络与下载（用户重点诉求）

| # | 方向 | 做法 | 工作量 |
|---|---|---|---|
| 3.1 | **断点续传** | 目前中断=重下。实现：探到 `.part` 文件后带 `Range: bytes=<size>-` 请求，`206` 则 append、非 206 则整写。骨架见下 | M |
| 3.2 | 下载并发可调 | `_maxConcurrency=3` 提为设置项（1–6），配合审查 M11 的 stall 检测（60s 无进度失败重试） | S |
| 3.3 | 下载队列持久化 | 当前进度在内存，重启即丢：队列落 `JsonListStore`（复用现有串行事务），启动时恢复"未完成"项并询问是否续跑 | M |
| 3.4 | Wi-Fi-only 开关 | `connectivity_plus` 判断，设置项 + 批量下载入口提示；对流量敏感用户是刚需 | S |
| 3.5 | 重复下载治理 | 审查 M12(b)：下载前按 `serverId\|postId` 查记录 + MediaStore 查路径，已存在时提示"再次保存/跳过"，相册不再堆重复条目 | S |
| 3.6 | HLS 视频下载 | **已调研，结论保持「可播放、不可保存」**；优先 mp4 `video_alt_url`，不引入分段下载/FFmpeg。详见 `docs/HLS_DOWNLOAD_RESEARCH.md`。 | S / L |
| 3.7 | 下载通知（可选） | 进度/完成通知需要 `POST_NOTIFICATIONS`——与当前"零通知权限"的刻意设计冲突：作为**默认关闭**的可选设置引入，同时更新 README 与 CI 清单断言（把"绝不申请"改为"默认不申请"） | M |
| 3.8 | 重试退避 | 统一网络重试策略：连接类错误指数退避（1s/2s/4s），429 带 Retry-After；探测与下载共用 | S |

断点续传骨架（`image_downloader.dart`）：

```dart
final part = File('$path.part');
final start = await part.exists() ? await part.length() : 0;
final resp = await client.get<ResponseBody>(url, options: Options(
  responseType: ResponseType.stream,
  headers: {if (start > 0) 'Range': 'bytes=$start-'},
));
final append = start > 0 && resp.statusCode == 206; // 服务器不支持 Range 则整写
final raf = await File('$path.part').open(
    mode: append ? FileMode.append : FileMode.write);
// stream 循环 raf.writeFrom；成功后 rename 到 $path → Gal 入库；失败保留 .part 供续传
```

## 4. 数据与可靠性

| # | 方向 | 做法 | 工作量 |
|---|---|---|---|
| 4.1 | search/hosts 仓库迁移 JsonListStore | 审查（中危）：一次迁移，并发丢更新与"损坏==空"覆写两类事故模式永久消失 | S |
| 4.2 | **凭据加固** | `apiKey` 目前明文存 Hive box（已靠 allowBackup=false 挡住系统备份面）。迁移 `flutter_secure_storage`（Android Keystore）：启动一次性搬运 + 旧值清除；备份导出继续不含凭据（现状正确） | M |
| 4.3 | 崩溃可见性 | `PlatformDispatcher.onError` 目前只 debugPrint，release 无人知晓：本地滚动日志文件（最近 N 次，含时间栈）+ 设置页"导出诊断"按钮（用户主动分享，不上传）——保持"数据不出设备"的承诺 | S |
| 4.4 | 图集/探索的统一分页 | 审查 M27 落地后，三个浏览页共用 page_state 模式，顺带消灭"图集只显示前 100 张"的静默截断 | M |

## 5. UX / 无障碍 / 本地化

| # | 方向 | 做法 | 工作量 |
|---|---|---|---|
| 5.1 | i18n 收口 | 审查 M26（19 文件硬编码中文）；补"跟随系统语言"选项（现只有 zh/en 手动切） | M |
| 5.2 | Semantics 全面化 | 批量选择状态、瀑布流瓦片（"查看 post xxx"）、查看器手势提示 liveRegion；TalkBack 全流程走一遍修断点 | M |
| 5.3 | 错误文案统一 | 探索/图集/下载错误全部走 `T.friendlyError`（审查 L-9 等），对用户永远不说裸异常 | S |
| 5.4 | 站点健康面板 | 服务器页显示每站连通性与延迟（探测接口已有），hosts 映射生效状态可视化 | S |
| 5.5 | 快捷黑名单 | 查看器/详情页长按标签 → "屏蔽此标签"（现要跳设置页手抄），配合 4.1 的稳定键 | S |

## 6. 开发与质量基建

| # | 方向 | 做法 | 工作量 |
|---|---|---|---|
| 6.1 | 引擎仓库层测试 | 见 AUDIT_FIXES 第 4 节：本地 HttpServer 假站点模式是全项目最大的测试杠杆 | M |
| 6.2 | 真站点核验 CI | SITES_AND_VIDEO.md 自述"DNS 污染环境下两个引擎未对真实站点验证"：加一个**手动触发、跑在海外 runner 上的** nightly workflow，对全部默认站点做连通+签名探测（只断言协议特征，不存内容），防止站点改版静默失效 | S |
| 6.3 | 依赖治理 | pubspec 依赖面健康（gal/dio/riverpod 均主流维护）；建议 CI 加 `flutter pub outdated` 报告 + 每季度一次小步升级，避免攒大版本 | S |
| 6.4 | 插件兼容护栏 | `android/build.gradle` 的 flutter 扩展补丁（gal 等 compileSdk 问题）依赖 Flutter 版本：升级 Flutter/AGP 时有回归风险，写进 RELEASING.md 的升级注意项 | S |
