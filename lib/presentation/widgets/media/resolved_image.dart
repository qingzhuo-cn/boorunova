// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 列表只给缩略图的图片帖，在观看时才解析原图。
class ResolvedImage extends ConsumerStatefulWidget {
  const ResolvedImage({
    super.key,
    required this.post,
    this.fit = BoxFit.contain,
    this.cacheWidth,
  });

  final PostSummary post;
  final BoxFit fit;
  final int? cacheWidth;

  @override
  ConsumerState<ResolvedImage> createState() => _ResolvedImageState();
}

class _ResolvedImageState extends ConsumerState<ResolvedImage> {
  late Future<String?> _url;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _url = _resolve();
  }

  @override
  void didUpdateWidget(covariant ResolvedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (postKeyOf(oldWidget.post) != postKeyOf(widget.post) ||
        oldWidget.post.postUrl != widget.post.postUrl) {
      _url = _resolve();
    }
  }

  Future<String?> _resolve() async {
    final post = widget.post;
    final repo = ref.read(mediaRepositoryProvider(post.serverId));
    return resolveImageMedia(
      post,
      repo,
      force: _attempt > 0,
      configRevision: ref.read(serverConfigRevisionProvider).value ?? 0,
    );
  }

  void _retry() {
    setState(() {
      _attempt++;
      _url = _resolve();
    });
  }

  Widget _error([Object? error]) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, size: 48),
            const SizedBox(height: 8),
            Text(error == null ? T.actionFailed : T.friendlyError(error),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            TextButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: Text(T.retry),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: _url,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final url = snapshot.data;
          if (snapshot.hasError || url == null || url.isEmpty) {
            return _error(snapshot.error);
          }
          return ExtendedImage.network(
            url,
            key: ValueKey('$url/$_attempt'),
            headers: mediaRequestHeaders(widget.post,
                ref.read(mediaRepositoryProvider(widget.post.serverId)), url),
            fit: widget.fit,
            cache: true,
            cacheWidth: widget.cacheWidth,
            gaplessPlayback: true,
            loadStateChanged: (state) {
              switch (state.extendedImageLoadState) {
                case LoadState.loading:
                  return const Center(child: CircularProgressIndicator());
                case LoadState.failed:
                  return _error();
                case LoadState.completed:
                  return state.completedWidget;
              }
            },
          );
        },
      );
}
