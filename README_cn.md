<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-cn-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/banner-cn-light.svg">
  <img alt="BooruNova — 一个原生客户端，优雅掌控全协议图库、插画参考与作画关键帧" src="docs/assets/banner-cn-dark.svg" width="100%">
</picture>

<br>

<h3>
  <em>告别卡顿繁琐的移动端网页图站。</em><br>
  在一个顺滑、纯粹、本地优先的原生工作台里，收集插画参考、逐帧研习作画、优雅管理全协议图库。
</h3>

<p>
  <a href="README_cn.md"><img src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-%E5%BD%93%E5%89%8D%E9%A1%B5%E9%9D%A2-0D9488?style=for-the-badge" alt="简体中文"></a>
  <a href="README.md"><img src="https://img.shields.io/badge/English-Read%20in%20English-0284C7?style=for-the-badge" alt="English"></a>
</p>

<p>
  <a href="https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml"><img src="https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-AGPL--3.0-6366F1?style=flat-square" alt="License"></a>
  <a href="https://github.com/qingzhuo-cn/boorunova/releases"><img src="https://img.shields.io/badge/Android-8.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android 8.0+"></a>
  <a href="https://flutter.dev"><img src="https://img.shields.io/badge/Flutter-3.50%2B-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter"></a>
  <img src="https://img.shields.io/badge/%E5%8D%8F%E8%AE%AE%E5%BC%95%E6%93%8E-15%20%E7%A7%8D-0D9488?style=flat-square" alt="15 种协议引擎">
  <img src="https://img.shields.io/badge/%E5%8D%95%E5%85%83%E6%B5%8B%E8%AF%95-1%2C002%20%E9%80%9A%E8%BF%87-10B981?style=flat-square" alt="1002 测试通过">
</p>

<p>
  <a href="#highlights">核心亮点</a> &nbsp;·&nbsp;
  <a href="#preview">界面预览</a> &nbsp;·&nbsp;
  <a href="#protocols">协议矩阵</a> &nbsp;·&nbsp;
  <a href="#source-packs">便携源包</a> &nbsp;·&nbsp;
  <a href="#architecture">系统架构</a> &nbsp;·&nbsp;
  <a href="#open-core">公平承诺</a> &nbsp;·&nbsp;
  <a href="#build">源码构建</a>
</p>

<img src="docs/assets/divider.svg" width="100%" alt="">

</div>

<a id="highlights"></a>

## ✨ 核心亮点

无论你是整理灵感情绪板的插画师、逐帧剖析 60fps 原画的作画爱好者，还是在自建局域网图库与多个公开图站之间来回切换的收藏玩家——**BooruNova** 将割裂的图站协议凝练为一座丝滑、纯粹、无打扰的本地视觉工作台。

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>⚡ 丝滑画廊与跨站聚合搜索</h3>
      <ul>
        <li><b>自适应瀑布流</b>（2–6 列可调），支持 4 档量化高清解码、长按浮窗快览、幻灯片巡航与首页离线快照。</li>
        <li><b>多站并发聚合搜索</b>：一次输入标签即可并行检索多个已保存站点，按评分智能归并排序，单站超时绝不影响全局。</li>
        <li><b>SQLite3 FTS5 全文引擎</b>：内置 <code>trigram</code> 分词与 WAL 模式，数万条本地收藏、历史记录与中英标签词典毫秒级模糊检索。</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>🎬 专业级作画与动态媒体实验室</h3>
      <ul>
        <li><b>硬解 <code>libmpv</code> 内核</b>（<code>media_kit</code>），流畅播放 WebM、VP9、AV1、MP4、MKV 与 HLS 动图/视频片段。</li>
        <li><b>研习级播放控制</b>：支持 <code>0.25×–2.0×</code> 变速、A-B 区间循环、逐帧检视以及一键 <b>无损 PNG 帧导出</b>。</li>
        <li><b>独立 Isolate 动图转码</b>：后台并发完成 Ugoira → GIF 编码，全程不卡主线程、不掉帧。</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🌐 现代传输与礼貌反封控体系</h3>
      <ul>
        <li><b>Cronet HTTP/2 &amp; HTTP/3 (QUIC)</b> 多路复用加速 + 纯 Dart <b>SOCKS5 / HTTP</b> 代理与内置 <b>DoH</b>。</li>
        <li><b>单站级精细调优</b>：智能/自定义 <code>User-Agent</code>、自定义 Header、同源 <code>Referer</code>、按站直连/代理分流与备用镜像自动故障转移。</li>
        <li><b>交互式人机验证与礼貌限流</b>：内置 WebView 捕获会话/Cloudflare Cookie，并按域名执行礼貌并发节流，拒绝暴力刷站。</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>📦 <code>BN1$</code> 便携源包与绝对隐私</h3>
      <ul>
        <li><b>零锁定自由迁移</b>：通过剪贴板短码 <code>BN1$</code>、标准 <code>Source Spec v1</code> JSON 文件或远程订阅自由分享站点清单，自动脱敏剔除个人密钥。</li>
        <li><b>一键协议嗅探</b>：输入任意兼容图站地址，<code>BooruRegistry</code> 并发探测协议指纹自动完成配置。</li>
        <li><b>本地优先隐私金库</b>：Android Keystore 硬件加密凭据、<code>allowBackup="false"</code>、防截屏模糊（<code>FLAG_SECURE</code>）、应用锁，<b>零广告零追踪</b>。</li>
      </ul>
    </td>
  </tr>
