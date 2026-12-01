// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';

/// 统一的磁盘缓存网络图片组件：自动合并 Cloudflare 头与站点防盗链/认证头。
class CachedBooruImage extends StatelessWidget {
  const CachedBooruImage({
    super.key,
    required this.url,
    this.headers,
    this.width,
    this.height,
    this.cacheWidth,
    this.fit = BoxFit.cover,
    this.errorBuilder,
    this.loadingBuilder,
  });

  final String url;
  final Map<String, String>? headers;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final BoxFit fit;
  final WidgetBuilder? errorBuilder;
  final WidgetBuilder? loadingBuilder;

  static Map<String, String>? mergeHeaders(
    String url,
    Map<String, String>? extraHeaders,
  ) {
    final cf = cloudflareHeadersForUrl(url);
    if ((extraHeaders == null || extraHeaders.isEmpty) &&
        (cf == null || cf.isEmpty)) {
      return null;
    }
    return <String, String>{
      ...?extraHeaders,
      ...?cf,
    };
  }

  @override
  Widget build(BuildContext context) {
    final merged = mergeHeaders(url, headers);
    return ExtendedImage.network(
      url,
      headers: merged,
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      fit: fit,
      cache: true,
      gaplessPlayback: true,
      loadStateChanged: (state) {
        switch (state.extendedImageLoadState) {
          case LoadState.loading:
            return loadingBuilder?.call(context);
          case LoadState.completed:
            return state.completedWidget;
          case LoadState.failed:
            return errorBuilder?.call(context) ??
                Container(
                  width: width,
                  height: height,
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Center(
                    child: Icon(Icons.broken_image_outlined, size: 22),
                  ),
                );
        }
      },
    );
  }
}
