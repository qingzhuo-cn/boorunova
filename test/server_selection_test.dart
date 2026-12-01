// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/credential_store.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/screens/server/server_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 站点管理多选（新功能迭代）：长按进入多选、全选、批量删除入口。
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_server_select');
    Hive.init(tempDir.path);
    UserServerRepo.useCredentialStore(InMemoryCredentialStore());
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    for (final id in ['a', 'b']) {
      await UserServerRepo().save(BooruServer(
        id: id,
        name: 'Site $id',
        baseUrl: 'https://$id.test',
        type: BooruType.danbooru,
        createdAt: DateTime(2026),
      ));
    }
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  testWidgets('长按站点进入多选，可全选并看到删除入口', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ServerPage())),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Site a'));
    await tester.pump();
    expect(find.text('1 ${T.selected}'), findsOneWidget);
    expect(find.byTooltip(T.deleteSelected), findsOneWidget);

    await tester.tap(find.byTooltip(T.selectAll));
    await tester.pump();
    expect(find.text('2 ${T.selected}'), findsOneWidget);

    await tester.tap(find.byTooltip(T.cancel));
    await tester.pump();
    expect(find.text(T.servers), findsOneWidget);
  });
}