</table>

<br>

<a id="preview"></a>

## 🖼️ 界面预览

<div align="center">
  <table>
    <tr>
      <td align="center" width="50%">
        <img src="docs/screenshots/home.png" width="320" alt="BooruNova 瀑布流画廊"><br><br>
        <b>自适应瀑布流与瞬时收藏</b><br>
        <sub>贴合原图比例的无裁剪瀑布流 · 一键收藏 · 极速切站</sub>
      </td>
      <td align="center" width="50%">
        <img src="docs/screenshots/search.png" width="320" alt="BooruNova 标签联想与搜索"><br><br>
        <b>防抖标签联想与多维筛选</b><br>
        <sub>双语标签补全 · 作用域黑名单 · 多站并发聚合搜索</sub>
      </td>
    </tr>
  </table>
</div>

<br>

## 🔍 进阶效率与工程细节

<details open>
<summary><b>🗂️ 跨页批量操作、图集阅读与离线管理</b></summary>
<br>

- **统一多选批量引擎**：在 **收藏、图集详情、下载历史、搜索历史** 任一页面长按即可进入多选模式，一键批量收藏、下载、分享链接、导出/导入 JSON 或批量清理（下载记录支持选择连带删除本机文件）。
- **作用域标签黑名单**：支持「全局生效」与「仅限指定站点」两级规则，支持原地编辑与 JSON 导入导出，全面覆盖首页、探索、图集、随机与聚合搜索。
- **图集、评论与翻译注释**：内置图集连读与漫画双页视图，并在支持协议的站点上还原覆盖式翻译注释（Notes）。
- **离线快照与安全缓存清理**：自动留存最近列表的轻量元数据快照，断网照常回看收藏与历史；清理磁盘缓存时严格保护已下载记录引用的实体文件。
- **原生 5 语言完整覆盖**：`简体中文` · `繁體中文` · `English` · `日本語` · `한국어`，由 CI 脚本强制校验零硬编码残留。

</details>

<details>
<summary><b>⚙️ 单站级网络与抓取策略（<code>ServerPreferences</code>）</b></summary>
<br>

每个站点均可独立配置专属策略，互不干扰：
- **UA 策略**：`默认` / `智能浏览器兼容 UA` / `自定义 User-Agent`
- **自定义请求头**：按站附加自定义 HTTP Headers，并自动补齐同源 `Referer`
- **按站代理分流**：`跟随全局` / `强制直连` / `独立 HTTP 或 SOCKS5 代理`
- **查询偏好**：自定义每页加载条数（`pageLimit`）与默认隐式过滤标签（`implicitTags`）
- **Cloudflare 验证通行**：内置 WebView 仅在本地设备保存通过验证后的 `cf_clearance`、会话 Cookie 与一致 UA

