// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:isolate';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:dio/dio.dart';

final Expando<bool> _disposedBooruRepos = Expando<bool>('disposedBooruRepo');

/// 判断某个仓库实例是否已被 [BaseBooruRepository.dispose] 释放，防止 Provider 复用失效连接池。
bool isRepositoryDisposed(BooruRepository? repo) =>
    repo != null && (_disposedBooruRepos[repo] ?? false);

/// Booru 引擎仓库基类，收敛各引擎的公共样板。
///
/// 提供 [dio] / [serverId] 字段与统一构造，子类通过
/// `super(dio: dio, serverId: serverId)` 初始化。
/// 收藏相关方法默认返回「不支持」占位，支持收藏的引擎按需 override。
abstract class BaseBooruRepository implements BooruRepository {
  const BaseBooruRepository({
    required this.dio,
    required this.serverId,
  });

  /// 网络请求客户端（已由 DioFactory 配置好 baseUrl 与拦截器）。
  final Dio dio;

  @override
  void dispose() {
    _disposedBooruRepos[this] = true;
    dio.close(force: true);
  }

  /// 站点标识，用于跨站点缓存隔离。字段即满足接口 getter，子类无需再 override。
  @override
  final String serverId;

  /// 默认实现：引擎不支持图集时返回空列表。
  ///
  /// pool 可用性实测（2026-08）：danbooru / e621 / moebooru 匿名可访问，已各自实现；
  /// gelbooru / rule34 需 api_key+user_id 认证（匿名 401 / Missing authentication），
  /// safebooru 的 DAPI 不支持 pool 接口，sankaku 需 token —— 故这些引擎保持默认空实现，
  /// 属站点认证限制而非实现遗漏。
  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async =>
      [];

  /// 默认：本引擎不支持按需解析媒体地址（只有视频站与 paheal 系需要）。
  ///
  /// 必须在这里给默认实现：子类用的是 `implements BooruRepository`，
  /// 接口的默认函数体不会被继承，缺一个成员就编译不过。
  @override
  Future<String?> resolveMediaUrl(String postUrl) async => null;

  /// 默认不带额外请求头；需要防盗链头的引擎自行覆盖。
  @override
  Map<String, String> get mediaHeaders => const {};

  /// 本引擎单页上限：站点 API 一次请求最多返回多少条。
  ///
  /// 修复前的故障：各仓库的 hasMore 存在三套口径，其中「满页」判定统一写成
  /// posts.length >= query.limit，却从没声明过「limit 不得超过站点单页上限」
  /// 这个前提。站点收到超过自身上限的 limit 时会**静默截断**（例如请求 200
  /// 只返回 100 条），于是 100 >= 200 为假 —— 明明还有下一页却被判成末页。
  ///
  /// 默认 100 是保守兜底：应用侧实际请求的 limit 最大就是 100
  /// （pool_detail_page 的图集页），未显式声明的引擎行为不受影响；单页上限
  /// 更小的引擎必须覆盖它，否则这里的默认值会把判定带偏。
  int get maxPageSize => 100;

  /// 把请求 limit 夹到本站单页上限。
  ///
  /// 调用方必须把返回值同时用于「发请求」与「算 hasMore」：只夹请求、
  /// 判定仍用原始 limit 的话，截断问题原样保留；只夹判定则会向站点发出
  /// 超出上限的 limit，拿到的条数与判定依据不一致。
  int clampLimit(int limit) {
    if (limit <= 0) return 1;
    return limit > maxPageSize ? maxPageSize : limit;
  }

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async => [];

  /// 拼接搜索标签：把用户输入标签与评级过滤合并为站点查询串。
  ///
  /// [ratingMap] 为引擎特定的评级映射，例如 danbooru 用 `rating:s`，
  /// 多数引擎用 `rating:safe`。不评级过滤时传 null。
  String buildTagsQuery(BooruQuery query, Map<String, String>? ratingMap) {
    return <String>[
      if (query.tags.isNotEmpty) query.tags,
      if (query.rating != null && ratingMap != null)
        ratingMap[query.rating!] ?? 'rating:${query.rating}',
    ].join(' ');
  }

