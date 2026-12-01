<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/banner-light.svg">
  <img alt="BooruNova — One native gallery workspace for illustrations, sakuga keyframes & open booru protocols" src="docs/assets/banner-dark.svg" width="100%">
</picture>

<br>

<h3>
  <em>Stop wrestling with clunky mobile web galleries.</em><br>
  Collect, inspect, filter, and study art &amp; sakuga keyframes in one silky, local-first native app.
</h3>

<p>
  <a href="README.md"><img src="https://img.shields.io/badge/Language-English-0284C7?style=for-the-badge" alt="English"></a>
  <a href="README_cn.md"><img src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-%E6%9F%A5%E7%9C%8B%E4%B8%AD%E6%96%87%E4%BB%8B%E7%BB%8D-0D9488?style=for-the-badge" alt="简体中文"></a>
</p>

<p>
  <a href="https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml"><img src="https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-AGPL--3.0-6366F1?style=flat-square" alt="License"></a>
  <a href="https://github.com/qingzhuo-cn/boorunova/releases"><img src="https://img.shields.io/badge/Android-8.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android 8.0+"></a>
  <a href="https://flutter.dev"><img src="https://img.shields.io/badge/Flutter-3.50%2B-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter"></a>
  <img src="https://img.shields.io/badge/Engines-15%20Protocols-0D9488?style=flat-square" alt="15 Protocol Engines">
  <img src="https://img.shields.io/badge/Tests-1%2C002%20Passing-10B981?style=flat-square" alt="1002 Tests">
</p>

<p>
  <a href="#highlights">Highlights</a> &nbsp;·&nbsp;
  <a href="#preview">Preview</a> &nbsp;·&nbsp;
  <a href="#protocols">Protocols</a> &nbsp;·&nbsp;
  <a href="#source-packs">Source Packs</a> &nbsp;·&nbsp;
  <a href="#architecture">Architecture</a> &nbsp;·&nbsp;
  <a href="#open-core">Open-Core</a> &nbsp;·&nbsp;
  <a href="#build">Build</a>
</p>

<img src="docs/assets/divider.svg" width="100%" alt="">

</div>

<a id="highlights"></a>

## ✨ At a Glance

Whether you are an illustrator building moodboards, a sakuga animator breaking down 60fps cuts frame by frame, or an archivist organizing local collections across self-hosted boards — **BooruNova** turns fragmented imageboards into a unified, distraction-free creative workspace.

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>⚡ Silky Gallery &amp; Aggregated Search</h3>
      <ul>
        <li><b>Adaptive Masonry</b> (2–6 columns) with 4× quantized decode tiers, long-press floating peek, slideshow &amp; offline feed snapshots.</li>
        <li><b>Cross-Site Aggregated Search</b> queries multiple saved boards in parallel, merges &amp; ranks by score, and isolates per-site errors.</li>
        <li><b>SQLite3 FTS5 Trigram Index</b> delivers millisecond CJK &amp; English substring search across tens of thousands of local favorites &amp; tag dictionaries.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>🎬 Built-in Sakuga &amp; Media Lab</h3>
      <ul>
        <li><b>Hardware-Accelerated <code>libmpv</code></b> (<code>media_kit</code>) decodes WebM, VP9, AV1, MP4, MKV, and HLS streams effortlessly.</li>
        <li><b>Study-Grade Playback</b>: <code>0.25×–2.0×</code> variable speed, A-B loop, frame-by-frame inspection, and one-tap <b>lossless PNG frame capture</b>.</li>
        <li><b>Background-Isolate Ugoira → GIF</b> conversion keeps the UI locked at high frame rates while encoding animations.</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🌐 Polite &amp; Resilient Network Stack</h3>
      <ul>
        <li><b>Cronet HTTP/2 &amp; HTTP/3 (QUIC)</b> multiplexed loading + pure-Dart <b>SOCKS5 / HTTP</b> proxy &amp; built-in <b>DoH</b>.</li>
        <li><b>Per-Site Anti-Block Toolkit</b>: Smart/Custom <code>User-Agent</code>, custom headers, same-origin <code>Referer</code>, per-site proxy split routing &amp; mirror failover.</li>
        <li><b>WebView Session Pass &amp; Rate Limiter</b>: Interactive Cloudflare cookie capture + polite per-host concurrency throttling that respects upstream servers.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>📦 Portable <code>BN1$</code> Packs &amp; Privacy</h3>
      <ul>
        <li><b>Zero Vendor Lock-in</b>: Share server lists via compact <code>BN1$</code> clipboard codes, <code>Source Spec v1</code> JSON files, or remote subscriptions — credentials stripped automatically.</li>
        <li><b>1-Click Protocol Auto-Detect</b>: Paste any compatible board URL and <code>BooruRegistry</code> probes its protocol automatically.</li>
        <li><b>Local-First Vault</b>: Android Keystore encrypted API keys, <code>allowBackup="false"</code>, <code>FLAG_SECURE</code> screen blur, App Lock, <b>zero ads &amp; zero telemetry</b>.</li>
      </ul>
    </td>
  </tr>
</table>

<br>

<a id="preview"></a>

