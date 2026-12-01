// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';

enum ReverseSearchEngine {
  saucenao('SauceNAO'),
  traceMoe('Trace.moe'),
  iqdb('IQDB');

  const ReverseSearchEngine(this.label);
  final String label;
}

/// 单条以图搜图命中结果（按相似度降序排列）。
class ReverseSearchMatch {
  const ReverseSearchMatch({
    required this.engine,
    required this.similarity,
    required this.title,
    this.author,
    this.thumbnailUrl,
    this.externalUrls = const [],
    this.sourceInfo,
    this.width,
    this.height,
  });

  final ReverseSearchEngine engine;

  /// 相似度百分比（0.0–100.0）。
  final double similarity;
  final String title;
  final String? author;
  final String? thumbnailUrl;
  final List<String> externalUrls;
  final String? sourceInfo;
  final int? width;
  final int? height;
}

/// 从外部链接解析出的可站内直达的 Booru 帖子目标。
class BooruDeepLinkTarget {
  const BooruDeepLinkTarget({
    required this.inferredType,
    required this.baseUrl,
    required this.postId,
    required this.originalUrl,
    this.matchedServerId,
  });

  final BooruType inferredType;
  final String? matchedServerId;
  final String baseUrl;
  final String postId;
  final String originalUrl;
}