</details>

<details>
<summary><b>🔒 隐私合规、便携备份与装机清单守卫</b></summary>
<br>

- **凭据绝对隔离**：API Key 与登录态仅保存在 Android Keystore（`FlutterSecureStorage`），**永不**随 JSON/ZIP 备份或 `BN1$` 源包外泄。
- **全量便携备份（<code>Schema v2</code>）**：支持导出/导入完整 JSON 或 ZIP（含设置、站点清单、黑名单、收藏、搜索/浏览/下载历史及自定义 Hosts），导入前可视化预览各段条数并按明确合并规则安全写入。
- **CI 装机包级清单审计**：每次代码推送均通过 `aapt2` 解包实测编译出的 APK，硬性断言 `allowBackup="false"`、绝不含 `REQUEST_INSTALL_PACKAGES` 与 `MANAGE_EXTERNAL_STORAGE` 敏感权限。

</details>

<br>

<a id="protocols"></a>

## 🧩 15 种协议引擎矩阵

BooruNova 以模块化适配器覆盖主流公开图库、作画站、自建图床与本地收藏工具：

| 协议家族 | 引擎标识 | 核心支持能力 |
| :--- | :--- | :--- |
| **Danbooru 协议族** | `danbooru` | 游标分页、图集（Pools）、翻译注释（Notes）、评论、标签联想、远端收藏 |
| **Moebooru 协议族** | `moebooru` | 高清插画与作画关键帧 MP4 片段、图集、标签联想 |
| **DAPI XML / JSON** | `safebooru` · `gelbooru_v2` · `rule34` | 广泛兼容 DAPI 生态、标签补全、多镜像容灾切换 |
| **e926 / e621 API** | `e621` | 游标分页、严格遵守官方礼貌限速规范、图集与注释 |
| **Philomena** | `philomena` | 支持过滤器的现代画廊 API 与丰富标签元数据 |
| **精品插画画廊** | `zerochan` · `eshuushuu` · `anime_pictures` | 精选插画流与高分辨率壁纸图库 |
| **自建与本地工具** | `szurubooru` · `shimmie2` · `hydrus` | 私有局域网 Booru 接入与 **Hydrus Client API** 直推联动 |
| **声明式与流媒体** | `custom_json` · `kvs` | 用户自定义 JSONPath 声明式站点适配与通用流媒体列表 |

<br>

<a id="source-packs"></a>

## 📦 `BN1$` 便携源包与洁净预置

BooruNova 坚持**开箱洁净**原则：默认仅内置 **8 个适合大众浏览与绘画/作画学习的公开健康图站预设**，同时把自由扩展的能力完整交给用户：

<div align="center">

`Safebooru` · `Danbooru Safe` · `Sakugabooru` · `Konachan.net` · `Zerochan` · `E-Shuushuu` · `e926` · `Derpibooru`

</div>

- **剪贴板自动识别**：复制任意 `BN1$...` 源包口令后打开「站点管理」，即可弹出预览卡片一键导入。
- **标准 `Source Spec v1`**：支持从本地 `.json` 文件导入、粘贴标准 JSON，或填写社区维护的远程 JSON 订阅链接。
- **随时一键导出**：将自己整理好的站点清单导出为自动脱敏的 `BN1$` 短码或 JSON，跨设备迁移秒级完成。

> [!IMPORTANT]
> **工具中立与网络连通性边界说明**
> - **本地中性客户端**：BooruNova 与浏览器、本地播放器一样属于独立工具软件，不托管、不分发任何第三方内容，亦与任何站点无隶属关系。
> - **DoH ≠ 代理 / 加速节点**：内置 **DNS over HTTPS (DoH)** 仅加密域名解析过程。若目标站点因地区网络策略存在 IP 级直连限制，仅开启 DoH 无法直接访问，需配合用户自有合规网络环境或本地 `HTTP / SOCKS5` 代理。BooruNova 本体及任何可选扩展均**不内置、不提供**代理节点或 VPN 服务。

<br>

<a id="architecture"></a>

## 🏗️ 系统架构

