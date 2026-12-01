// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// 从帖子摘要构造下载命名模板与侧车导出上下文。
DownloadTemplateContext downloadTemplateContextFor(
  PostSummary post, {
  String siteName = '',
}) =>
    DownloadTemplateContext(
      site: siteName.isNotEmpty ? siteName : post.serverId,
      postId: post.id,
      artist: post.tagArtist.isNotEmpty ? post.tagArtist.first : '',
      character: post.tagCharacter.isNotEmpty ? post.tagCharacter.first : '',
      copyright: post.tagCopyright.isNotEmpty ? post.tagCopyright.first : '',
      rating: post.rating,
      score: post.score,
      width: post.width,
      height: post.height,
      source: post.source,
      postUrl: post.postUrl,
      tags: post.tags,
      tagArtist: post.tagArtist,
      tagCharacter: post.tagCharacter,
      tagCopyright: post.tagCopyright,
      tagGeneral: post.tagGeneral,
      tagMeta: post.tagMeta,
    );

/// 构造常见以图搜图引擎的目标地址。
Map<String, Uri> reverseSearchUrls(String imageUrl) {
  final encoded = Uri.encodeComponent(imageUrl);
  return <String, Uri>{
    'SauceNAO': Uri.parse('https://saucenao.com/search.php?url=$encoded'),
    'ASCII2D': Uri.parse('https://ascii2d.net/search/url/$encoded'),
    'IQDB': Uri.parse('https://iqdb.org/?url=$encoded'),
  };
}

/// 弹出以图搜图引擎选择单，在外部浏览器中打开。
Future<void> showReverseImageSearchSheet(
  BuildContext context,
  PostSummary post,
) async {
  final imageUrl = mediaUrlOf(post);
  if (imageUrl.isEmpty) return;
  final engines = reverseSearchUrls(imageUrl);
  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                T.reverseImageSearch,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
          ),
          ListTile(
            leading: Icon(
              Icons.manage_search_rounded,
              color: Theme.of(ctx).colorScheme.primary,
            ),
            title: Text(T.reverseWorkbenchInApp),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () {
              Navigator.of(ctx).pop();
              context.push('/reverse-search', extra: {'post': post});
            },
          ),
          const Divider(height: 1),
          for (final entry in engines.entries)
            ListTile(
              leading: const Icon(Icons.image_search_outlined),
              title: Text(entry.key),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () async {
                Navigator.of(ctx).pop();
                try {
                  await launchUrl(
                    entry.value,
                    mode: LaunchMode.externalApplication,
                  );
                } catch (_) {}
              },
            ),
        ],
      ),
    ),
  );
}

/// 分享图片本体：优先复用 ExtendedImage 磁盘缓存，未命中再临时下载。
Future<void> sharePostImageFile(
  BuildContext context,
  PostSummary post,
  BooruRepository? repository, {
  bool preferSample = true,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final url = await resolveDownloadUrl(
      post,
      repository,
      preferSample: preferSample,
    );
    if (url.isEmpty) return;

    final rawExt = extensionOf(url);
    final safeExt = rawExt.isEmpty
        ? '.jpg'
        : rawExt.replaceAll(RegExp(r'[^A-Za-z0-9.]'), '_');
    final tempDir = await getTemporaryDirectory();
    final outPath = '${tempDir.path}${Platform.pathSeparator}'
        'boorunova_share_${post.id}_${DateTime.now().millisecondsSinceEpoch}$safeExt';

    final cached = await getCachedImageFile(url);
    if (cached != null && cached.existsSync()) {
      await cached.copy(outPath);
    } else {
      final dio = DioFactory.createDownload();
      try {
        await dio.download(
          url,
          outPath,
          options: Options(headers: mediaRequestHeaders(post, repository, url)),
        );
      } finally {
        dio.close(force: true);
      }
    }
    await Share.shareXFiles([XFile(outPath)]);
  } catch (e) {
    messenger?.showSnackBar(
      SnackBar(content: Text(T.friendlyError(e))),
    );
  }
}
