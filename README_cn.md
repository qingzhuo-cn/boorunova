<div align="center">

<p align="center"><img width="1000px" alt="BooruNova banner" src="docs/assets/banner.svg"></p>

# BooruNova

**跨协议插画参考、动画原画帧学习与本地标签素材管理工具。**
基于 Flutter 原生构建（内置 `SQLite3 FTS5` 毫秒级全文索引、`libmpv` 硬件加速帧级解码、`Cronet HTTP/3` 与 `HTTP / SOCKS5` 本地代理支持）。

[English](README.md) / 简体中文

[![License](https://img.shields.io/badge/license-AGPL--3.0-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android%208.0%2B-green.svg)](https://github.com/qingzhuo-cn/boorunova/releases)
[![Language](https://img.shields.io/badge/language-Dart%20%2F%20Flutter-0175C2.svg)](https://flutter.dev)

</div>

---

## 项目简介

**BooruNova** 是一款面向插画师、动画原画学习者与数字视觉收集者的本地优先多协议画廊客户端。支持通过统一的瀑布流、标签补全与本地画集管理多种公开图库协议（`Danbooru`、`Moebooru`、`DAPI XML/JSON`、`Philomena`、`Szurubooru`、`Shimmie2`、`Hydrus 本地客户端 API`、`Custom JSON` 自定义规则及通用流媒体列表协议）。

> **重要网络连通性与内容免责声明**
> 1. **工具中立性**：本软件仅作为通用本地协议客户端（性质同浏览器或本地播放器），不存储、不托管任何图片或视频内容。出厂仅内置全年龄公开艺术与动画作画参考示例站（`Safebooru`、`Sakugabooru`、`Konachan.net`、`Danbooru Safe`、`Zerochan`、`E-Shuushuu`、`e926`、`Derpibooru`）。
> 2. **网络环境与 DoH 边界说明**：软件内置的 **DoH（加密 DNS）仅用于防止域名解析污染**。对于在特定运营商网络下存在海外 IP 连接受阻的外部站点，**单开内置 DoH 无法直连**，请用户自行确保网络环境畅通或在「设置 → 网络」中配置自备的本地 `HTTP / SOCKS5` 代理端口。本软件及任何增值订阅均**绝不包含**任何网络代理或翻墙节点服务。

## v2.0 核心特性

- **高性能原生四大件**：
  - **`SQLite3 + FTS5` 检索引擎**：支持中日韩双语标签秒级模糊检索与本地多画集收藏管理。
  - **`libmpv` 硬解播放内核**：原生硬解 WebM / VP9 / AV1 / MP4 与作画片段，支持 A-B 区间循环、倍速、无损 PNG 截帧与 Ugoira 动图转 GIF 导出。
  - **`Cronet (HTTP/2 & QUIC)` + `SOCKS5/HTTP` 代理**：支持全局与单站点独立网络分流。
- **单站点精细策略与反拦截保护**：
  - 支持智能分流 `User-Agent`、自定义请求头、内置 WebView 网页登录/过盾提取通行 Cookie、单域名礼貌限速（防止高频请求影响源站）及单站默认隐式过滤词。
- **灵活的图源配置管理**：
  - 支持输入任意兼容站点 URL 自动识别协议引擎，也支持通过无密钥的 `Source Spec v1` JSON 或 `BN1$` 编码口令快速备份与迁移站点配置。

## 开源与发行说明（Open-Core）

本仓库托管 **BooruNova 社区开源核心底座**（`AGPL-3.0-or-later`）及 `EntitlementProviderSpi` 扩展槽位接口。[GitHub Releases](https://github.com/qingzhuo-cn/boorunova/releases) 发布的官方安装包在完整保留免费版良心日常体验（无广告、每日无损原图下载、两千条本地收藏、到期绝不锁历史数据）的基础上，提供可选的 `Plus / Pro` 本地效率与高阶视觉扩展支持独立开发者持续维护。

## 本地构建

```bash
flutter pub get
flutter analyze --no-pub
flutter test
flutter build apk --release --target-platform android-arm64
```

## 开源协议

本项目开源底座采用 [GNU AGPL-3.0-or-later](LICENSE) 协议授权。
