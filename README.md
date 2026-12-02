<div align="center">

<br>

<a href="https://github.com/qingzhuo-cn/boorunova">
  <img src="docs/assets/app_icon.png" width="128" height="128" alt="BooruNova App Icon">
</a>

<h1>BooruNova</h1>

<p>
  <strong>Your gallery shouldn't live inside twelve lagging browser tabs.</strong><br>
  One fast, local-first native studio for illustrations, 60fps sakuga keyframes, and 15 open booru protocols.
</p>

<p>
  <strong>🌐 English</strong> &nbsp;|&nbsp; <a href="./README_cn.md">简体中文</a>
</p>

<p>
  <a href="https://github.com/qingzhuo-cn/boorunova/releases"><strong>⬇️ Download APK</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/qingzhuo-cn/boorunova/discussions"><strong>💬 Discussions</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/qingzhuo-cn/boorunova/issues"><strong>🐛 Report Issue</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/qingzhuo-cn/boorunova/stargazers"><strong>⭐ Star on GitHub</strong></a>
</p>

<p>
  <a href="https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml"><img src="https://github.com/qingzhuo-cn/boorunova/actions/workflows/ci.yml/badge.svg" alt="CI Status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/AGPL--3.0-Open%20Core-6366F1?style=flat-square" alt="AGPL-3.0"></a>
  <img src="https://img.shields.io/badge/Flutter-3.50%2B-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter 3.50+">
  <img src="https://img.shields.io/badge/Android-8.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android 8.0+">
  <img src="https://img.shields.io/badge/1%2C015%20Tests-Passing-10B981?style=flat-square" alt="1015 Tests">
</p>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/showcase-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/showcase-light.svg">
  <img alt="BooruNova Panorama — Aggregated Multi-Site Search, Adaptive Masonry Gallery, Sakuga libmpv Lab & BN1$ Source Hub" src="docs/assets/showcase-dark.svg" width="100%">
</picture>

<br><br>

<img src="docs/assets/divider.svg" width="100%" alt="">

</div>

<br>

## 🎭 Built for Three Kinds of People

Instead of bolting yet another wrapper onto a single site, **BooruNova** was engineered around how artists, animators, and archivists actually work every day:

<table>
  <tr>
    <td width="33.3%" valign="top">
      <h3 align="center">🎨 Illustrators &amp; Designers</h3>
      <p align="center"><sub><i>Build moodboards at the speed of thought.</i></sub></p>
      <ul>
        <li><b>Adaptive 2–6 Column Masonry</b> with 4× quantized decode tiers &amp; zero aspect-ratio distortion.</li>
        <li><b>Bilingual FTS5 Search</b> finds local favorites &amp; tag dictionaries in milliseconds — even offline.</li>
        <li><b>Keyless Reverse Search</b> defaults to <b>IQDB</b> &amp; <b>Trace.moe</b> (plus optional SauceNAO) with 1-tap site capture.</li>
      </ul>
    </td>
    <td width="33.3%" valign="top">
      <h3 align="center">🎬 Sakuga &amp; Motion Analysts</h3>
      <p align="center"><sub><i>Dissect 60fps cuts frame by frame.</i></sub></p>
      <ul>
        <li><b>Hardware <code>libmpv</code> Core</b> plays WebM, VP9, AV1, MP4, MKV &amp; HLS clips without stutter.</li>
        <li><b>Precision Study Controls</b>: <code>0.25×–2.0×</code> speed, A-B loop rails, and 1-tap <b>lossless PNG frame capture</b>.</li>
        <li><b>Isolate Ugoira → GIF</b> exports animations smoothly on a background thread.</li>
      </ul>
    </td>
    <td width="33.3%" valign="top">
      <h3 align="center">🛰️ Collectors &amp; Self-Hosters</h3>
      <p align="center"><sub><i>One client across public &amp; LAN vaults.</i></sub></p>
      <ul>
        <li><b>Aggregated Multi-Site Search</b> queries boards in parallel, merges by score &amp; isolates errors.</li>
        <li><b>Per-Site Anti-Ban Controls</b>: Smart/Custom UA, custom headers, per-site proxy split &amp; Cloudflare WebView pass.</li>
        <li><b>Self-Hosted Ready</b>: native <code>Hydrus</code>, <code>Szurubooru</code>, <code>Shimmie2</code> &amp; declarative <code>JSONPath</code> adapters.</li>
      </ul>
    </td>
  </tr>
</table>

<br>

## ⚡ Engineered by the Numbers

<div align="center">

