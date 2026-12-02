// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/boorus/anime_pictures/anime_pictures.dart';
import 'package:boorunova/boorus/anime_pictures/anime_pictures_repository.dart';
import 'package:boorunova/boorus/custom_json/custom_json.dart';
import 'package:boorunova/boorus/custom_json/custom_json_repository.dart';
import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/danbooru/danbooru.dart';
import 'package:boorunova/boorus/danbooru/danbooru_repository.dart';
import 'package:boorunova/boorus/e621/e621.dart';
import 'package:boorunova/boorus/e621/e621_repository.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_engine.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';
import 'package:boorunova/boorus/eshuushuu/eshuushuu.dart';
import 'package:boorunova/boorus/eshuushuu/eshuushuu_repository.dart';
import 'package:boorunova/boorus/gelbooru_v2/gelbooru_v2.dart';
import 'package:boorunova/boorus/gelbooru_v2/gelbooru_v2_repository.dart';
import 'package:boorunova/boorus/hydrus/hydrus.dart';
import 'package:boorunova/boorus/hydrus/hydrus_repository.dart';
import 'package:boorunova/boorus/kvs/kvs.dart';
import 'package:boorunova/boorus/kvs/kvs_repository.dart';
import 'package:boorunova/boorus/moebooru/moebooru.dart';
import 'package:boorunova/boorus/moebooru/moebooru_repository.dart';
import 'package:boorunova/boorus/philomena/philomena.dart';
import 'package:boorunova/boorus/philomena/philomena_repository.dart';
import 'package:boorunova/boorus/rule34/rule34.dart';
import 'package:boorunova/boorus/rule34/rule34_repository.dart';
import 'package:boorunova/boorus/safebooru/safebooru.dart';
import 'package:boorunova/boorus/safebooru/safebooru_repository.dart';
import 'package:boorunova/boorus/sankaku/sankaku.dart';
import 'package:boorunova/boorus/sankaku/sankaku_repository.dart';
import 'package:boorunova/boorus/shimmie2/shimmie2.dart';
import 'package:boorunova/boorus/shimmie2/shimmie2_repository.dart';
import 'package:boorunova/boorus/szurubooru/szurubooru.dart';
import 'package:boorunova/boorus/szurubooru/szurubooru_repository.dart';
import 'package:boorunova/boorus/zerochan/zerochan.dart';
import 'package:boorunova/boorus/zerochan/zerochan_repository.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final booruRegistryProvider = Provider<BooruRegistry>((ref) {
  final registry = BooruRegistry();
  _registerDefaults(registry);
  // DoH 解析器同样全局一份：配置从设置里现读，改开关不需要重建。
  DioFactory.sharedDohResolver ??= DohResolver();
  return registry;
});

/// 当前活动站点的引擎能力。
///
/// 由 `home_page` 在切站/启动时写入：站点类型在那边才知道（`BooruRepository`
/// 本身不认识能力声明）。UI（搜索页的评级选项、安全模式闸门）读它来决定
/// 「这个入口对当前站点有没有意义」。默认值是最宽松的一组，避免启动早期把
/// 入口误藏起来。
final activeCapabilitiesProvider =
    StateProvider<BooruCapabilities>((ref) => const BooruCapabilities());

