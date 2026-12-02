// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/hydrus/hydrus_push_service.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:boorunova/presentation/widgets/common/media_actions.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 长按帖子弹出的快捷菜单（收藏 / 下载 / 复制 / 屏蔽 / 进入多选）。
///
/// 此前长按被「速览放大镜」独占，调用方传入的多选入口永远不会触发——
/// 批量下载、批量操作整块不可达。现在速览退成「没有显式长按回调时」的兜底，
/// 有菜单的列表走菜单，菜单里再给「选择」进入多选。
Future<void> showPostQuickActions(
  BuildContext context,
  WidgetRef ref, {
  required PostSummary post,
  VoidCallback? onSelect,
  VoidCallback? onDelete,
}) async {
  final favRepo = ref.read(userFavoritesRepoProvider);
  final isFavorite = favRepo.isFavorite(post.id, serverId: post.serverId);
  final firstTag = post.tags.isNotEmpty ? post.tags.first : '';
  final hydrusServers = ref
      .read(userServerRepoProvider)
      .getAll()
      .where((s) => s.type == BooruType.hydrus)
      .toList(growable: false);

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    // 菜单项固定五六行，小屏上默认的 9/16 高度会把最后两项压到折线以下
    // （要滚动才点得到）。这里让内容自己决定高度，菜单始终一眼看全。
    isScrollControlled: true,
    builder: (sheetContext) {
      void close() => Navigator.of(sheetContext).pop();

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  T.quickActions,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ListTile(
                leading:
                    Icon(isFavorite ? Icons.favorite : Icons.favorite_border),
                title: Text(
                  isFavorite ? T.actionRemoveFavorite : T.actionAddFavorite,
                ),
                onTap: () async {
                  close();
                  await togglePostFavorite(context, ref, post);
                },
              ),
              ListTile(
                leading: const Icon(Icons.collections_bookmark_outlined),
                title: Text(T.collectionAssign),
                onTap: () async {
                  close();
                  await showCollectionPickerSheet(
                    context,
                    ref,
                    posts: [post.toPost()],
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: Text(T.actionDownload),
                onTap: () async {
                  close();
                  await _download(
                    context,
                    ref,
                    post,
                    ref.read(mediaRepositoryProvider(post.serverId)),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.tag),
                title: Text(T.actionCopyTags),
                enabled: post.tags.isNotEmpty,
                onTap: () async {
                  close();
                  final messenger = ScaffoldMessenger.of(context);
                  if (post.tags.isEmpty) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(T.nothingToCopy)),
                    );
                    return;
                  }
                  await Clipboard.setData(
                    ClipboardData(text: post.tags.join(' ')),
                  );
                  messenger.showSnackBar(
                    SnackBar(content: Text(T.copiedTags)),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.link),
                title: Text(T.actionCopyLink),
                onTap: () async {
                  close();
                  final messenger = ScaffoldMessenger.of(context);
                  final link = post.postUrl ?? post.originalUrl;
                  if (link.isEmpty) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(T.nothingToCopy)),
                    );
                    return;
                  }
                  await Clipboard.setData(ClipboardData(text: link));
                  messenger.showSnackBar(
                    SnackBar(content: Text(T.copiedLink)),
                  );
                },
              ),
              if (hydrusServers.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.send_outlined),
                  title: Text(T.pushToHydrus),
                  subtitle: Text(
                    hydrusServers.first.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () async {
                    close();
                    final messenger = ScaffoldMessenger.of(context);
                    final target = hydrusServers.first;
                    final url = permalinkOf(post).isNotEmpty
                        ? permalinkOf(post)
                        : mediaUrlOf(post);
                    try {
                      final ok = await HydrusPushService.addUrl(
                        server: target,
                        url: url,
                        tags: post.tags,
                      );
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? T.pushToHydrusOk(target.name)
                                : T.pushToHydrusFailed,
                          ),
                        ),
                      );
                    } catch (_) {
                      messenger.showSnackBar(
                        SnackBar(content: Text(T.pushToHydrusFailed)),
                      );
                    }
                  },
                ),
              if (firstTag.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.block),
                  title: Text(T.actionBlockTag),
                  subtitle: Text(firstTag,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () async {
                    close();
                    final messenger = ScaffoldMessenger.of(context);
                    final ok = await ref
                        .read(tagsBlockerStateProvider.notifier)
                        .push(serverId: post.serverId, tag: firstTag);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? '${T.blockedTag}：$firstTag  ·  ${T.blockTagHint}'
                              : T.actionFailed,
                        ),
                      ),
                    );
                  },
                ),
              if (onDelete != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: Text(T.deleteAction),
                  onTap: () {
                    close();
                    onDelete();
                  },
                ),
              if (onSelect != null)
                ListTile(
                  leading: const Icon(Icons.checklist),
                  title: Text(T.actionSelect),
                  onTap: () {
                    close();
                    onSelect();
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

/// 单帖下载：与收藏弹层、查看器共用同一套四态提示与画质口径。
Future<void> _download(
  BuildContext context,
  WidgetRef ref,
  PostSummary post,
  BooruRepository? repository,
) async {
  final isVideoOrGif = isVideoPost(post) ||
      const <String>{'gif', 'zip', 'mp4', 'webm'}
          .contains(post.fileExt?.toLowerCase());
  if (!await EntitlementGate.checkSingleDownload(
    context,
    isVideoOrGif: isVideoOrGif,
  )) {
    return;
  }
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final settings = ref.read(settingsProvider);
  final prefs = ref.read(userServerRepoProvider).preferencesOf(post.serverId);
  final url = await resolveDownloadUrl(
    post,
    repository,
    preferSample: downloadQualityFor(settings, prefs) == 'sample',
  );
  if (url.isEmpty) {
    messenger.showSnackBar(SnackBar(content: Text(T.noDownloadUrl)));
    return;
  }
  final serverName =
      ref.read(userServerRepoProvider).getById(post.serverId)?.name ?? '';
  final result = await ImageDownloader.downloadImage(
    url,
    postId: post.id,
    namespace: post.serverId,
    headers: mediaRequestHeaders(post, repository, url),
    width: post.width,
    height: post.height,
    downloadPath: settings.downloadPath,
    downloadSubdir: prefs.downloadSubdir,
    filenameTemplate: settings.downloadFilenameTemplate,
    templateContext: downloadTemplateContextFor(post, siteName: serverName),
    tagSidecar: settings.downloadTagSidecar,
  );
  messenger.showSnackBar(
    SnackBar(content: Text(downloadResultMessage(result))),
  );
}
