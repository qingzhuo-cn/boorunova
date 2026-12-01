// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:dio/dio.dart';

/// 批量推送至 Hydrus Client 的汇总结果。
class HydrusBatchPushResult {
  const HydrusBatchPushResult({
    required this.succeeded,
    required this.failed,
  });

  final int succeeded;
  final int failed;
}

/// 一键推送帖子链接与标签到用户配置的 Hydrus Client 实例（`/add_urls/add_url`）。
class HydrusPushService {
  HydrusPushService._();

  static Future<bool> addUrl({
    required BooruServer server,
    required String url,
    List<String> tags = const [],
    Dio? dio,
  }) async {
    final target = url.trim();
    if (target.isEmpty || server.baseUrl.isEmpty) return false;
    final ownClient = dio == null;
    final client = dio ??
        DioFactory.create(
          baseUrl: server.baseUrl,
          headers: <String, dynamic>{
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            if (server.apiKey != null && server.apiKey!.isNotEmpty)
              'Hydrus-Client-API-Access-Key': server.apiKey!,
          },
        );
    try {
      final payload = <String, dynamic>{
        'url': target,
        'show_destination_page': false,
        if (tags.isNotEmpty)
          'service_names_to_additional_tags': {
            'my tags': tags.take(60).toList(growable: false),
          },
      };
      final resp = await client.post<dynamic>(
        '/add_urls/add_url',
        data: payload,
      );
      final code = resp.statusCode ?? 0;
      return code >= 200 && code < 300;
    } finally {
      if (ownClient) client.close(force: true);
    }
  }

  /// 有界并发批量推送多个帖子至 Hydrus Client，复用同一连接池。
  static Future<HydrusBatchPushResult> addUrls({
    required BooruServer server,
    required List<PostSummary> posts,
    int concurrency = 3,
  }) async {
    if (posts.isEmpty || server.baseUrl.isEmpty) {
      return const HydrusBatchPushResult(succeeded: 0, failed: 0);
    }
    final client = DioFactory.create(
      baseUrl: server.baseUrl,
      headers: <String, dynamic>{
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (server.apiKey != null && server.apiKey!.isNotEmpty)
          'Hydrus-Client-API-Access-Key': server.apiKey!,
      },
    );
    var ok = 0;
    var failed = 0;
    try {
      for (final (start, end)
          in concurrencyBatches(posts.length, concurrency.clamp(1, 5))) {
        await Future.wait([
          for (var i = start; i < end; i++)
            () async {
              final post = posts[i];
              final url = permalinkOf(post).isNotEmpty
                  ? permalinkOf(post)
                  : downloadUrlOf(post);
              try {
                final sent = await addUrl(
                  server: server,
                  url: url,
                  tags: post.tags,
                  dio: client,
                );
                if (sent) {
                  ok++;
                } else {
                  failed++;
                }
              } catch (_) {
                failed++;
              }
            }(),
        ]);
      }
    } finally {
      client.close(force: true);
    }
    return HydrusBatchPushResult(succeeded: ok, failed: failed);
  }
}