  /// gelbooru 系的认证方式是 **query 参数**（`api_key` + `user_id`），
  /// 不是 HTTP Basic。凭据由 registry 放进 `dio.options.extra`。
  ///
  /// 此前凭据只被拼成 Basic 头，而 gelbooru / rule34 / safebooru 要的是
  /// 这两个参数——用户填了 API Key 也永远 401（本文件注释早已说明这一点）。
  Map<String, dynamic> get authQueryParams {
    final extra = dio.options.extra;
    final login = extra['authLogin'];
    final apiKey = extra['authApiKey'];
    return <String, dynamic>{
      if (apiKey is String && apiKey.isNotEmpty) 'api_key': apiKey,
      if (login is String && login.isNotEmpty) 'user_id': login,
    };
  }

  /// 是否已配置认证凭据（API Key 或 Authorization 请求头）。
  bool get hasAuthCredentials {
    final extra = dio.options.extra;
    final apiKey = extra['authApiKey'];
    if (apiKey is String && apiKey.trim().isNotEmpty) return true;
    final auth = dio.options.headers['Authorization'] ??
        dio.options.headers['authorization'];
    return auth is String && auth.trim().isNotEmpty;
  }

  /// 多数引擎通用的评级映射：safe / questionable / explicit。
  static const Map<String, String> ratingMapLong = {
    's': 'rating:safe',
    'q': 'rating:questionable',
    'e': 'rating:explicit',
  };
}

/// 评级归一：把各站原始取值统一成 UI 唯一认识的短码 `s` / `q` / `e`。
///
/// 各站口径并不一致：safebooru 实测返回短码 `s`，gelbooru 可能返回
/// `general` / `sensitive` 这样的长名，danbooru 用 `g` 表示 general。
/// 不归一就会出现详情页显示 "SENSITIVE"、徽章因为不认这个值而变灰、
/// 同一张图在首页与收藏页颜色不同。
///
/// 未知值落到 `q`（可疑）而不是 `e`：把不确定当限制级会误伤安全筛选，
/// 也会让头图的 [isSafeRating] 直接否掉一条本来可用的候选。
String normalizeRating(String? raw) {
  switch ((raw ?? '').trim().toLowerCase()) {
    case 's':
    case 'safe':
    case 'general':
    case 'g':
      return 's';
    case 'q':
    case 'questionable':
      return 'q';
    case 'e':
    case 'explicit':
      return 'e';
    default:
      return 'q';
  }
}

/// 四档评级归一：danbooru / e621 自 2024 年起把评级拆成四档
/// `g`(general) / `s`(sensitive) / `q`(questionable) / `e`(explicit)。
///
/// 关键语义变更：**`s` 从 safe 变成了 sensitive（擦边）**。直接丢给
/// [normalizeRating] 会把擦边内容归进 UI 的 `s` —— 绿徽章 + 通过头图的
/// isSafeRating 安全口径，而真正安全的 `g` 反而落到「未知」灰徽章。
/// 因此这里把 `s`/`sensitive` 并入三档 UI 的 `q`（可疑），`g` 交给
/// [normalizeRating] 映射为 `s`（安全）。
String normalizeRatingFourTier(String? raw) {
  final value = (raw ?? '').trim().toLowerCase();
  if (value == 's' || value == 'sensitive') return 'q';
  return normalizeRating(value);
}

/// 四档世界的查询侧映射：UI 的「安全」必须查 `rating:g`（真安全档），
/// 而不是 `rating:s`（那是 sensitive，会拉到擦边内容或 0 结果）。
const Map<String, String> ratingMapFourTier = {
  's': 'rating:g',
  'q': 'rating:q',
  'e': 'rating:e',
};