void _registerDefaults(BooruRegistry registry) {
  registry.register(BooruType.danbooru, () => BooruEngine(
        booru: const Danbooru(),
        repositoryFactory: (dio, {serverId}) =>
            DanbooruRepository(dio: dio, serverId: serverId ?? 'danbooru'),
      ));

  registry.register(BooruType.gelbooruV2, () => BooruEngine(
        booru: const GelbooruV2(),
        repositoryFactory: (dio, {serverId}) => GelbooruV2Repository(
            dio: dio, serverId: serverId ?? 'gelbooru_v2'),
      ));

  registry.register(BooruType.moebooru, () => BooruEngine(
        booru: const Moebooru(),
        repositoryFactory: (dio, {serverId}) =>
            MoebooruRepository(dio: dio, serverId: serverId ?? 'moebooru'),
      ));

  registry.register(BooruType.e621, () => BooruEngine(
        booru: const E621(),
        repositoryFactory: (dio, {serverId}) =>
            E621Repository(dio: dio, serverId: serverId ?? 'e621'),
      ));

  registry.register(BooruType.sankaku, () => BooruEngine(
        booru: const Sankaku(),
        repositoryFactory: (dio, {serverId}) =>
            SankakuRepository(dio: dio, serverId: serverId ?? 'sankaku'),
      ));

  registry.register(BooruType.zerochan, () => BooruEngine(
        booru: const Zerochan(),
        repositoryFactory: (dio, {serverId}) =>
            ZerochanRepository(dio: dio, serverId: serverId ?? 'zerochan'),
      ));

  registry.register(BooruType.rule34, () => BooruEngine(
        booru: const Rule34(),
        repositoryFactory: (dio, {serverId}) =>
            Rule34Repository(dio: dio, serverId: serverId ?? 'rule34'),
      ));

  registry.register(BooruType.safebooru, () => BooruEngine(
        booru: const Safebooru(),
        repositoryFactory: (dio, {serverId}) =>
            SafebooruRepository(dio: dio, serverId: serverId ?? 'safebooru'),
      ));

  // rule34 家族：paheal 系（Shimmie2）与视频站（KVS）
  registry.register(BooruType.shimmie2, () => BooruEngine(
        booru: const Shimmie2(),
        repositoryFactory: (dio, {serverId}) =>
            Shimmie2Repository(dio: dio, serverId: serverId ?? 'shimmie2'),
      ));

  registry.register(BooruType.kvs, () => BooruEngine(
        booru: const KvsTube(),
        repositoryFactory: (dio, {serverId}) =>
            KvsRepository(dio: dio, serverId: serverId ?? 'kvs'),
      ));

  registry.register(BooruType.philomena, () => BooruEngine(
        booru: const Philomena(),
        repositoryFactory: (dio, {serverId}) =>
            PhilomenaRepository(dio: dio, serverId: serverId ?? 'philomena'),
      ));

  registry.register(BooruType.animePictures, () => BooruEngine(
        booru: const AnimePictures(),
        repositoryFactory: (dio, {serverId}) => AnimePicturesRepository(
            dio: dio, serverId: serverId ?? 'anime_pictures'),
      ));

  registry.register(BooruType.szurubooru, () => BooruEngine(
        booru: const Szurubooru(),
        repositoryFactory: (dio, {serverId}) =>
            SzurubooruRepository(dio: dio, serverId: serverId ?? 'szurubooru'),
      ));

  registry.register(BooruType.eshuushuu, () => BooruEngine(
        booru: const Eshuushuu(),
        repositoryFactory: (dio, {serverId}) =>
            EshuushuuRepository(dio: dio, serverId: serverId ?? 'eshuushuu'),
      ));

  registry.register(BooruType.hydrus, () => BooruEngine(
        booru: const Hydrus(),
        repositoryFactory: (dio, {serverId}) =>
            HydrusRepository(dio: dio, serverId: serverId ?? 'hydrus'),
      ));

  registry.register(BooruType.customJson, () => BooruEngine(
        booru: const CustomJsonBooru(),
        repositoryFactory: (dio, {serverId}) =>
            CustomJsonRepository(dio: dio, serverId: serverId ?? 'custom_json'),
      ));
}

/// 计算单台服务器的有效引擎能力：对于声明式 `custom_json` 站点，按其 [CustomSiteSpec]
/// 是否声明 `ratingMap` 动态放行评级过滤与安全模式。
BooruCapabilities effectiveCapabilitiesFor(
  BooruServer server,
  BooruRegistry registry,
) {
  final base = registry.get(server.type)?.booru.capabilities ??
      const BooruCapabilities(ratingFilter: false);
  if (server.type == BooruType.customJson &&
      (server.customSpec?.supportsRatingFilter ?? false)) {
    return BooruCapabilities(
      pools: base.pools,
      auth: base.auth,
      ratingFilter: true,
      videoFirst: base.videoFirst,
    );
  }
  return base;
}

class BooruRegistry {
  final Map<BooruType, BooruEngine Function()> _factories = {};
  final Map<BooruType, BooruEngine> _singletons = {};

  void register(BooruType type, BooruEngine Function() factory) {
    _factories[type] = factory;
  }

  BooruEngine? get(BooruType type) {
    if (!_factories.containsKey(type)) return null;
    if (!_singletons.containsKey(type)) {
      _singletons[type] = _factories[type]!();
    }
    return _singletons[type];
  }

