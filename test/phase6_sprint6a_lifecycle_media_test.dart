// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/util/image_probe.dart';
import 'package:boorunova/foundation/util/ugoira_decoder.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/screens/post/post_diff_compare_page.dart';
import 'package:boorunova/presentation/widgets/common/cached_booru_image.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// 1x1 transparent PNG
final Uint8List _png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

class _FakeBaseRepo extends BaseBooruRepository {
  _FakeBaseRepo({required super.serverId}) : super(dio: Dio());

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async =>
      const BooruPageResult(posts: [], hasMore: false);

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async =>
      const [];
}

PostSummary _post(
  String id, {
  int width = 1200,
  int height = 800,
  List<String> tags = const ['1girl'],
}) =>
    PostSummary(
      id: id,
      serverId: 'srv1',
      thumbnailUrl: 'https://example.com/$id-t.jpg',
      sampleUrl: 'https://example.com/$id-s.jpg',
      originalUrl: 'https://example.com/$id-o.png',
      tags: tags,
      width: width,
      height: height,
      rating: 's',
      score: 10,
      aspectRatio: width / height,
    );

void main() {
  group('Repository lifecycle & mediaRepositoryProvider safety', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = Directory.systemTemp.createTempSync('bn_s6a_');
      await HiveSetup.init(dirPath: tmpDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });

    test('mediaRepositoryProvider never returns a disposed active repo',
        () async {
      final server = BooruServer(
        id: 'srv1',
        name: 'TestSite',
        baseUrl: 'https://example.com',
        type: BooruType.danbooru,
        createdAt: DateTime(2026),
      );
      await UserServerRepo().save(server);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final repoOld = _FakeBaseRepo(serverId: 'srv1');
      await container.read(booruPageStateProvider.notifier).switchServer(repoOld);
      expect(identical(container.read(mediaRepositoryProvider('srv1')), repoOld),
          isTrue);
      expect(isRepositoryDisposed(repoOld), isFalse);

      // Simulate HomePage disposing old repo before replacement triggers.
      repoOld.dispose();
      expect(isRepositoryDisposed(repoOld), isTrue);
      container.invalidate(mediaRepositoryProvider('srv1'));

      final fresh = container.read(mediaRepositoryProvider('srv1'));
      expect(fresh, isNotNull);
      expect(identical(fresh, repoOld), isFalse);
      expect(isRepositoryDisposed(fresh), isFalse);

      // Now simulate HomePage switching to a new live repo for same serverId.
      final repoNew = _FakeBaseRepo(serverId: 'srv1');
      await container.read(booruPageStateProvider.notifier).switchServer(repoNew);
      expect(container.read(booruPageStateProvider).repositoryGeneration, 2);
      expect(identical(container.read(mediaRepositoryProvider('srv1')), repoNew),
          isTrue);
      repoNew.dispose();
    });
  });

  group('UgoiraPlayer didUpdateWidget & probeEncodedImageSize', () {
    test('probeEncodedImageSize reads exact PNG dimensions', () async {
      final size = await probeEncodedImageSize(_png1x1);
      expect(size, const Size(1, 1));
    });

    testWidgets('UgoiraPlayer resets frames & index when post changes',
        (tester) async {
      final framesA = [
        DecodedUgoiraFrame(bytes: _png1x1, delayMs: 500),
        DecodedUgoiraFrame(bytes: _png1x1, delayMs: 500),
      ];
      final framesB = [
        DecodedUgoiraFrame(bytes: _png1x1, delayMs: 500),
        DecodedUgoiraFrame(bytes: _png1x1, delayMs: 500),
        DecodedUgoiraFrame(bytes: _png1x1, delayMs: 500),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: UgoiraPlayer(post: _post('10'), initialFrames: framesA),
            ),
          ),
        ),
      );
      expect(find.text('1/2'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: UgoiraPlayer(post: _post('20'), initialFrames: framesB),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);
    });
  });

  group('PostDiffComparePage variant picker & cacheWidth', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = Directory.systemTemp.createTempSync('bn_s6a_diff_');
      await HiveSetup.init(dirPath: tmpDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });

    testWidgets('renders variant dropdowns for >2 posts and sets cacheWidth',
        (tester) async {
      final posts = [
        _post('1', width: 1000, height: 1000, tags: const ['a', 'b']),
        _post('2', width: 2000, height: 1000, tags: const ['a', 'c']),
        _post('3', width: 3000, height: 2000, tags: const ['a', 'd']),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: PostDiffComparePage(posts: posts),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(DropdownButtonFormField<int>), findsNWidgets(2));
      final images = tester.widgetList<ExtendedImage>(find.byType(ExtendedImage));
      expect(images.isNotEmpty, isTrue);
      for (final img in images) {
        final provider = img.image;
        expect(provider, isA<ExtendedResizeImage>());
      }
    });

    test('CachedBooruImage merges extra headers safely', () {
      final merged = CachedBooruImage.mergeHeaders(
        'https://example.com/a.jpg',
        const {'Referer': 'https://example.com/post/1'},
      );
      expect(merged?['Referer'], 'https://example.com/post/1');
    });
  });
}
