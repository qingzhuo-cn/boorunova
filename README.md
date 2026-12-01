<div align="center">

<p align="center">
  <img width="920" alt="BooruNova Banner" src="docs/assets/banner.svg">
</p>

# BooruNova

**A fast, local-first illustration reference, animation keyframe viewer & multi-protocol gallery organizer.**

Built natively with **Flutter**, powered by **SQLite3 FTS5**, **libmpv**, and **Cronet HTTP/3**.

English &nbsp;·&nbsp; [简体中文](README_cn.md)

[![CI](https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml/badge.svg)](https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml)
[![License: AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue.svg)](LICENSE)
[![Platform: Android 8.0+](https://img.shields.io/badge/Platform-Android%208.0%2B-3DDC84.svg?logo=android&logoColor=white)](https://github.com/qingzhuo-cn/boorunova/releases)
[![Flutter 3.50+](https://img.shields.io/badge/Flutter-3.50%2B-02569B.svg?logo=flutter&logoColor=white)](https://flutter.dev)
[![Releases](https://img.shields.io/github/v/release/qingzhuo-cn/boorunova?include_prereleases&label=Release)](https://github.com/qingzhuo-cn/boorunova/releases)
[![GitHub Stars](https://img.shields.io/github/stars/qingzhuo-cn/boorunova?style=social)](https://github.com/qingzhuo-cn/boorunova)

</div>

---

> [!IMPORTANT]
> **Tool Neutrality & Network Connectivity Notice**
> - **Local-First Neutral Client**: BooruNova is an independent client application (similar to a web browser or local media player). It hosts no content and ships only with **8 safe, general-audience public illustration & animation study presets** out of the box.
> - **DoH vs. Proxy Boundary**: Built-in **DNS over HTTPS (DoH)** only encrypts DNS lookups. External servers affected by regional IP-level restrictions cannot be reached with DoH alone and require your own compliant network environment or local `HTTP / SOCKS5` proxy. Neither BooruNova nor any optional extension includes VPN or proxy node services.

---

## Visual Preview

<div align="center">
  <img src="docs/screenshots/home.png" width="320" alt="BooruNova Masonry Timeline">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/screenshots/search.png" width="320" alt="BooruNova Tag Autocomplete">
  <br>
  <sub><b>Left:</b> Adaptive masonry gallery timeline with instant favorite &nbsp;·&nbsp; <b>Right:</b> Fast debounced tag autocomplete & search filters</sub>
</div>

---

## Why BooruNova v2.0?

Illustrators, sakuga animators, and digital art collectors often juggle a dozen incompatible gallery sites and clunky mobile browsers. **BooruNova** unifies open gallery protocols into one silky, native, local-first workspace:

| Core Pillar | What Powers It | Real-World Benefit |
| :--- | :--- | :--- |
| **⚡ Instant Local Index** | Embedded **`SQLite3 + FTS5`** (`trigram` tokenizer, WAL mode) | Millisecond CJK & English substring search across tens of thousands of favorites, history items, and bilingual tag dictionaries. |
| **🎬 Keyframe Media Core** | Hardware-accelerated **`libmpv` (`media_kit`)** | Smooth decoding for WebM, VP9, AV1, MP4, MKV, and HLS animation clips with A-B looping, `0.25x–2.0x` speed, lossless PNG frame capture, and background-isolate Ugoira-to-GIF export. |
| **🌐 Modern Transport** | Android **`Cronet` (HTTP/2 & HTTP/3 QUIC)** + pure-Dart **`SOCKS5 / HTTP`** | Multiplexed thumbnail loading, built-in DoH, automatic backup-mirror failover, and per-site direct/proxy split routing. |
| **🛡️ Per-Site Fine Controls** | Granular **`ServerPreferences`** + **`HostRateLimiter`** | Smart `User-Agent` strategy, custom headers, built-in WebView session/challenge cookie pass, polite per-host concurrency throttling, custom page limits, and default implicit filter tags. |

---

## Key Capabilities

### Browsing & Deep Inspection
- **Adaptive Masonry Grid**: 2–6 customizable columns, pinch-to-zoom viewer with 4x quantized sharp decode tiers, long-press floating peek, slideshow mode, and keyboard/desktop-ready navigation.
- **Pools, Comments & Notes**: Full image-set browsing, comic/spread reading modes, and translated overlay notes where supported by the protocol.
- **Privacy & Security**: Keystore-encrypted API credential storage (`FlutterSecureStorage`), app lock, privacy screen blur (`FLAG_SECURE`), and encrypted `.bnbackup` full archive export/import.

### Flexible Source Management (`Source Spec v1` & `BN1$`)
- **Clean Out-of-the-Box Experience**: Includes 8 wholesome public illustration & animation study sites (`Safebooru`, `Danbooru Safe`, `Sakugabooru`, `Konachan.net`, `Zerochan`, `E-Shuushuu`, `e926`, `Derpibooru`).
- **Auto-Detect Any Compatible Server**: Enter any compatible URL and `BooruRegistry` concurrently probes protocol signatures to configure it automatically.
- **Credential-Free `BN1$` Share Codes & JSON Packs**: Export or import source lists via standard `Source Spec v1` JSON, remote subscription URLs, `.json` files, or compact `BN1$` clipboard codes (all personal API keys and logins are stripped automatically).

### Supported Open Protocols

| Protocol Family | Engine ID | Capabilities |
| :--- | :--- | :--- |
| **Danbooru REST** | `danbooru` | Cursor pagination, pools, notes, comments, autocomplete, remote favorites |
| **Moebooru** | `moebooru` | High-res illustrations & animation keyframe MP4 clips, pools, autocomplete |
| **DAPI XML / JSON** | `safebooru` / `gelbooru_v2` / `rule34` | Tag search, autocomplete, multi-mirror compatibility |
| **e926 / e621 API** | `e621` | Cursor pagination, polite official rate-limit compliance, pools & notes |
| **Philomena** | `philomena` | Filter-aware gallery API & tag metadata |
| **Zerochan / E-Shuushuu / Anime-Pictures** | `zerochan` / `eshuushuu` / `anime_pictures` | Artwork galleries & high-resolution wallpaper feeds |
| **Self-Hosted & Local Tools** | `szurubooru` / `shimmie2` / `hydrus` | LAN/self-hosted boorus & direct Hydrus Client API push |
| **Declarative & Streaming** | `custom_json` / `kvs` | User-defined JSON Path site adapter & generic streaming media lists |

---

## Architecture Overview

```mermaid
flowchart LR
    UI["Flutter Material 3 UI<br/>Masonry · Viewer · Server Controls"] --> State["Riverpod State & Sync<br/>Pagination · Watchlist · SourcePackCodec"]
    State --> Engines["BooruRegistry<br/>15 Modular Protocol Adapters"]
    State --> Local["Local-First Storage<br/>SQLite3 FTS5 · Hive · Android Keystore"]
    State --> Media["Native Media Pipeline<br/>libmpv (media_kit) · 4x Decode · Ugoira GIF"]
    Engines --> Net["Hybrid Network Layer<br/>Cronet HTTP/3 · SOCKS5/HTTP Proxy · DoH · Polite Rate Limiter"]
    UI -.-> SPI["EntitlementProviderSpi<br/>Clean Open-Core Extension Slot"]
```

---

## Open-Core Philosophy & Fair-Use Commitment

This repository hosts the **BooruNova Community Open-Core** codebase under **GNU AGPL-3.0-or-later**. Official prebuilt binaries distributed on [GitHub Releases](https://github.com/qingzhuo-cn/boorunova/releases) include optional `Plus / Pro` local productivity extensions to sustain independent development:

- **Zero Ads & Zero Nagging**: No splash ads, no feed banners, no forced interruptions.
- **Generous Free Experience**: Lossless `Original` image saving, 2,000 local SQLite favorites, full in-site animation playback, and unrestricted access to all per-site anti-block & proxy settings.
- **No Data Hostage Guarantee**: Your favorites, custom collections, and configured servers remain 100% locally owned, browsable, searchable, and exportable forever—even if an optional subscription expires.

---

## Build from Source

### Prerequisites
- **Flutter `3.50.1+`** (`Dart 3.14+`)
- **Java 21 (Temurin)** & **Android SDK Platform 36** (`NDK 25.1.8937393`, `CMake 3.22.1`)

### Commands

```bash
# 1. Install dependencies
flutter pub get

# 2. Run static analysis & full test suite
flutter analyze --fatal-infos
flutter test

# 3. Build Android arm64 release APK
flutter build apk --release --target-platform android-arm64
```

### Source-Level CI Guards
Every pull request and push to `main` is automatically verified by [CI](.github/workflows/ci.yml):
- `flutter analyze --fatal-infos` & `flutter test`
- `tool/check_site_presets.sh` — single source of truth for factory presets
- `tool/check_preview_urls.sh` — unified image quality selection guard
- `tool/check_i18n_coverage.sh` — 0 hardcoded UI strings outside l10n
- Android `AndroidManifest.xml` & `aapt2` APK permission verification

---

## Contributing & License

Contributions, bug reports, and protocol parser improvements are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

Licensed under the [GNU Affero General Public License v3.0 or later (AGPL-3.0-or-later)](LICENSE).
