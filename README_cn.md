<div align="center">

<br>

<a href="https://github.com/qingzhuo-cn/boorunova">
  <img src="docs/assets/app_icon.png" width="128" height="128" alt="BooruNova 应用图标">
</a>

<h1>BooruNova</h1>

<p>
  <strong>别再把画廊塞进十几个卡顿的手机浏览器标签页里了。</strong><br>
  一台丝滑、本地优先、零广告的原生掌上工作台——专为插画参考、60fps 作画关键帧与 15 种开放图库协议打造。
</p>

<p>
  <a href="./README.md">English</a> &nbsp;|&nbsp; <strong>🌐 简体中文</strong>
</p>

<p>
  <a href="https://github.com/qingzhuo-cn/boorunova/releases"><strong>⬇️ 下载安装包</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/qingzhuo-cn/boorunova/discussions"><strong>💬 讨论区</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/qingzhuo-cn/boorunova/issues"><strong>🐛 反馈问题</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/qingzhuo-cn/boorunova/stargazers"><strong>⭐ 点亮 Star</strong></a>
</p>

<p>
  <a href="https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml"><img src="https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml/badge.svg" alt="CI 状态"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/AGPL--3.0-%E5%BC%80%E6%BA%90%E6%A0%B8%E5%BF%83-6366F1?style=flat-square" alt="AGPL-3.0"></a>
  <img src="https://img.shields.io/badge/Flutter-3.50%2B-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter 3.50+">
  <img src="https://img.shields.io/badge/Android-8.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android 8.0+">
  <img src="https://img.shields.io/badge/1%2C015%20%E9%A1%B9%E6%B5%8B%E8%AF%95-%E5%85%A8%E9%83%A8%E9%80%9A%E8%BF%87-10B981?style=flat-square" alt="1015 测试通过">
</p>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/showcase-cn-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/showcase-cn-light.svg">
  <img alt="BooruNova 全景展示 — 多站聚合检索、自适应瀑布流画廊、libmpv 作画实验室与 BN1$ 源包中心" src="docs/assets/showcase-cn-dark.svg" width="100%">
</picture>

<br><br>

<img src="docs/assets/divider.svg" width="100%" alt="">

</div>

<br>

## 🎭 为三类人用心打磨

**BooruNova** 不是某个单站网页的套壳，而是围绕插画创作者、作画研习者与重度图库收藏党的真实高频工作流，从底层存储与传输重写的一体化原生客户端：

<table>
  <tr>
    <td width="33.3%" valign="top">
      <h3 align="center">🎨 插画师与视觉设计师</h3>
      <p align="center"><sub><i>让灵感检索跟上思考的速度。</i></sub></p>
      <ul>
        <li><b>2–6 列自适应瀑布流</b>：贴合原图比例无裁剪，支持 4 档量化高清缩放解码与长按浮窗快览。</li>
        <li><b>中英双语 FTS5 检索</b>：数万条本地收藏与标签词典毫秒级模糊命中，断网同样秒查。</li>
        <li><b>免 Key 以图搜源</b>：默认启用免 Key 的 <b>IQDB</b> 与 <b>Trace.moe</b>（亦支持 SauceNAO），结果卡片支持一键收站。</li>
      </ul>
    </td>
    <td width="33.3%" valign="top">
      <h3 align="center">🎬 作画厨与动态研习者</h3>
      <p align="center"><sub><i>逐帧拆解每一段 60fps 神回。</i></sub></p>
      <ul>
        <li><b>硬件加速 <code>libmpv</code> 内核</b>：轻松硬解 WebM、VP9、AV1、MP4、MKV 与 HLS 片段。</li>
        <li><b>研习级播放台</b>：<code>0.25×–2.0×</code> 精细变速、A-B 区间循环、逐帧检视与一键 <b>无损 PNG 抓帧</b>。</li>
        <li><b>后台 Isolate 转码</b>：Ugoira → GIF 编码完全在独立线程完成，前台滑动不掉帧。</li>
      </ul>
    </td>
    <td width="33.3%" valign="top">
      <h3 align="center">🛰️ 收藏党与自建图库玩家</h3>
      <p align="center"><sub><i>打通公网图站与私有局域网库。</i></sub></p>
      <ul>
        <li><b>跨站并发聚合搜索</b>：一次输入标签并行查多站，按评分智能归并，单站超时绝不拖垮全局。</li>
        <li><b>单站级反封控工具箱</b>：智能/自定义 UA、自定义 Header、按站代理分流与 Cloudflare 交互通行。</li>
        <li><b>完整自建生态支持</b>：原生直连 <code>Hydrus</code>、<code>Szurubooru</code>、<code>Shimmie2</code> 与自定义 <code>JSONPath</code> 站点。</li>
      </ul>
    </td>
  </tr>
</table>

<br>

## ⚡ 硬核底子，用数字说话

<div align="center">