  static const _probePaths = <BooruType, String>{
    BooruType.danbooru: '/posts.json?limit=1',
    BooruType.moebooru: '/post.json?limit=1',
    BooruType.e621: '/posts.json?limit=1',
    BooruType.sankaku: '/post/index.json?limit=1',
    BooruType.zerochan: '/?json=1',
    BooruType.rule34: '/index.php?page=dapi&s=post&q=index&json=1&limit=1',
    // GelbooruV2Repository 实际请求并解析 XML（不带 json=1），探测口径与解析器严格对齐
    BooruType.gelbooruV2: '/index.php?page=dapi&s=post&q=index&limit=1',
    BooruType.safebooru: '/index.php?page=dapi&s=post&q=index&json=1&limit=1',
    // paheal 系：图库首页（老分支没有 JSON 接口，用列表页探活）
    BooruType.shimmie2: '/post/list/1',
    // 视频站（KVS）：最新更新页
    BooruType.kvs: '/latest-updates/1/',
    // Philomena（Derpibooru / Furbooru 等）
    BooruType.philomena: '/api/v1/json/search/images?q=*&per_page=1',
    // Anime-Pictures v3 API
    BooruType.animePictures: '/api/v3/posts?page=0&posts_per_page=1',
    // 自建 Szurubooru REST API
    BooruType.szurubooru: '/api/posts?limit=1',
    // E-Shuushuu HTML 首页
    BooruType.eshuushuu: '/',
    // Hydrus Client API
    BooruType.hydrus: '/api_version',
  };

  /// 自动探测顺序：排除已失效的旧版 sankaku 路径，避免误命中/报错。
  static const List<BooruType> _autoProbeOrder = <BooruType>[
    BooruType.danbooru,
    BooruType.moebooru,
    BooruType.e621,
    BooruType.zerochan,
    BooruType.gelbooruV2,
    BooruType.rule34,
    BooruType.safebooru,
    BooruType.shimmie2,
    BooruType.kvs,
    BooruType.philomena,
    BooruType.animePictures,
    BooruType.szurubooru,
    BooruType.eshuushuu,
    BooruType.hydrus,
  ];

  /// 探测时的响应体特征校验：**每个类型要求全部标记都出现**。
  static const _probeSignatures = <BooruType, List<String>>{
    BooruType.danbooru: ['"tag_string"', '"preview_file_url"'],
    BooruType.moebooru: ['"preview_url"', '"sample_url"'],
    BooruType.e621: ['"posts"'],
    BooruType.sankaku: ['"file_url"', '"sample_url"', '"preview_url"'],
    BooruType.zerochan: ['"items"'],
    BooruType.gelbooruV2: ['<post', 'file_url='],
    BooruType.rule34: ['"preview_url"', '"file_url"'],
    BooruType.safebooru: ['"preview_url"', '"file_url"'],
    BooruType.shimmie2: ['/post/view/'],
    BooruType.kvs: ['/videos/'],
    BooruType.philomena: ['"images"', '"representations"'],
    BooruType.animePictures: ['"posts"', '"big_preview"'],
    BooruType.szurubooru: ['"results"', '"contentUrl"'],
    BooruType.eshuushuu: ['image_thread', '/images/thumbs/'],
    BooruType.hydrus: ['"hydrus_version"'],
  };

