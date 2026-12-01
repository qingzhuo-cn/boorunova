// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/tags_blocker/blacklist_rule.dart';
import 'package:boorunova/data/repository/tags_blocker/booru_tags_blocker_repo.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 过滤掉命中黑名单的帖子（支持精确标签、通配符 `guro*` 与组合规则 `tagA+tagB`）。
List<PostSummary> filterBlockedPosts(
  List<PostSummary> posts,
  Map<int, BooruTag> blocked,
) {
  if (blocked.isEmpty) return posts;
  final compiled = compileBlacklist(blocked);
  if (compiled.isEmpty) return posts;
  return posts.where((p) => !isPostBlocked(p, compiled)).toList();
}

/// 黑名单分区结果：支持「彻底隐藏 (`hide`)」与「毛玻璃折叠 (`blur`)」两种展示模式。
class BlacklistPartition {
  const BlacklistPartition({
    required this.visiblePosts,
    required this.blockedRulesByKey,
  });

  final List<PostSummary> visiblePosts;
  final Map<String, List<String>> blockedRulesByKey;
}

BlacklistPartition partitionPostsByBlacklist(
  List<PostSummary> posts,
  CompiledBlacklist compiled, {
  required String mode,
}) {
  if (compiled.isEmpty) {
    return BlacklistPartition(
      visiblePosts: posts,
      blockedRulesByKey: const {},
    );
  }
  if (mode == 'blur') {
    final rulesByKey = <String, List<String>>{};
    for (final post in posts) {
      final hits = matchingBlockRules(post, compiled);
      if (hits.isNotEmpty) {
        rulesByKey[postKeyOf(post)] = hits;
      }
    }
    return BlacklistPartition(
      visiblePosts: posts,
      blockedRulesByKey: rulesByKey,
    );
  }
  return BlacklistPartition(
    visiblePosts: posts.where((p) => !isPostBlocked(p, compiled)).toList(),
    blockedRulesByKey: const {},
  );
}

/// 在毛玻璃折叠模式下打开全屏查看器时，跳过其余未主动掀开的屏蔽帖，避免左右滑动意外曝光。
({List<PostSummary> gallery, int index}) buildViewerGalleryForTap({
  required List<PostSummary> visiblePosts,
  required int tappedIndex,
  required Map<String, List<String>> blockedRulesByKey,
  required Set<String> revealedBlockedKeys,
}) {
  if (blockedRulesByKey.isEmpty ||
      tappedIndex < 0 ||
      tappedIndex >= visiblePosts.length) {
    return (gallery: visiblePosts, index: tappedIndex);
  }
  final tappedKey = postKeyOf(visiblePosts[tappedIndex]);
  final gallery = visiblePosts.where((post) {
    final key = postKeyOf(post);
    if (key == tappedKey) return true;
    if (!blockedRulesByKey.containsKey(key)) return true;
    return revealedBlockedKeys.contains(key);
  }).toList(growable: false);
  final nextIndex = gallery.indexWhere((post) => postKeyOf(post) == tappedKey);
  return (gallery: gallery, index: nextIndex < 0 ? 0 : nextIndex);
}

final compiledBlacklistProvider = Provider<CompiledBlacklist>((ref) {
  final blocked = ref.watch(tagsBlockerStateProvider);
  return compileBlacklist(blocked);
});

final tagsBlockerRepoProvider = Provider<BooruTagsBlockerRepo>((ref) {
  return BooruTagsBlockerRepo();
});

final tagsBlockerStateProvider =
    StateNotifierProvider<TagsBlockerNotifier, Map<int, BooruTag>>((ref) {
  final repo = ref.read(tagsBlockerRepoProvider);
  return TagsBlockerNotifier(repo);
});

class TagsBlockerNotifier extends StateNotifier<Map<int, BooruTag>> {
  TagsBlockerNotifier(this._repo) : super(_repo.getAll());

  final BooruTagsBlockerRepo _repo;

  // 三个写操作都返回是否成功：Hive 写失败（磁盘满 / box 被隔离）此前会变成
  // 一条未捕获异常，UI 完全没有反馈，用户以为标签已经屏蔽了。
  Future<bool> push({String serverId = '', required String tag}) =>
      _guard(() => _repo.push(BooruTag(serverId: serverId, name: tag)));

  Future<bool> pushAll({String serverId = '', required List<String> tags}) =>
      _guard(() => _repo.pushAll(serverId: serverId, tags: tags));

  Future<bool> delete(int key) => _guard(() => _repo.delete(key));

  Future<bool> replace(int key, BooruTag tag) =>
      _guard(() => _repo.replace(key, tag));

  Future<bool> _guard(Future<void> Function() write) async {
    try {
      await write();
      state = _repo.getAll();
      return true;
    } catch (e) {
      debugPrint('TagsBlockerNotifier: 写入失败: $e');
      return false;
    }
  }
}
