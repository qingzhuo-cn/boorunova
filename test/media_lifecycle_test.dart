import 'dart:io';

import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/server/credential_store.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Repo implements BooruRepository {
  _Repo(this.serverId);

  @override
  final String serverId;
  int disposals = 0;

  @override
  void dispose() {
    disposals++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Registry extends BooruRegistry {
  final repo = _Repo('a');

  @override
  BooruRepository createRepository(
    BooruType type, {
    String? baseUrl,
    String? serverId,
    String? login,
    String? apiKey,
    CustomSiteSpec? customSpec,
    List<String> mirrorUrls = const <String>[],
    ServerPreferences preferences = const ServerPreferences(),
  }) =>
      repo;
}

void main() {
  late Directory directory;
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('media_lifecycle');
    Hive.init(directory.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    UserServerRepo.useCredentialStore(InMemoryCredentialStore());
    await UserServerRepo().save(BooruServer(
      id: 'a',
      name: 'A',
      baseUrl: 'https://a.test',
      type: BooruType.danbooru,
      createdAt: DateTime(2026),
    ));
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    directory.deleteSync(recursive: true);
  });

  test('非活动站点仓库随Provider销毁而关闭', () {
    final registry = _Registry();
    final container = ProviderContainer(overrides: [
      booruRegistryProvider.overrideWithValue(registry),
    ]);
    final repository = container.read(mediaRepositoryProvider('a'));
    expect(repository, same(registry.repo));
    expect(registry.repo.disposals, 0);
    container.dispose();
    expect(registry.repo.disposals, 1);
  });
}