| **15 套** | **&lt; 5 ms** | **HTTP/3** | **5 种语言** | **1,015 项** | **0** |
| :---: | :---: | :---: | :---: | :---: | :---: |
| 模块化协议<br>原生引擎 | SQLite3 FTS5<br>三元组全文检索 | Cronet QUIC +<br>纯 Dart SOCKS5/DoH | 完整本地化<br>（CI 零硬编码守卫） | 自动化单测<br>与 APK 清单审计 | 广告、行为追踪<br>或数据绑架 |

</div>

<br>

## 🧭 万能导入引擎、`BN1$` 口令与开箱洁净体验

安装即清爽，迁移零门槛——无论你的图源保存在浏览器书签、旧客户端备份还是朋友发来的口令里，都能几秒平滑接入。

### 1. 开箱自带 8 个公开健康预设
<div align="center">

`Safebooru` · `Danbooru Safe` · `Sakugabooru` · `Konachan.net` · `Zerochan` · `E-Shuushuu` · `e926` · `Derpibooru`

</div>

<p align="center"><sub>出厂 8 个公共预设永久豁免自定义站点配额计数。</sub></p>

### 2. 多源一键迁移，导入前逐项勾选确认
- **粘贴任意网址（含帖子/视频深链）** — 自动提纯根域名并并发嗅探协议指纹；遇到需填 Key 的 DAPI 站点（如返回 `Missing authentication`）会清晰标出并提供一键直达账号设置页的引导按钮。
- **万能文件与文本导入** — 首次引导第 2 步与「站点管理」均支持直接导入 `.json` / `.zip` / `.html` / `.txt`：
  - **`BN1$` 分享口令与 `boorunova://import` 深链** — 支持系统分享直达、剪贴板自动感应，并提供显式「粘贴口令 / 网址」快捷按钮（完美适配严控后台剪贴板读取的国产 ROM）。
  - **旧客户端无痛迁入** — 原生解析 **Boorusama**（`.json` / `.zip`）与 **Flexbooru** 备份文件，严格剥离历史凭据。
  - **浏览器 `bookmarks.html` 与整段网页文本** — 自动提取去重域名并发嗅探，即使部分站点尚未配置代理，也会通过离线 URL 路径骨架保底预判保留候选。
  - **勾选预览 &amp; 防泄露导出** — 导入前可逐个勾选/取消；导出分享时自动排除私有局域网 IP 与 Hydrus 本地地址，并支持「复制口令（附导入指引）」。
- **以图搜源 → 一键收入源库** — 未填 SauceNAO Key 时自动切至免 Key 的 **IQDB**；搜到的兼容站点帖子支持一键加入「我的站点」。
- **标准 `Source Spec v1` JSON** — 同时兼容 `version`/`schema`、`baseUrl`/`url` 与 `type`/`engine` 字段：

```json
{
  "schema": "boorunova.sources.v1",
  "name": "插画与作画研习精选源",
  "sources": [
    { "id": "sakugabooru", "name": "Sakugabooru", "url": "https://www.sakugabooru.com", "engine": "moebooru" }
  ]
}
```

> [!IMPORTANT]
> **工具中立与网络连通性边界说明**
> - **本地中性客户端**：BooruNova 与浏览器、本地播放器一样不托管任何第三方内容。你的个人 API Key 仅存放在 Android Keystore 硬件加密区，备份与 `BN1$` 导出时自动剥离；导出诊断日志时自动将非预置第三方域名脱敏为 `[custom-host]`。
> - **DoH ≠ 代理 / 加速服务**：内置 **DNS over HTTPS (DoH)** 仅加密域名解析，无法突破地区 IP 级直连限制；访问受限站点需配合用户自有合规网络环境或本地 `HTTP / SOCKS5` 代理。BooruNova 及任何扩展均**不提供** VPN 或代理节点。

<br>

## 🧩 15 种原生协议引擎

| 协议生态 | 引擎标识 | 支持能力 |
| :--- | :--- | :--- |
| **Danbooru REST** | `danbooru` | 游标分页、图集（Pools）、翻译注释（Notes）、评论、标签联想、远端收藏 |
| **Moebooru** | `moebooru` | 高清插画与作画关键帧 MP4、图集、标签补全 |
| **DAPI XML / JSON** | `safebooru` · `gelbooru_v2` · `rule34` | XML/JSON 双轨嗅探、鉴权引导识别、标签联想、多镜像自动故障转移 |
| **e926 / e621 API** | `e621` | 游标分页、严格遵守官方礼貌限速规范、图集与注释 |
| **Philomena** | `philomena` | 过滤器感知画廊 API 与完整标签元数据 |
| **插画与壁纸画廊** | `zerochan` · `eshuushuu` · `anime_pictures` | 精选画师插画与高分辨率壁纸流 |
| **自建与局域网库** | `szurubooru` · `shimmie2` · `hydrus` | 私有 Booru 接入与 **Hydrus Client API** 直推入库 |
| **自定义与流媒体** | `custom_json` · `kvs` | 声明式 JSONPath 自定义适配与通用流媒体列表 |

<br>

<details>
<summary><b>🏗️ 深入架构 — 分层蓝图、单站反封控与隐私守卫细节</b></summary>
<br>

