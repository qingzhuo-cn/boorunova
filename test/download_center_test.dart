// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/batch_download_control.dart';
import 'package:boorunova/presentation/provider/download_transfers.dart';
import 'package:boorunova/presentation/screens/downloads/downloads_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 下载中心（OPT B1-3）。
///
/// 三件事必须成立：
///  1. 任务状态能按 `postId|url` 正确流转（开始→进度→完成/失败）；
///  2. 失败任务可列出、可清理，且条目数有上限；
///  3. 下载页真的分成「进行中 / 已完成 / 失败」三页签，失败项带原因。
TransferCenter _center() {
  var tick = 0;
  return TransferCenter(
    clock: () => DateTime(2026, 1, 1).add(Duration(seconds: tick++)),
  );
}

void main() {
  group('TransferCenter', () {
    test('开始 → 进度 → 完成', () {
      final center = _center();
      center.start(url: 'u1', postId: 'p1', serverId: 's1');
      expect(center.running, hasLength(1));

      center.progress('u1', 0.4, postId: 'p1');
      expect(center.state.single.progress, closeTo(0.4, 1e-9));

      center.finish(url: 'u1', postId: 'p1');
      expect(center.running, isEmpty);
      expect(center.state.single.state, TransferState.done);
      expect(center.state.single.progress, 1);
    });

    test('失败原因会被记录，且能单独取出失败列表', () {
      final center = _center();
      center.start(url: 'u1', postId: 'p1');
      center.start(url: 'u2', postId: 'p2');
      center.fail(
        url: 'u1',
        postId: 'p1',
        failure: DownloadFailure.notFound,
      );
      expect(center.failed, hasLength(1));
      expect(center.failed.single.failure, DownloadFailure.notFound);
      expect(center.running, hasLength(1));
    });

    test('身份是 postId|url：同一媒体被两个帖子下载不会互相顶掉', () {
      final center = _center();
      center.start(url: 'same', postId: 'p1');
      center.start(url: 'same', postId: 'p2');
      expect(center.running, hasLength(2));

      center.finish(url: 'same', postId: 'p1');
      expect(center.running.map((t) => t.postId), ['p2']);
    });

    test('清理已结束不影响进行中', () {
      final center = _center();
      center.start(url: 'u1', postId: 'p1');
      center.start(url: 'u2', postId: 'p2');
      center.finish(url: 'u1', postId: 'p1');
      center.fail(url: 'u2', postId: 'p2', failure: DownloadFailure.network);

      center.clearFinished();
      expect(center.state, isEmpty);
    });

    test('条目上限：不会无界增长', () {
      final center = _center();
      for (var i = 0; i < TransferCenter.maxEntries + 20; i++) {
        center.start(url: 'u$i', postId: 'p$i');
        center.finish(url: 'u$i', postId: 'p$i');
      }
      expect(center.state.length, lessThanOrEqualTo(TransferCenter.maxEntries));
    });

    test('迟到的进度事件会补建条目（下载中心不少一条）', () {
      final center = _center();
      center.progress('late', 0.3, postId: 'p9');
      expect(center.running, hasLength(1));
      expect(center.running.single.progress, closeTo(0.3, 1e-9));
    });
  });

  group('下载页三页签', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('boorunova_dl_center');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
      await Hive.openBox(HiveSetup.serversBoxName);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      tempDir.deleteSync(recursive: true);
    });

    testWidgets('暂停批次当前传输跑完后仍可恢复和取消', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final batch = container.read(batchDownloadControlProvider.notifier);
      final control = BatchControl();
      final token = CancelToken();
      final center = container.read(downloadTransfersProvider.notifier);
      center.start(url: 'https://x.test/a.jpg', postId: 'p1');
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: DownloadsPage()),
      ));
      batch.begin(control: control, cancelToken: token);
      batch.togglePause();
      center.finish(url: 'https://x.test/a.jpg', postId: 'p1');
      await tester.pump();

      expect(find.text(T.noRunningDownloads), findsOneWidget);
      expect(find.byTooltip(T.resumeAction), findsOneWidget);
      await tester.tap(find.byTooltip(T.resumeAction));
      await tester.pump();
      expect(control.isPaused, isFalse);
      expect(find.byTooltip(T.pause), findsOneWidget);
      await tester.tap(find.byTooltip(T.cancel));
      expect(control.isCancelled, isTrue);
      expect(token.isCancelled, isTrue);
    });

    testWidgets('空传输页也订阅后来开始的批次', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: DownloadsPage()),
      ));
      container.read(batchDownloadControlProvider.notifier).begin(
            control: BatchControl(),
            cancelToken: CancelToken(),
          );
      await tester.pump();
      expect(find.byTooltip(T.pause), findsOneWidget);
      expect(find.byTooltip(T.cancel), findsOneWidget);
    });

    testWidgets('下载历史可搜索，长按进入多选', (tester) async {
      await tester.runAsync(() async {
        await UserDownloadsRepo().add(DownloadEntry(
          postId: 'history',
          serverId: 'srv',
          imageUrl: 'https://x.test/history.jpg',
          localPath: '/tmp/history.jpg',
          downloadedAt: DateTime(2026),
        ));
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: DownloadsPage()),
        ),
      );
      await tester.pump();

      await tester.tap(find.textContaining(T.transfersDone));
      await tester.pumpAndSettle();
      expect(find.text('history.jpg'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'no-match');
      await tester.pump();
      expect(find.text(T.noDownloadMatch), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.longPress(find.text('history.jpg'));
      await tester.pump();
      expect(find.text('1 ${T.selected}'), findsOneWidget);
      expect(find.byTooltip(T.deleteSelected), findsOneWidget);
    });

    testWidgets('失败页签显示原因与重试入口', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final center = container.read(downloadTransfersProvider.notifier);
      center.start(url: 'https://x.test/a.jpg', postId: 'p1');
      center.progress('https://x.test/a.jpg', 0.5, postId: 'p1');
      center.start(url: 'https://x.test/b.jpg', postId: 'p2');
      center.fail(
        url: 'https://x.test/b.jpg',
        postId: 'p2',
        failure: DownloadFailure.forbidden,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: DownloadsPage()),
        ),
      );
      await tester.pump();

      // 三个页签 + 数量角标
      expect(find.textContaining(T.transfersRunning), findsWidgets);
      expect(find.text(T.transfersDone), findsOneWidget);
      expect(find.textContaining(T.transfersFailed), findsWidgets);

      // 进行中：显示文件名与百分比
      expect(find.text('a.jpg'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);

      // 切到失败页签：原因 + 重试全部
      await tester.tap(find.textContaining(T.transfersFailed));
      await tester.pumpAndSettle();
      expect(find.text('b.jpg'), findsOneWidget);
      expect(find.text(T.downloadForbidden), findsWidgets,
          reason: '失败原因同时出现在筛选 chip 与条目副标题');
      expect(find.text(T.retryAll), findsOneWidget);

      // 点失败条目：快速诊断弹窗展示原始 URL，可复制/重试。
      await tester.tap(find.text('b.jpg'));
      await tester.pumpAndSettle();
      expect(find.textContaining('https://x.test/b.jpg'), findsOneWidget);
      expect(find.text(T.copyAction), findsOneWidget);
      await tester.tap(find.text(T.actionClose));
      await tester.pumpAndSettle();
    });
  });
}
