// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';

/// 模板的视觉样式令牌。
///
/// 引擎层不认识 IconData / MaterialColor（那是表示层的事），所以这里只给一个
/// 不透明令牌，由 booru_site_template.dart 映射成图标与配色。
/// 这样「预置数据只有一处」与「引擎层不依赖 Flutter」两个约束同时成立。
enum PresetStyle {
  photoLibrary,
  image,
  shield,
  autoAwesome,
  pets,
  lensBlur,
  filterVintage,
  warningAmber,
  gridView,
  photoCameraBack,
  collectionsBookmark,
  link,
  photoLibraryOutlined,
  playCircleOutline,
  palette,
  collections,
}

/// 站点在中国大陆常见网络环境下的连通性提示分级（仅做客观网络层说明）。
enum SiteNetworkAccessibility {
  /// 常规直连或借助内置 DoH 有望访问（视地区运营商而定）。
  dohPossible,

  /// 存在海外连接阻断或严格限制，单开内置 DoH 无法直连，需自备网络环境或代理。
  proxyRequired,
}

/// 一条站点预置（模板）。
class SitePreset {
  const SitePreset({
    required this.type,
    required this.name,
    required this.baseUrl,
    required this.style,
    this.description,
    this.accessibility = SiteNetworkAccessibility.dohPossible,
  });

  final BooruType type;
  final String name;
  final String baseUrl;
  final PresetStyle style;
  final String? description;
  final SiteNetworkAccessibility accessibility;
}

// ---------------------------------------------------------------------------
// 引擎默认兜底域名（仅采用全年龄公开示例站或 RFC 2606 保留占位域名）
// ---------------------------------------------------------------------------

const String kDanbooruBaseUrl = 'https://safebooru.donmai.us';
const String kGelbooruV2BaseUrl = 'https://safebooru.org';
const String kMoebooruBaseUrl = 'https://konachan.net';
const String kE621BaseUrl = 'https://e926.net';
const String kSankakuBaseUrl = 'https://sankaku.example.org';
const String kZerochanBaseUrl = 'https://www.zerochan.net';
const String kRule34BaseUrl = 'https://dapi-json.example.org';
const String kSafebooruBaseUrl = 'https://safebooru.org';
const String kShimmie2BaseUrl = 'https://shimmie.example.org';
const String kKvsBaseUrl = 'https://kvs-stream.example.org';
const String kPhilomenaBaseUrl = 'https://derpibooru.org';
const String kAnimePicturesBaseUrl = 'https://anime-pictures.net';
const String kEshuushuuBaseUrl = 'https://e-shuushuu.net';

/// DAPI JSON 家族的网页地址占位常量（实际使用时以站点配置中的 baseUrl 为准）。
const String kRule34SiteUrl = 'https://dapi-web.example.org';

// ---------------------------------------------------------------------------
// 探测：全年龄公开示例域名捷径表（其余自定义站点自动走协议特征并发探测）
// ---------------------------------------------------------------------------

/// 域名 → 类型。命中就不发请求；未命中的任意自定义域名自动走 `BooruRegistry.probe` 响应特征识别。
const Map<BooruType, String> kPresetDomains = <BooruType, String>{
  BooruType.safebooru: 'safebooru.org',
  BooruType.danbooru: 'donmai.us',
  BooruType.moebooru: 'konachan.net',
  BooruType.e621: 'e926.net',
  BooruType.zerochan: 'zerochan.net',
  BooruType.philomena: 'derpibooru.org',
  BooruType.animePictures: 'anime-pictures.net',
  BooruType.eshuushuu: 'e-shuushuu.net',
};

// ---------------------------------------------------------------------------
// 出厂纯净全年龄示例站点模板（用户可通过 URL 探测或外部源配置包导入更多兼容站点）
// ---------------------------------------------------------------------------

/// 出厂内置的 8 个全年龄公开插画与动画原画参考站点。
const List<SitePreset> kSitePresets = <SitePreset>[
  SitePreset(
    type: BooruType.safebooru,
    name: 'Safebooru',
    baseUrl: 'https://safebooru.org',
    style: PresetStyle.shield,
    description: 'safebooru.org · 全年龄插画',
    accessibility: SiteNetworkAccessibility.dohPossible,
  ),
  SitePreset(
    type: BooruType.danbooru,
    name: 'Danbooru Safe',
    baseUrl: 'https://safebooru.donmai.us',
    style: PresetStyle.photoLibrary,
    description: 'safebooru.donmai.us · 全年龄插画',
    accessibility: SiteNetworkAccessibility.proxyRequired,
  ),
  SitePreset(
    type: BooruType.moebooru,
    name: 'Sakugabooru',
    baseUrl: 'https://sakugabooru.com',
    style: PresetStyle.playCircleOutline,
    description: 'sakugabooru.com · 动画原画作画片段',
    accessibility: SiteNetworkAccessibility.dohPossible,
  ),
  SitePreset(
    type: BooruType.moebooru,
    name: 'Konachan.net',
    baseUrl: 'https://konachan.net',
    style: PresetStyle.autoAwesome,
    description: 'konachan.net · 全年龄高清壁纸',
    accessibility: SiteNetworkAccessibility.dohPossible,
  ),
  SitePreset(
    type: BooruType.zerochan,
    name: 'Zerochan',
    baseUrl: 'https://www.zerochan.net',
    style: PresetStyle.filterVintage,
    description: 'zerochan.net · 唯美插画参考',
    accessibility: SiteNetworkAccessibility.proxyRequired,
  ),
  SitePreset(
    type: BooruType.eshuushuu,
    name: 'E-Shuushuu',
    baseUrl: 'https://e-shuushuu.net',
    style: PresetStyle.collections,
    description: 'e-shuushuu.net · 全年龄画廊',
    accessibility: SiteNetworkAccessibility.dohPossible,
  ),
  SitePreset(
    type: BooruType.e621,
    name: 'e926',
    baseUrl: 'https://e926.net',
    style: PresetStyle.pets,
    description: 'e926.net · 全年龄动物/幻想艺术',
    accessibility: SiteNetworkAccessibility.proxyRequired,
  ),
  SitePreset(
    type: BooruType.philomena,
    name: 'Derpibooru',
    baseUrl: 'https://derpibooru.org',
    style: PresetStyle.palette,
    description: 'derpibooru.org · Philomena 画廊',
    accessibility: SiteNetworkAccessibility.proxyRequired,
  ),
];

/// 尚未实现引擎的站点模板。
const List<SitePreset> kPlannedSitePresets = <SitePreset>[];

/// 引导页默认勾选的站点（按 baseUrl 模板粒度）。
const Set<String> kPresetOnboardingSelection = <String>{kSafebooruBaseUrl};

/// 对有明确官方限速声明的公开主机设置的礼貌最小请求间隔（单一数据面）。
const Map<String, Duration> kDefaultHostRateIntervals = <String, Duration>{
  'e926.net': Duration(milliseconds: 550),
  'e621.net': Duration(milliseconds: 550),
};