| **15** | **&lt; 5 ms** | **HTTP/3** | **5** | **1,015** | **0** |
| :---: | :---: | :---: | :---: | :---: | :---: |
| Modular Protocol<br>Engines | SQLite3 FTS5<br>Trigram Lookup | Cronet QUIC +<br>Dart SOCKS5/DoH | Native Languages<br>(100% CI Guarded) | Automated Tests<br>&amp; APK Audits | Ads, Trackers<br>or Data Lock-in |

</div>

<br>

## 🧭 Universal Importer, `BN1$` Codes &amp; Clean-Room Start

BooruNova stays lightweight and clean right after installation — then imports your existing gallery workflow in seconds without lock-in.

### 1. Eight Wholesome Public Presets Out of the Box
<div align="center">

`Safebooru` · `Danbooru Safe` · `Sakugabooru` · `Konachan.net` · `Zerochan` · `E-Shuushuu` · `e926` · `Derpibooru`

</div>

<p align="center"><sub>All 8 built-in presets are permanently exempt from custom-site quota counts.</sub></p>

### 2. Import From Almost Anywhere — With Checkbox Preview
- **Paste Any URL (Even a Post Link)** — Automatically normalizes to root origin, concurrently probes protocol signatures, and detects DAPI `Missing authentication` boards with a 1-tap shortcut to the site's account key options.
- **Universal File &amp; Text Importer** — Import `.json`, `.zip`, `.html`, or `.txt` files directly from **Onboarding Step 2** or *Server Management*:
  - **`BN1$` Share Codes &amp; `boorunova://import` Deep Links** — System share sheet, clipboard auto-detect, and an explicit 1-tap *"Paste code / URL"* button for privacy-strict Android ROMs.
  - **Existing App Migration** — Imports **Boorusama** (`.json` / `.zip`) and **Flexbooru** JSON backups by protocol metadata with zero credentials retained.
  - **Browser `bookmarks.html` &amp; Multi-Line Text** — Extracts unique hosts, runs bounded concurrent probing, and falls back to offline URL-path heuristics when a host is temporarily unreachable.
  - **Preview &amp; Safe Export** — Review and check/uncheck every discovered site before saving; when sharing your own pack, private LAN IPs &amp; Hydrus endpoints are automatically unchecked by default and you can copy a `BN1$` code with an import guide.
- **Reverse Image Search → 1-Tap Add Site** — Keyless **IQDB** works out of the box when no SauceNAO API key is configured, and matching results from unsaved booru hosts offer a 1-tap `[+ Add host]` action.
- **Portable `Source Spec v1` JSON** — Accepts both `version`/`schema`, `baseUrl`/`url`, and `type`/`engine`:

```json
{
  "schema": "boorunova.sources.v1",
  "name": "Animation & Illustration Study Pack",
  "sources": [
    { "id": "sakugabooru", "name": "Sakugabooru", "url": "https://www.sakugabooru.com", "engine": "moebooru" }
  ]
}
```

> [!IMPORTANT]
> **Neutral Tooling &amp; Network Boundary**
> - **Independent Local Client**: BooruNova hosts no media and operates like a local browser or video player. All API keys stay strictly inside Android Keystore and are automatically stripped from backups and `BN1$` exports. Exported diagnostic logs automatically redact non-preset third-party hostnames as `[custom-host]`.
> - **DoH vs. Proxy**: Built-in **DNS over HTTPS (DoH)** encrypts DNS lookups only. Upstream servers affected by regional IP-level blocking cannot be reached with DoH alone and require your own compliant network environment or local `HTTP / SOCKS5` proxy. BooruNova bundles no VPN or proxy nodes.

<br>

## 🧩 15 Native Protocol Engines

| Family | Engine IDs | Key Capabilities |
| :--- | :--- | :--- |
| **Danbooru REST** | `danbooru` | Cursor pagination, pools, translated notes, comments, autocomplete, remote favorites |
| **Moebooru** | `moebooru` | High-res illustrations &amp; sakuga MP4 keyframes, pools, tag autocomplete |
| **DAPI XML / JSON** | `safebooru` · `gelbooru_v2` · `rule34` | XML/JSON DAPI probing, auth-required detection, autocomplete, multi-mirror failover |
| **e926 / e621 API** | `e621` | Cursor pagination, strict polite official rate-limit compliance, pools &amp; notes |
| **Philomena** | `philomena` | Filter-aware gallery API &amp; rich tag metadata |
| **Art &amp; Wallpaper** | `zerochan` · `eshuushuu` · `anime_pictures` | Curated illustration boards &amp; high-DPI artwork feeds |
| **Self-Hosted &amp; LAN** | `szurubooru` · `shimmie2` · `hydrus` | Private LAN boorus &amp; direct **Hydrus Client API** push |
| **Custom &amp; Media** | `custom_json` · `kvs` | User-defined JSONPath site adapter &amp; generic streaming media feeds |

<br>

