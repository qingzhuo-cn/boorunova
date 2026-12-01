<div align="center">

<p align="center"><img width="1000px" alt="BooruNova banner" src="docs/assets/banner.svg"></p>

# BooruNova

**Cross-platform illustration reference, animation keyframe study & local tag manager.**
Built natively with Flutter (`SQLite3 FTS5`, `libmpv` hardware video/keyframe decoding, `Cronet HTTP/3` & `SOCKS5/HTTP` proxy support).

English / [简体中文](README_cn.md)

[![License](https://img.shields.io/badge/license-AGPL--3.0-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android%208.0%2B-green.svg)](https://github.com/qingzhuo-cn/boorunova/releases)
[![Language](https://img.shields.io/badge/language-Dart%20%2F%20Flutter-0175C2.svg)](https://flutter.dev)

</div>

---

## Overview

**BooruNova** is a fast, local-first visual reference browser and tag organizer for illustrators, animators, and digital art collectors. It speaks open gallery & media protocols (`Danbooru`, `Moebooru`, `DAPI XML/JSON`, `Philomena`, `Szurubooru`, `Shimmie2`, `Hydrus Client API`, `Custom JSON`, and streaming media feeds) under a single unified timeline.

> **Important Network & Content Disclaimer**
> - BooruNova is a **neutral local client tool** (similar to a web browser or media player). Out of the box, it includes only safe, public general-audience illustration & animation keyframe study presets (`Safebooru`, `Sakugabooru`, `Konachan.net`, `Danbooru Safe`, `Zerochan`, `E-Shuushuu`, `e926`, `Derpibooru`).
> - Built-in **DoH (DNS over HTTPS)** only encrypts DNS resolution. External sites experiencing regional IP blocks cannot be reached with DoH alone and require your own compliant network environment or local `HTTP / SOCKS5` proxy. BooruNova never provides VPN/proxy services or hosts any media content.

## Highlights

- **v2.0 Native Core**:
  - `SQLite3 + FTS5` trigram local index for instant CJK/English tag & collection search across tens of thousands of items.
  - `libmpv` (`media_kit`) hardware-accelerated playback for WebM/VP9/AV1/MP4 animation clips, A-B looping, variable speed (`0.25x–2.0x`), lossless PNG frame capture, and Ugoira-to-GIF export.
  - `Cronet` HTTP/2 & HTTP/3 (QUIC) transport + pure-Dart `SOCKS5` / `HTTP` proxy routing.
- **Fine-Grained Per-Site Controls**:
  - Smart `User-Agent` strategy, custom headers, built-in WebView session/challenge cookie pass, per-site proxy routing, polite per-host concurrency throttling, and default implicit filter tags.
- **Flexible Source Management**:
  - Add any compatible gallery by URL with automatic protocol detection, or import/export credential-free `Source Spec v1` JSON / `BN1$` compact share codes.

## Open-Core Architecture

This repository hosts the **BooruNova Community Open-Core** base (`AGPL-3.0-or-later`) along with the `EntitlementProviderSpi` extension interface. Official prebuilt release packages in [GitHub Releases](https://github.com/qingzhuo-cn/boorunova/releases) include optional `Plus / Pro` local productivity extensions.

## Development

```bash
flutter pub get
flutter analyze --no-pub
flutter test
flutter build apk --release --target-platform android-arm64
```

## License

Licensed under [GNU AGPL-3.0-or-later](LICENSE).