  /// 从任意帖子链接、视频链接或纯域名中提纯出根站点 `scheme://host[:port]`。
  static String normalizeRootBaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    final withScheme =
        trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.isEmpty) {
      return trimmed.endsWith('/')
          ? trimmed.substring(0, trimmed.length - 1)
          : trimmed;
    }
    final scheme = uri.scheme.isEmpty ? 'https' : uri.scheme.toLowerCase();
    final hasCustomPort = uri.hasPort &&
        !((scheme == 'https' && uri.port == 443) ||
            (scheme == 'http' && uri.port == 80));
    return hasCustomPort
        ? '$scheme://${uri.host}:${uri.port}'
        : '$scheme://${uri.host}';
  }

  /// 判断响应是否为 DAPI 站点的「匿名缺少 API Key / User ID」认证提示（常返回 HTTP 200 或 401）。
  static bool isDapiAuthRequiredResponse(
    int statusCode,
    String body,
    BooruType type,
  ) {
    if (type != BooruType.gelbooruV2 &&
        type != BooruType.rule34 &&
        type != BooruType.safebooru) {
      return false;
    }
    if (statusCode != 200 && statusCode != 401 && statusCode != 403) {
      return false;
    }
    final lower = body.toLowerCase();
    if (lower.contains('missing authentication')) return true;
    return lower.contains('authentication failed') &&
        (lower.contains('api-key') ||
            lower.contains('api_key') ||
            lower.contains('user-id') ||
            lower.contains('user_id'));
  }

  Future<BooruType?> probe(String baseUrl, {BooruType? singleType}) async {
    final outcome = await probeDetailed(baseUrl, singleType: singleType);
    return outcome?.type;
  }

  /// 详细探测：支持输入任意帖子链接自动提纯根域名，并返回是否需要配置 DAPI API Key。
  Future<SiteProbeOutcome?> probeDetailed(
    String rawUrl, {
    BooruType? singleType,
  }) async {
    final url = normalizeRootBaseUrl(rawUrl);
    if (url.isEmpty) return null;

    if (singleType == null) {
      final byDomain = scanner(url);
      if (byDomain != null) {
        return SiteProbeOutcome(
          type: byDomain,
          normalizedBaseUrl: url,
        );
      }
    }

    final types = singleType != null ? [singleType] : _autoProbeOrder;

    final dio = DioFactory.createProbe();
    try {
      final pending = [for (final type in types) _probeSingle(dio, url, type)];
      for (var i = 0; i < types.length; i++) {
        final hit = await pending[i];
        if (hit != null) return hit;
      }
      return null;
    } finally {
      dio.close(force: true);
    }
  }

  Future<SiteProbeOutcome?> _probeSingle(
    Dio dio,
    String url,
    BooruType type,
  ) async {
    final path = _probePaths[type];
    if (path == null) return null;
    try {
      final defaultHeaders = get(type)?.booru.defaultHeaders;
      final response = await dio.get(
        '$url$path',
        options: Options(
          responseType: ResponseType.plain,
          // 允许收到 401/403 正文以便识别 DAPI Missing authentication
          validateStatus: (status) => status != null && status < 500,
          headers: defaultHeaders != null && defaultHeaders.isNotEmpty
              ? defaultHeaders
              : null,
        ),
      );
      final status = response.statusCode ?? 0;
      final body = response.data?.toString() ?? '';
      if (!matchesProbeResponse(status, body, type)) return null;
      return SiteProbeOutcome(
        type: type,
        normalizedBaseUrl: url,
        requiresApiKey: isDapiAuthRequiredResponse(status, body, type),
      );
    } catch (_) {
      return null;
    }
  }

  /// 纯函数：状态码 + 响应体特征 → 是否算命中。
  static bool matchesProbeResponse(int statusCode, String body, BooruType type) {
    if (isDapiAuthRequiredResponse(statusCode, body, type)) return true;
    if (statusCode != 200) return false;
    final markers = _probeSignatures[type];
    if (markers == null) return true;
    if (markers.every(body.contains)) return true;
    // gelbooruV2 兼容 JSON DAPI 响应形态
    if (type == BooruType.gelbooruV2 &&
        body.contains('"preview_url"') &&
        body.contains('"file_url"')) {
      return true;
    }
    return false;
  }

  BooruType? scanner(String url) {
    final host = _hostOf(url);
    if (host.isEmpty) return null;
    // 域名表来自 site_presets（出厂预置的唯一数据面），未命中再走协议探测。
    for (final entry in kPresetDomains.entries) {
      final domain = entry.value;
      // 按 host 的边界匹配（精确域名或其子域），不用 contains：
      // `zerochan.net.evil.com` 含 "zerochan.net"，contains 会把它当成
      // zerochan，等于把域名判定交给攻击者。
      if (host == domain || host.endsWith('.$domain')) return entry.key;
    }
    return null;
  }

  /// 从用户输入里取 host：允许没写 scheme（BYO-Server 下用户手填 URL 是
  /// 常态），并丢掉端口与路径。
  static String _hostOf(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    final withScheme =
        trimmed.contains('://') ? trimmed : 'https://$trimmed';
    return (Uri.tryParse(withScheme)?.host ?? '').toLowerCase();
  }

  bool isRegistered(BooruType type) => _factories.containsKey(type);

  List<BooruType> get registeredTypes => _factories.keys.toList();

  Dio createDio(
    BooruType type, {
    String? baseUrl,
    String? serverId,
    String? login,
    String? apiKey,
    CustomSiteSpec? customSpec,
    List<String> mirrorUrls = const <String>[],
    ServerPreferences preferences = const ServerPreferences(),
  }) {
    final engine = get(type);
    if (engine == null) throw Exception('Engine not registered: $type');

    // 兜底域名来自 site_presets；空地址直接报错，避免拼出相对路径。
    final resolvedBaseUrl = baseUrl ?? engine.booru.baseUrl;
    if (resolvedBaseUrl.isEmpty) {
      throw StateError(
          '缺少 baseUrl：请在服务器配置中提供站点地址');
    }

    final headers = Map<String, dynamic>.from(engine.booru.defaultHeaders);
    // 单站智能分流 UA（无引擎硬编码自定义 UA 时生效；显式 custom/browser/app 优先级更高）
    final explicitUaMode = preferences.uaMode;
    if (explicitUaMode != null || !headers.containsKey('User-Agent')) {
      headers['User-Agent'] =
          DioFactory.resolveUserAgentForEngine(type, preferences);
    }
    if (DioFactory.shouldAttachSameOriginReferer(type, preferences) &&
        !headers.containsKey('Referer')) {
      headers['Referer'] = '$resolvedBaseUrl/';
    }
    if (preferences.customHeaders.isNotEmpty) {
      headers.addAll(sanitizeCustomHeaders(preferences.customHeaders));
    }
    if (customSpec != null && customSpec.headers.isNotEmpty) {
      headers.addAll(sanitizeCustomHeaders(customSpec.headers));
    }

    if (type == BooruType.hydrus) {
      if (apiKey != null && apiKey.isNotEmpty) {
        headers['Hydrus-Client-API-Access-Key'] = apiKey;
      }
    } else if (type == BooruType.customJson) {
      if (customSpec != null &&
          customSpec.authHeaderName.isNotEmpty &&
          apiKey != null &&
          apiKey.isNotEmpty) {
        headers[customSpec.authHeaderName] =
            '${customSpec.authHeaderPrefix}$apiKey';
      } else if (login != null &&
          login.isNotEmpty &&
          apiKey != null &&
          apiKey.isNotEmpty) {
        final encoded = base64Encode(utf8.encode('$login:$apiKey'));
        headers['Authorization'] = 'Basic $encoded';
      }
    } else if (login != null && apiKey != null) {
      final encoded = base64Encode(utf8.encode('$login:$apiKey'));
      headers['Authorization'] =
          type == BooruType.szurubooru ? 'Token $encoded' : 'Basic $encoded';
    }

    final dio = DioFactory.create(
      baseUrl: resolvedBaseUrl,
      headers: headers,
      proxyOverride: DioFactory.resolveProxyOverride(preferences),
    );
    // 凭据的注入方式因站而异：danbooru / e621 认 HTTP Basic（上面已写成头），
    // gelbooru / rule34 / safebooru 认 query 参数 api_key + user_id。
    // 把凭据放进 options.extra，由引擎按自己的方式取用——此前只发 Basic，
    // 那三个站即使用户填了凭据也永远 401。
    dio.options.extra = <String, dynamic>{
      if (login != null && login.isNotEmpty) 'authLogin': login,
      if (apiKey != null && apiKey.isNotEmpty) 'authApiKey': apiKey,
      if (customSpec != null) 'customSiteSpec': customSpec,
      if (mirrorUrls.isNotEmpty) ...{
        'mirrorUrls': mirrorUrls,
        'mirrorPrimaryBaseUrl': resolvedBaseUrl,
        if (serverId != null && serverId.isNotEmpty) 'mirrorServerId': serverId,
      },
    };
    return dio;
  }

  BooruRepository createRepository(
    BooruType type, {
    String? baseUrl,
    String? serverId,
    String? login,
    String? apiKey,
    CustomSiteSpec? customSpec,
    List<String> mirrorUrls = const <String>[],
    ServerPreferences preferences = const ServerPreferences(),
  }) {
    final engine = get(type);
    if (engine == null) throw Exception('Engine not registered: $type');
    final dio = createDio(
      type,
      baseUrl: baseUrl,
      serverId: serverId,
      login: login,
      apiKey: apiKey,
      customSpec: customSpec,
      mirrorUrls: mirrorUrls,
      preferences: preferences,
    );
    return engine.repositoryFactory(dio, serverId: serverId);
  }
}

/// 站点协议探测结果（含提纯后的根域名与 DAPI 匿名密钥要求标记）。
class SiteProbeOutcome {
  const SiteProbeOutcome({
    required this.type,
    required this.normalizedBaseUrl,
    this.requiresApiKey = false,
  });

  final BooruType type;
  final String normalizedBaseUrl;
  final bool requiresApiKey;
}