## 🖼️ Interface Preview

<div align="center">
  <table>
    <tr>
      <td align="center" width="50%">
        <img src="docs/screenshots/home.png" width="320" alt="BooruNova Masonry Timeline"><br><br>
        <b>Adaptive Masonry &amp; Instant Collection</b><br>
        <sub>Crisp aspect-ratio waterfall · 1-tap favorite · instant source switching</sub>
      </td>
      <td align="center" width="50%">
        <img src="docs/screenshots/search.png" width="320" alt="BooruNova Tag Autocomplete"><br><br>
        <b>Debounced Tag Autocomplete &amp; Filters</b><br>
        <sub>Bilingual tag lookup · scoped blacklist · cross-site aggregated search</sub>
      </td>
    </tr>
  </table>
</div>

<br>

## 🔍 Craftsmanship & Power-User Toolkit

<details open>
<summary><b>🗂️ Productivity, Pools, Batch Tools &amp; Offline Snapshots</b></summary>
<br>

- **Cross-Page Multi-Select Batch Engine**: Long-press on **Favorites**, **Pools**, **Download History**, or **Search History** to bulk favorite, download, share links, export/import JSON, or clean records (with optional local file deletion).
- **Scoped Tag Blacklist**: Define global or per-site blacklist rules with inline editing, JSON import/export, and consistent enforcement across Home, Explore, Pools, Random, and Aggregated Search.
- **Pools, Comments &amp; Translated Notes**: Dedicated pool reader with comic/spread viewing and overlaid translated artwork notes wherever the protocol exposes them.
- **Offline Metadata Snapshots &amp; Smart Cache**: Recently browsed feeds persist lightweight metadata snapshots locally; storage cleanup strictly protects files referenced by your download history.
- **5 Native Languages**: `English` · `简体中文` · `繁體中文` · `日本語` · `한국어` — enforced by CI (`check_i18n_coverage.sh`) with zero hardcoded UI strings.

</details>

<details>
<summary><b>⚙️ Per-Site Fine Controls (<code>ServerPreferences</code>)</b></summary>
<br>

Every configured board can be tuned independently without affecting other sites:
- **User-Agent Mode**: `Default`, `Smart Browser-Compatible UA`, or `Custom UA`
- **Custom HTTP Headers**: Per-site extra request headers with automatic same-origin `Referer` handling
- **Proxy Split Routing**: Follow Global · Direct Connection · Custom Per-Site `HTTP / SOCKS5` Proxy
- **Query Tuning**: Custom per-page item limit (`pageLimit`) &amp; default implicit filter tags (`implicitTags`)
- **Cloudflare Interactive Verification**: Built-in WebView captures `cf_clearance` + session cookies + matching UA strictly on your device

</details>

<details>
<summary><b>🔒 Security, Backups &amp; Manifest Guardrails</b></summary>
<br>

- **Credential Isolation**: API keys and logins live solely inside Android Keystore (`FlutterSecureStorage`) and are **never** written to JSON/ZIP backups or `BN1$` share packs.
- **Full Portable Backups (`Schema v2`)**: Export/import complete JSON or ZIP archives covering settings, servers, blacklists, favorites, watch/search/download history, and custom Hosts — with pre-import count preview and smart merge rules.
- **Automated APK Manifest Verification**: Every CI run inspects the compiled APK via `aapt2` to guarantee `allowBackup="false"`, zero `REQUEST_INSTALL_PACKAGES`, zero `MANAGE_EXTERNAL_STORAGE`, and strictly scoped Android 13+ media permissions.

</details>

<br>

<a id="protocols"></a>

## 🧩 15 Protocol Engines

BooruNova speaks open imageboard &amp; gallery protocols natively — from public illustration archives to self-hosted LAN servers:

| Ecosystem | Engine IDs | Highlights |
| :--- | :--- | :--- |
| **Danbooru Family** | `danbooru` | Cursor pagination, pools, translated notes, comments, tag autocomplete, remote favorites |
| **Moebooru Family** | `moebooru` | High-resolution illustrations &amp; animation keyframe MP4 clips, pools, autocomplete |
| **DAPI XML / JSON** | `safebooru` · `gelbooru_v2` · `rule34` | Broad DAPI compatibility, tag autocomplete, multi-mirror failover |
| **e926 / e621 API** | `e621` | Cursor pagination, strict polite official rate-limit compliance, pools &amp; notes |
| **Philomena** | `philomena` | Filter-aware gallery API &amp; rich tag metadata |
| **Artwork Galleries** | `zerochan` · `eshuushuu` · `anime_pictures` | Curated illustration boards &amp; high-DPI wallpaper feeds |
| **Self-Hosted &amp; Local** | `szurubooru` · `shimmie2` · `hydrus` | Private LAN boorus &amp; direct **Hydrus Client API** push integration |
| **Declarative &amp; Media** | `custom_json` · `kvs` | User-defined JSONPath site adapter &amp; generic streaming media feeds |

<br>

<a id="source-packs"></a>

## 📦 Portable `BN1$` Source Packs &amp; Out-of-the-Box Presets