```mermaid
flowchart LR
    subgraph UI["表现层 · Flutter Material 3"]
        A["瀑布流画廊 · 沉浸查看器 · 聚合搜索<br/>图集连读 · 跨页批量栏 · 单站控制"]
    end

    subgraph State["状态与领域层 · Riverpod"]
        B["分页状态机 · 订阅追踪 · 作用域黑名单<br/>SourcePackCodec (BN1$) · 备份 v2"]
    end

    subgraph Core["协议引擎 · 本地存储 · 原生媒体"]
        C["BooruRegistry<br/>15 种模块化协议适配器"]
        D["本地优先金库<br/>SQLite3 FTS5 · Hive · Keystore"]
        E["原生媒体管线<br/>libmpv · 4× 量化解码 · Ugoira GIF"]
    end

    subgraph Net["现代弹性网络层"]
        F["Cronet HTTP/3 QUIC · 纯 Dart SOCKS5/HTTP<br/>内置 DoH · 礼貌 HostRateLimiter · CF WebView"]
    end

    UI --> State
    State --> C
    State --> D
    State --> E
    C --> Net
    UI -.-> SPI["EntitlementProviderSpi<br/>完全解耦的 Open-Core 扩展槽"]
```

<br>

<a id="open-core"></a>

## 💎 Open-Core 理念与公平承诺

本仓库完整开源 **BooruNova Community Open-Core** 核心代码，遵循 **GNU AGPL-3.0-or-later** 协议。通过 [GitHub Releases](https://github.com/qingzhuo-cn/boorunova/releases) 发布的官方正式版安装包会集成可选的 `Plus / Pro` 本地效率扩展，用于支持独立开发者的长期无广告维护。

| 我们的原则 | 对每一位用户的真实承诺 |
| :--- | :--- |
| **🚫 零广告、零弹窗骚扰** | 永不插入开屏广告、信息流横幅、诱导弹窗或任何第三方行为埋点。 |
| **🎁 诚意免费体验** | 免费版即享 **Original 原图无损下载**、2,000 条 SQLite 本地收藏、站内动图/视频完整播放，以及 **全部单站反封控与代理网络设置**（绝不卡脖子）。 |
| **🔐 永不挟持用户数据** | 你的收藏、自建图单、黑名单与站点配置永久归属本地设备——即便可选订阅到期，依然完整可浏览、可检索、可无损导出。 |

<br>

<a id="build"></a>

## 🛠️ 从源码构建

### 环境要求
- **Flutter `3.50.1+`**（`Dart 3.14+`）
- **Java 21（Temurin）**
- **Android SDK Platform 36** · **Build-Tools `36.0.0`** · **NDK `28.2.13676358`** · **CMake `3.22.1`**

### 快速命令

```bash
# 1. 获取依赖
flutter pub get

# 2. 静态分析与完整测试套件（1,002 项测试）
flutter analyze --fatal-infos
flutter test

# 3. 构建 arm64 调试版 APK
flutter build apk --debug --target-platform android-arm64
```

<details>
<summary><b>✅ 自动化 CI 质量门禁（每次 Push / PR 自动执行）</b></summary>
<br>

- `flutter analyze --fatal-infos` — 零警告、零 Info 级 Lint 放行
- `flutter test` — 1,002 项单元测试、Widget 测试、图标黄金测试与 5,000 条大数据回归测试
- `scripts/check_site_presets.sh` — 站点预置单一真相源守卫
- `scripts/check_preview_urls.sh` — 预览图选择唯一入口守卫
- `scripts/check_i18n_coverage.sh` — 界面文案 100% 国际化覆盖守卫
- `aapt2` APK 清单实测 — 对编译产物直接解包校验权限边界与防备份策略

</details>

<br>

<div align="center">

<img src="docs/assets/divider.svg" width="100%" alt="">

<br>

基于 **[GNU AGPL-3.0-or-later](LICENSE)** 协议开源 · 为插画师、作画研习者与图库收藏者用心打造 ❤️

<br>

<sub>如果 BooruNova 改善了你的看图与创作工作流，欢迎点一颗 ⭐ Star 支持项目成长！</sub>

</div>
