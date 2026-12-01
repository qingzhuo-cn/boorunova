import 'dart:io';

import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/server/credential_store.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/booru/tag_suggestions.dart';
import 'package:boorunova/presentation/provider/server_switch.dart';
import 'package:boorunova/presentation/screens/home/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory tempDir;
  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('home_repo_cache');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox.put('app_settings', const {
      'safeMode': false,
      'onboardingComplete': true,
    });
    UserServerRepo.useCredentialStore(InMemoryCredentialStore());
    clearTagSuggestionCache();
    for (final id in ['a', 'b']) {
      await UserServerRepo().save(BooruServer(
          id: id,
          name: id,
          baseUrl: 'https://$id.test',
          type: BooruType.danbooru,
          createdAt: DateTime(2026)));
    }
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  testWidgets('访问 A 切 B 编辑 A 再切 A，重建配置仓库且清理建议', (tester) async {
    final registry = _Registry();
    final container = ProviderContainer(overrides: [
      booruRegistryProvider.overrideWithValue(registry),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: HomePage())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final original = container.read(booruPageStateProvider.notifier).repository;
    expect(original?.serverId, 'a');
    await container
        .read(tagSuggestionProvider((serverId: 'a', query: 'cat')).future);
    expect(tagSuggestionCacheHas('a', 12, 'cat'), isTrue);
    container.read(pendingServerSwitchProvider.notifier).state = 'b';
    await tester.pump();
    await tester.pump();
    final updated = UserServerRepo()
        .getById('a')!
        .copyWith(baseUrl: 'https://edited.test', login: 'new', apiKey: 'key');
    await tester.runAsync(() => UserServerRepo().save(updated));
    container.invalidate(userServerRepoProvider);
    await tester.pump();
    await tester.pump();
    expect(tagSuggestionCacheHas('a', 12, 'cat'), isFalse);
    container.read(pendingServerSwitchProvider.notifier).state = 'a';
    await tester.pump();
    await tester.pump();
    expect(container.read(booruPageStateProvider.notifier).repository,
        isNot(same(original)));
    expect(registry.created.last,
        (url: 'https://edited.test', login: 'new', key: 'key'));
    await tester.pumpWidget(const SizedBox());
  });
}

class _Registry extends BooruRegistry {
  final created = <({String? url, String? login, String? key})>[];
  @override
  BooruRepository createRepository(BooruType type,
      {String? baseUrl,
      String? serverId,
      String? login,
      String? apiKey,
      CustomSiteSpec? customSpec,
      List<String> mirrorUrls = const <String>[],
      ServerPreferences preferences = const ServerPreferences()}) {
    created.add((url: baseUrl, login: login, key: apiKey));
    return _Repo(serverId!);
  }
}

class _Repo implements BooruRepository {
  _Repo(this.serverId);
  @override
  final String serverId;
  @override
  void dispose() {}
  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async =>
      const BooruPageResult(posts: [], hasMore: false);
  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async =>
      ['tag'];
  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async =>
      [];
  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async => [];
  @override
  Future<String?> resolveMediaUrl(String postUrl) async => null;
  @override
  Map<String, String> get mediaHeaders => {};
}