```mermaid
flowchart LR
    UI["Flutter Material 3 表现层<br/>瀑布流 · 查看器 · 跨站聚合 · 多选批量栏"] --> State["Riverpod 状态与领域层<br/>分页状态机 · 作用域黑名单 · SourcePackCodec"]
    State --> Engines["BooruRegistry<br/>15 套模块化协议适配器"]
    State --> Vault["本地优先数据金库<br/>SQLite3 FTS5 · Hive · Keystore"]
    State --> Media["原生多媒体管线<br/>libmpv · 4× 量化解码 · Ugoira GIF"]
    Engines --> Net["现代弹性网络层<br/>Cronet HTTP/3 · SOCKS5/HTTP · DoH · 礼貌限流"]
    UI -.-> SPI["EntitlementProviderSpi<br/>完全解耦的 Open-Core 扩展槽"]
```

- **单站精细调优（`ServerPreferences`）**：按站独立配置 UA 策略（默认 / 智能浏览器 UA / 自定义）、自定义 HTTP 请求头、同源 `Referer`、按站代理分流（跟随全局 / 强制直连 / 独立 HTTP 或 SOCKS5）、单页条数 `pageLimit`、隐式过滤标签 `implicitTags` 与本地 WebView Cloudflare 会话通行。
- **礼貌并发限流（`HostRateLimiter`）**：按域名强制控制并发数与最小请求间隔，尊重并保护每一个上游社区图站。
- **跨页批量工具与离线快照**：收藏、图集、下载历史、搜索历史全面支持长按多选批量操作；自动留存轻量离线元数据快照，清理缓存时严格保护已下载文件。
- **装机级安全加固与日志脱敏**：`allowBackup="false"`、`FLAG_SECURE` 防截屏模糊、应用锁、Keystore 凭据隔离、诊断日志自动脱敏第三方主机名、`Schema v2` 全量 JSON/ZIP 便携备份，以及每次 CI 通过 `aapt2` 对 APK 清单实测审计。
- **原生 5 语言覆盖**：`简体中文` · `繁體中文` · `English` · `日本語` · `한국어`（由 `check_i18n_coverage.sh` 严格守卫）。

</details>

<br>

## 🤝 开源核心、三条铁律与参与贡献

本仓库完整开源 **BooruNova Community Open-Core** 客户端，采用 **[GNU AGPL-3.0-or-later](LICENSE)** 协议；官方发布的正式安装包包含可选的 `Plus / Pro` 本地效率扩展，用于支撑独立开发的长期演进。无论你是否选择支持，三条底线永远不变：

1. **零广告、零暗黑模式诱导** — 没有开屏广告、没有信息流横幅、没有统计追踪 SDK、没有弹窗催付。
2. **诚意满满的免费基准** — 免费即享 `Original` 原图无损下载、2,000 条 SQLite 索引收藏、站内动图与视频完整播放、免 Key 的 IQDB/Trace.moe 以图搜源，以及 **全部单站代理与反封控调优能力**。
3. **永不挟持你的任何数据** — 所有收藏、图单、黑名单与站点配置永久驻留你的设备；即便可选订阅到期，依然完整可浏览、可秒查、可无损导出。

欢迎提交 PR 或在 [GitHub Discussions](https://github.com/qingzhuo-cn/boorunova/discussions) 交流协议与使用经验；提交代码前请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 中的贡献与双许可说明。

<br>

## 🚀 三行命令从源码构建

> 环境要求：**Flutter `3.50.1+`**（`Dart 3.14+`）、**Java 21（Temurin）**、**Android SDK 36**（`build-tools 36.0.0` / `NDK 28.2.13676358` / `CMake 3.22.1`）。

```bash
flutter pub get
flutter analyze --fatal-infos && flutter test
flutter build apk --debug --target-platform android-arm64
```

<details>
<summary><b>✅ 每次提交自动执行的 CI 质量门禁</b></summary>
<br>

- `flutter analyze --fatal-infos` — 零警告、零 Info 级 Lint 问题
- `flutter test` — 1,015 项单元测试、Widget 测试、黄金图标测试与 5,000 条聚合压力回归
- `tool/check_site_presets.sh` · `tool/check_preview_urls.sh` · `tool/check_i18n_coverage.sh` — 架构与国际化不变式守卫
- `aapt2 dump xmltree` — 直接解包实测最终 APK 的合并清单，确保 `allowBackup="false"` 且绝无越权权限

</details>

<br>

<div align="center">

<img src="docs/assets/divider.svg" width="100%" alt="">

<br>

<img src="docs/assets/splash_logo.png" width="56" alt="BooruNova 徽标">

<p>
  <strong>BooruNova</strong> · 基于 <a href="LICENSE">GNU AGPL-3.0-or-later</a> 开源<br>
  <sub>为每一位热爱插画、作画与精致收藏体验的同好用心打磨。如果它顺手好用，欢迎点一颗 ⭐ Star！</sub>
</p>

</div>