<details>
<summary><b>🏗️ Under the Hood — Architecture, Anti-Ban Stack &amp; Privacy Guardrails</b></summary>
<br>

```mermaid
flowchart LR
    UI["Flutter Material 3 UI<br/>Masonry · Viewer · Multi-Search · Batch Bar"] --> State["Riverpod Domain Layer<br/>Pagination · Scoped Blacklist · SourcePackCodec"]
    State --> Engines["BooruRegistry<br/>15 Protocol Adapters"]
    State --> Vault["Local-First Vault<br/>SQLite3 FTS5 · Hive · Keystore"]
    State --> Media["Native Media Pipeline<br/>libmpv · 4× Decode · Ugoira GIF"]
    Engines --> Net["Resilient Network Stack<br/>Cronet HTTP/3 · SOCKS5/HTTP · DoH · Polite Rate Limiter"]
    UI -.-> SPI["EntitlementProviderSpi<br/>Clean Open-Core Extension Slot"]
```

- **Per-Site Fine Tuning (`ServerPreferences`)**: Independent User-Agent mode (`Default` / `Smart Browser UA` / `Custom`), custom HTTP headers, same-origin `Referer`, per-site proxy override (`Global` / `Direct` / `Custom HTTP or SOCKS5`), custom `pageLimit`, default `implicitTags`, and interactive local Cloudflare WebView session capture.
- **Polite Concurrency (`HostRateLimiter`)**: Enforces per-host active request limits and minimum intervals so upstream community boards are never hammered.
- **Cross-Page Batch Engine &amp; Offline Snapshots**: Multi-select across Favorites, Pools, Download History, and Search History; automatic offline feed metadata snapshots; cache cleaner strictly protects downloaded files.
- **Hardened Android Packaging &amp; Log Redaction**: `allowBackup="false"`, `FLAG_SECURE` screen blur, App Lock, encrypted Keystore credentials, automatic third-party host masking in diagnostic logs, portable `Schema v2` JSON/ZIP backups, and `aapt2` APK manifest verification on every CI build.
- **Native Localization**: `English` · `简体中文` · `繁體中文` · `日本語` · `한국어` (`check_i18n_coverage.sh` enforced).

</details>

<br>

## 🤝 The Open-Core Promise &amp; Contributing

This repository ships the full **BooruNova Community Open-Core** codebase under **[GNU AGPL-3.0-or-later](LICENSE)**. Official prebuilt releases include optional `Plus / Pro` local productivity extensions to keep development independent and sustainable — governed by three unbreakable rules:

1. **Zero Ads, Zero Dark Patterns** — No splash ads, no feed banners, no telemetry SDKs, no pop-up nagging.
2. **Generous Free Baseline** — Lossless `Original` downloads, 2,000 SQLite-indexed favorites, full in-site animation playback, keyless IQDB/Trace.moe reverse search, and **every single per-site proxy / anti-ban control** remain open to everyone.
3. **Zero Data Hostage, Forever** — Every favorite, collection, blacklist rule, and server config lives on your device and stays 100% browsable, searchable, and exportable even if an optional subscription expires.

Interested in contributing? Please review [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request, or join [GitHub Discussions](https://github.com/qingzhuo-cn/boorunova/discussions) to share ideas and protocol questions.

<br>

## 🚀 Build in Three Commands

> Requires **Flutter `3.50.1+`** (`Dart 3.14+`), **Java 21 (Temurin)**, and **Android SDK 36** (`build-tools 36.0.0`, `NDK 28.2.13676358`, `CMake 3.22.1`).

```bash
flutter pub get
flutter analyze --fatal-infos && flutter test
flutter build apk --debug --target-platform android-arm64
```

<details>
<summary><b>✅ What CI Verifies on Every Commit</b></summary>
<br>

- `flutter analyze --fatal-infos` — Zero warnings, zero info-level lints
- `flutter test` — 1,015 unit, widget, golden, and 5,000-item stress regression tests
- `tool/check_site_presets.sh` · `tool/check_preview_urls.sh` · `tool/check_i18n_coverage.sh` — Architectural invariant guards
- `aapt2 dump xmltree` — Audits the final compiled APK manifest to guarantee `allowBackup="false"` and zero intrusive permissions

</details>

<br>

<div align="center">

<img src="docs/assets/divider.svg" width="100%" alt="">

<br>

<img src="docs/assets/splash_logo.png" width="56" alt="BooruNova Emblem">

<p>
  <strong>BooruNova</strong> · Open-Source under <a href="LICENSE">GNU AGPL-3.0-or-later</a><br>
  <sub>Crafted with care for illustrators, sakuga animators &amp; gallery archivists. If it speeds up your workflow, drop a ⭐!</sub>
</p>

</div>