BooruNova ships **clean out of the box** with **8 wholesome, general-audience public illustration &amp; animation study presets** — and gives you effortless ways to add any other compatible server you choose:

<div align="center">

`Safebooru` · `Danbooru Safe` · `Sakugabooru` · `Konachan.net` · `Zerochan` · `E-Shuushuu` · `e926` · `Derpibooru`

</div>

- **Clipboard Auto-Sense**: Copy any `BN1$...` token and open *Server Management* to preview &amp; import in one tap.
- **Standard `Source Spec v1`**: Import from local `.json` files, paste raw JSON, or subscribe to community-maintained remote JSON indexes.
- **Zero Lock-In**: Export your own curated list as a credential-free `BN1$` code or JSON file at any time.

> [!IMPORTANT]
> **Tool Neutrality &amp; Network Connectivity Boundary**
> - **Neutral Local Client**: BooruNova works like a browser or local media player. It hosts zero content and makes no affiliation claims with any third-party site.
> - **DoH ≠ Proxy / VPN**: Built-in **DNS over HTTPS (DoH)** only protects DNS resolution. Upstream sites affected by regional IP-level blocking cannot be reached with DoH alone and require your own compliant network environment or local `HTTP / SOCKS5` proxy. Neither BooruNova nor any optional module bundles proxy nodes or VPN services.

<br>

<a id="architecture"></a>

## 🏗️ Architecture

```mermaid
flowchart LR
    subgraph UI["Presentation · Flutter Material 3"]
        A["Masonry Feed · Viewer · Aggregated Search<br/>Pools · Batch Bar · Server Controls"]
    end

    subgraph State["State & Domain · Riverpod"]
        B["Pagination · Watchlist · Scoped Blacklist<br/>SourcePackCodec (BN1$) · Backup v2"]
    end

    subgraph Core["Engines · Storage · Native Media"]
        C["BooruRegistry<br/>15 Modular Protocol Adapters"]
        D["Local-First Vault<br/>SQLite3 FTS5 · Hive · Keystore"]
        E["Native Media Pipeline<br/>libmpv · 4× Decode · Ugoira GIF"]
    end

    subgraph Net["Resilient Transport Layer"]
        F["Cronet HTTP/3 QUIC · Pure-Dart SOCKS5/HTTP<br/>Built-in DoH · Polite HostRateLimiter · CF WebView"]
    end

    UI --> State
    State --> C
    State --> D
    State --> E
    C --> Net
    UI -.-> SPI["EntitlementProviderSpi<br/>Decoupled Open-Core Extension Slot"]
```

<br>

<a id="open-core"></a>

## 💎 Open-Core &amp; Fair-Use Pledge

This repository contains the complete **BooruNova Community Open-Core** client licensed under **GNU AGPL-3.0-or-later**. Official prebuilt releases on [GitHub Releases](https://github.com/qingzhuo-cn/boorunova/releases) include optional local productivity extensions (`Plus / Pro`) to sustain independent, ad-free development.

| Our Promise | What It Means for Every User |
| :--- | :--- |
| **🚫 Zero Ads, Zero Nagging** | No splash ads, no feed banners, no dark-pattern popups, no telemetry trackers. |
| **🎁 Generous Free Baseline** | Lossless `Original` image saving, 2,000 SQLite-indexed local favorites, full in-site animation playback, and **100% unrestricted** per-site network, proxy &amp; anti-block controls. |
| **🔐 Zero Data Hostage — Ever** | Your favorites, collections, blacklists, and configured servers belong to your device forever — always browsable, searchable, and exportable even if an optional plan expires. |

<br>

<a id="build"></a>

## 🛠️ Build from Source

### Prerequisites
- **Flutter `3.50.1+`** (`Dart 3.14+`)
- **Java 21 (Temurin)**
- **Android SDK Platform 36** · **Build-Tools `36.0.0`** · **NDK `28.2.13676358`** · **CMake `3.22.1`**

### Quick Commands

```bash
# 1. Fetch dependencies
flutter pub get

# 2. Static analysis & full test suite (1,002 tests)
flutter analyze --fatal-infos
flutter test

# 3. Build an arm64 debug APK
flutter build apk --debug --target-platform android-arm64
```

<details>
<summary><b>✅ Automated CI Guardrails (Run on Every Push &amp; PR)</b></summary>
<br>

- `flutter analyze --fatal-infos` — Zero warnings, zero info-level lints
- `flutter test` — 1,002 unit, widget, golden, and large-dataset regression tests
- `scripts/check_site_presets.sh` — Single source-of-truth enforcement for preset sites
- `scripts/check_preview_urls.sh` — Unified preview-URL selection invariant
- `scripts/check_i18n_coverage.sh` — 100% localized UI string coverage
- `aapt2` APK manifest audit — Verifies final merged AndroidManifest permissions &amp; backup policy

</details>

<br>

<div align="center">

<img src="docs/assets/divider.svg" width="100%" alt="">

<br>

Licensed under **[GNU AGPL-3.0-or-later](LICENSE)** · Crafted with ❤️ for artists, animators &amp; collectors.

<br>

<sub>If BooruNova improves your creative workflow, consider giving the repo a ⭐!</sub>

</div>