/// 判断搜索串中是否包含显式排序元标签（如 `order:score` / `order:random`）。
///
/// Danbooru / e621 的 `page=b<lastId>` 游标分页要求结果严格按 ID 降序排列；
/// 若用户指定了非默认排序，使用 ID 游标会导致结果错乱，必须退回数字页码。
bool hasExplicitSortOrder(String tags) =>
    RegExp(r'(?:^|\s)-?order:', caseSensitive: false).hasMatch(tags);

/// 将通用 `order:*` 排序元标签转译为 Gelbooru / Safebooru / Rule34 DAPI 支持的 `sort:*` 语法。
/// 此前原样发送 `order:score` / `order:random` 会返回 0 条，导致探索页三个 Tab 全部退回默认列表。
String translateDapiOrderTags(String rawTags) {
  final trimmed = rawTags.trim();
  if (trimmed.isEmpty || !trimmed.toLowerCase().contains('order:')) {
    return trimmed;
  }
  final out = <String>[];
  for (final token in trimmed.split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    final lower = token.toLowerCase();
    switch (lower) {
      case 'order:score':
        out.add('sort:score:desc');
      case 'order:score_asc':
        out.add('sort:score:asc');
      case 'order:id_desc':
      case 'order:id':
      case 'order:date':
        out.add('sort:id:desc');
      case 'order:id_asc':
        out.add('sort:id:asc');
      case 'order:random':
        out.add('sort:random');
      default:
        out.add(token);
    }
  }
  return out.join(' ');
}

/// 大段 HTML / XML 响应卸载到后台 Isolate 解析，避免主线程滚动掉帧；
/// 小响应直接同步解析，省去 Isolate 启动开销。
///
/// 若调用方闭包在 Release AOT 下意外捕获了不可跨 Isolate 传递的实例引用
/// （如 `this` / `Dio` / `CancelToken`），自动静默退回当前 Isolate 同步解析，
/// 避免抛出 `ArgumentError` 被误报为「请求失败，请稍后重试」。
Future<T> runHeavyParse<T>(
  String payload,
  T Function() parse, {
  int threshold = 32768,
}) async {
  if (payload.length < threshold) {
    return parse();
  }
  try {
    return await Isolate.run(parse);
  } on ArgumentError {
    return parse();
  }
}

/// 零闭包捕获的后台解析入口：只向 [Isolate.run] 传递纯值参数 [arg] 与静态/顶层函数 [parse]，
/// 彻底杜绝 Dart AOT 下实例方法上下文捕获 `Dio`/`CancelToken` 导致跨 Isolate 失败。
Future<T> runHeavyParseWith<A, T>(
  String payload,
  A arg,
  T Function(A arg) parse, {
  int threshold = 32768,
}) async {
  if (payload.length < threshold) {
    return parse(arg);
  }
  try {
    return await Isolate.run(() => parse(arg));
  } on ArgumentError {
    return parse(arg);
  }
}

/// 把解析层 [BooruPost] 转为 UI 层 [PostSummary]。
/// 原先 8 个引擎各有一份逐字节相同的私有扩展，现收敛为一份。
extension BooruPostToSummary on BooruPost {
  PostSummary toSummary(String serverId) => PostSummary(
        id: id,
        serverId: serverId,
        thumbnailUrl: thumbnailUrl,
        sampleUrl: sampleUrl,
        originalUrl: originalUrl,
        tags: tags,
        tagGeneral: tagGeneral,
        tagArtist: tagArtist,
        tagCharacter: tagCharacter,
        tagCopyright: tagCopyright,
        tagMeta: tagMeta,
        aspectRatio: aspectRatio,
        width: width,
        height: height,
        rating: rating,
        score: score,
        source: source,
        postUrl: postUrl,
        title: title,
        duration: duration,
        isVideo: isVideo,
        parentId: parentId,
        hasChildren: hasChildren,
        md5: md5,
        fileExt: fileExt,
      );
}
