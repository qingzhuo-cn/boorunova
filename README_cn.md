<div align="center">

<p align="center">
  <img width="920" alt="BooruNova Banner" src="docs/assets/banner.svg">
</p>

# BooruNova

**极速、本地优先的跨协议插画参考、动画原画帧研究与标签素材管理工具。**

基于 **Flutter** 原生打造，内置 **SQLite3 FTS5**、**libmpv 硬解内核** 与 **Cronet HTTP/3** 网络引擎。

[English](README.md) &nbsp;·&nbsp; 简体中文

[![CI](https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml/badge.svg)](https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml)
[![License: AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue.svg)](LICENSE)
[![Platform: Android 8.0+](https://img.shields.io/badge/Platform-Android%208.0%2B-3DDC84.svg?logo=android&logoColor=white)](https://github.com/qingzhuo-cn/boorunova/releases)
[![Flutter 3.50+](https://img.shields.io/badge/Flutter-3.50%2B-02569B.svg?logo=flutter&logoColor=white)](https://flutter.dev)
[![Releases](https://img.shields.io/github/v/release/qingzhuo-cn/boorunova?include_prereleases&label=Release)](https://github.com/qingzhuo-cn/boorunova/releases)
[![GitHub Stars](https://img.shields.io/github/stars/qingzhuo-cn/boorunova?style=social)](https://github.com/qingzhuo-cn/boorunova)

</div>

---

> [!IMPORTANT]
> **工具中立性与网络连通性免责说明**
> - **本地优先的中立客户端**：BooruNova 是纯本地运行的通用多协议画廊客户端（性质同浏览器或本地播放器），不存储、不托管任何图片或视频内容；出厂仅默认内置 **8 个全年龄公开插画与动画原画学习示例站**。
> - **内置 DoH 边界说明**：软件内置的 **DNS over HTTPS (DoH)** 仅用于加密 DNS 域名解析。对于在特定运营商网络下存在 IP 连接受阻的海外站点，**单开 DoH 无法直连**，请用户自行确保合规网络环境或在「设置 → 网络」中配置本地 `HTTP / SOCKS5` 代理端口。本软件及任何增值扩展均**绝不包含**任何 VPN 或代理节点服务。

---

## 界面预览

<div align="center">
  <img src="docs/screenshots/home.png" width="320" alt="BooruNova 瀑布流时间线">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/screenshots/search.png" width="320" alt="BooruNova 标签自动补全">
  <br>
  <sub><b>左：</b>丝滑可调列数瀑布流时间线与一键收藏 &nbsp;·&nbsp; <b>右：</b>毫秒级防抖标签联想与多维检索过滤</sub>
</div>

---

## 为什么选择 BooruNova v2.0？

插画师、动画原画学习者与数字视觉收集者常常需要在十几个互不兼容的画廊与卡顿的移动网页间来回切换。**BooruNova** 将主流公开图库协议整合进同一个原生、高速、数据完全归你所有的本地空间：

| 核心架构 | 底层引擎 | 真实体验提升 |
| :--- | :--- | :--- |
| **⚡ 毫秒级本地索引** | 嵌入式 **`SQLite3 + FTS5`**（`trigram` 分词 + WAL 模式） | 万级本地收藏、历史记录与中日韩双语标签字典瞬间模糊匹配，告别卡顿。 |
| **🎬 原画帧级媒体核** | 硬件加速 **`libmpv` (`media_kit`)** | 原生硬解 WebM / VP9 / AV1 / MP4 / MKV 与 HLS 动画片段，支持 A-B 循环、`0.25x–2.0x` 变速、无损 PNG 截帧及独立线程 Ugoira 转 GIF 导出。 |
| **🌐 现代高速传输层** | Android **`Cronet` (HTTP/2 & HTTP/3 QUIC)** + 纯 Dart **`SOCKS5 / HTTP`** | 多路复用缩略图并发加载、内置 DoH、备用镜像自动故障转移，以及单站点独立代理/直连分流。 |
| **🛡️ 单站点精细防封** | 精细化 **`ServerPreferences`** + **`HostRateLimiter`** | 支持智能分流 `User-Agent`、自定义请求头、内置 WebView 登录/过盾提取通行 Cookie、单域名礼貌并发限速、单页加载条数及默认隐式附加过滤词。 |

---

## 核心特性

### 浏览与深度研习
- **自适应瀑布流与高清查看器**：2–6 列自由调节、4 倍分级量化高清缩放解码、长按浮窗速览、幻灯片轮播，以及双指/下滑跟手交互。
- **图集、评论与标注**：原生支持图集（Pools）、条漫/双页阅读模式，以及作品内嵌翻译气泡标注（Notes）。
- **本地隐私与数据安全**：所有站点 API Key 与凭据均通过系统安全存储（Android Keystore）加密保存；支持应用启动锁、防截屏隐私模糊（`FLAG_SECURE`）与全量加密 `.bnbackup` 备份导入导出。

### 灵活的图源管理（`Source Spec v1` 与 `BN1$` 口令）
- **开箱即用的纯净体验**：出厂内置 8 个全年龄优质公开插画与原画参考站（`Safebooru`、`Danbooru Safe`、`Sakugabooru`、`Konachan.net`、`Zerochan`、`E-Shuushuu`、`e926`、`Derpibooru`）。
- **任意兼容站自动识别**：输入任意兼容协议的图站网址，`BooruRegistry` 并发探测协议特征，一键完成配置。
- **无密钥 `BN1$` 压缩分享口令 & JSON 导入导出**：支持通过标准 `Source Spec v1` JSON、远程订阅链接、`.json` 文件或紧凑的 `BN1$` 剪贴板口令快速备份与迁移图源列表（导出时自动剔除全部个人账号与密钥）。

### 支持的公开协议家族

| 协议家族 | 引擎标识 | 协议能力 |
| :--- | :--- | :--- |
| **Danbooru REST** | `danbooru` | 游标分页、图集、翻译标注、评论、标签补全、远端收藏同步 |
| **Moebooru** | `moebooru` | 高清插画壁纸与动画原画 MP4 片段、图集与标签联想 |
| **DAPI XML / JSON** | `safebooru` / `gelbooru_v2` / `rule34` | 多标签检索、标签补全、多镜像站点兼容 |
| **e926 / e621 API** | `e621` | 游标分页、严格遵循官方速率规范、图集与标注 |
| **Philomena** | `philomena` | 过滤器感知画廊接口与完整标签分类 |
| **Zerochan / E-Shuushuu / Anime-Pictures** | `zerochan` / `eshuushuu` / `anime_pictures` | 高清二次元插画与壁纸画廊解析 |
| **自建站与本地工具** | `szurubooru` / `shimmie2` / `hydrus` | 私有自建图库与局域网 Hydrus Client API 批量推送 |
| **声明式与流媒体协议** | `custom_json` / `kvs` | 用户自定义 JSON Path 映射规则与通用流媒体列表解析 |

---

## 系统架构一览

```mermaid
flowchart LR
    UI["Flutter Material 3 界面<br/>瀑布流 · 查看器 · 单站精细设定"] --> State["Riverpod 状态与同步<br/>分页引擎 · 关注流 · SourcePackCodec"]
    State --> Engines["BooruRegistry<br/>15 大模块化协议适配器"]
    State --> Local["本地优先存储层<br/>SQLite3 FTS5 · Hive · Android Keystore"]
    State --> Media["原生媒体渲染管线<br/>libmpv (media_kit) · 4x 量化缩放 · Ugoira GIF"]
    Engines --> Net["混合网络传输层<br/>Cronet HTTP/3 · SOCKS5/HTTP 代理 · DoH · 礼貌限流"]
    UI -.-> SPI["EntitlementProviderSpi<br/>解耦式开源核心扩展槽位"]
```

---

## 开源核心（Open-Core）与良心使用承诺

本仓库以 **GNU AGPL-3.0-or-later** 协议开放 **BooruNova 社区核心底座**。[GitHub Releases](https://github.com/qingzhuo-cn/boorunova/releases) 发布的官方预编译包在完整保留免费版良心体验的基础上，提供可选的 `Plus / Pro` 本地效率与视觉扩展支持个人独立开发者长期维护：

- **零广告、零弹窗骚扰**：无开屏广告、无信息流推广、绝不打断正常看图。
- **诚意满满的免费日常体验**：直接开放无损原图保存、2,000 条本地 SQLite 极速收藏、常规站内动图完整播放，以及全部单站防封与代理分流能力。
- **永不绑架用户历史数据**：您的收藏库、自定义画集与已配置站点 100% 属于本地资产——即便任何增值扩展到期，历史数据依然永久可看、可搜、可随时导出备份。

---

## 从源码构建

### 环境要求
- **Flutter `3.50.1+`**（`Dart 3.14+`）
- **Java 21 (Temurin)** 与 **Android SDK Platform 36**（`NDK 25.1.8937393`、`CMake 3.22.1`）

### 常用命令

```bash
# 1. 安装依赖
flutter pub get

# 2. 运行严格静态分析与全量测试
flutter analyze --fatal-infos
flutter test

# 3. 构建 Android arm64 正式包
flutter build apk --release --target-platform android-arm64
```

### 自动化 CI 源码门禁
每次提交与 PR 均通过 [CI 工作流](.github/workflows/ci.yml) 自动检验：
- `flutter analyze --fatal-infos` 与全量 `flutter test`
- `tool/check_site_presets.sh` —— 强制出厂预置单一数据面约束
- `tool/check_preview_urls.sh` —— 强制预览画质决策点唯一性
- `tool/check_i18n_coverage.sh` —— 确保界面层 0 硬编码中文字符串
- Android `AndroidManifest.xml` 与 `aapt2` 装机权限双重校验

---

## 参与贡献与开源协议

欢迎提交 Issue、协议解析器修复与代码改进，贡献前请参阅 [CONTRIBUTING.md](CONTRIBUTING.md)。

本项目开源核心采用 [GNU Affero General Public License v3.0 or later (AGPL-3.0-or-later)](LICENSE) 协议授权。
