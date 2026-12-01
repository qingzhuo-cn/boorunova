import 'dart:convert';
import 'dart:io';

import 'package:boorunova/data/repository/privacy/app_lock_store.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/app_lock_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Download filename template & sidecars', () {
    const sampleCtx = DownloadTemplateContext(
      site: 'Danbooru',
      postId: '98765',
      artist: 'mika_pikazo',
      character: 'hatsune_miku',
      copyright: 'vocaloid',
      rating: 's',
      score: 512,
      width: 1920,
      height: 1080,
      source: 'https://pixiv.net/artworks/123',
      postUrl: 'https://danbooru.donmai.us/posts/98765',
      tags: ['mika_pikazo', 'hatsune_miku', '1girl'],
      tagArtist: ['mika_pikazo'],
      tagCharacter: ['hatsune_miku'],
      tagCopyright: ['vocaloid'],
      tagGeneral: ['1girl'],
    );

    test('renders nested folders and filename tokens with auto extension', () {
      final rendered = renderDownloadTemplate(
        '{site}/{artist}/{id}_{character}',
        url: 'https://cdn.example.com/images/sample.png?token=abc',
        context: sampleCtx,
      );
      expect(rendered.subdir, 'Danbooru/mika_pikazo');
      expect(rendered.fileName, '98765_hatsune_miku.png');
    });

    test('blocks path traversal and sanitizes dangerous segments', () {
      final rendered = renderDownloadTemplate(
        '../../etc/{site}/../{id}.{ext}',
        url: 'https://cdn.example.com/images/pic.jpg',
        context: sampleCtx,
      );
      expect(rendered.subdir, '');
      expect(rendered.fileName, '98765.jpg');
    });

    test('uses fallbacks when artist/character tags are absent', () {
      const bareCtx = DownloadTemplateContext(postId: '42', rating: 'e');
      final rendered = renderDownloadTemplate(
        '{site}/{artist}/{id}_{character}',
        url: 'https://cdn.example.com/42.webp',
        context: bareCtx,
        namespace: 'srv1',
      );
      expect(rendered.subdir, 'srv1/unknown_artist');
      expect(rendered.fileName, '42_unknown_character.webp');
    });

    test('writes txt and json sidecar files cleanly', () async {
      final temp = await Directory.systemTemp.createTemp('bn_sidecar_');
      addTearDown(() => temp.delete(recursive: true));
      final mediaPath = '${temp.path}${Platform.pathSeparator}98765.png';

      final txtPath = await writeDownloadTagSidecar(
        mediaPath,
        mode: 'txt',
        context: sampleCtx,
      );
      expect(txtPath, isNotNull);
      expect(
        await File(txtPath!).readAsString(),
        'mika_pikazo, hatsune_miku, 1girl',
      );

      final jsonPath = await writeDownloadTagSidecar(
        mediaPath,
        mode: 'json',
        context: sampleCtx,
      );
      expect(jsonPath, isNotNull);
      final parsed =
          jsonDecode(await File(jsonPath!).readAsString()) as Map<String, dynamic>;
      expect(parsed['id'], '98765');
      expect(parsed['site'], 'Danbooru');
      expect(parsed['tagArtist'], ['mika_pikazo']);

      final nonePath = await writeDownloadTagSidecar(
        mediaPath,
        mode: 'none',
        context: sampleCtx,
      );
      expect(nonePath, isNull);
    });
  });

  group('AppLockStore & AppLockGate', () {
    test('validates PIN format, stores salted hash, verifies and clears', () async {
      final backend = InMemoryAppLockBackend();
      final store = AppLockStore(backend);

      expect(AppLockStore.isValidPin('123'), isFalse);
      expect(AppLockStore.isValidPin('1234567'), isFalse);
      expect(AppLockStore.isValidPin('12a4'), isFalse);
      expect(AppLockStore.isValidPin('2468'), isTrue);
      expect(AppLockStore.isValidPin('246810'), isTrue);

      expect(await store.hasPin(), isFalse);
      await store.setPin('2468');
      expect(await store.hasPin(), isTrue);
      // 确保不落明文 PIN
      expect(backend.values.values.any((v) => v.contains('2468')), isFalse);
      expect(await store.verifyPin('2468'), isTrue);
      expect(await store.verifyPin('0000'), isFalse);

      await store.clearPin();
      expect(await store.hasPin(), isFalse);
    });

    testWidgets('AppLockGate rejects wrong PIN and unlocks on correct PIN',
        (tester) async {
      final store = AppLockStore(InMemoryAppLockBackend());
      await store.setPin('1357');
      var unlocked = false;

      await tester.pumpWidget(
        AppLockGate(
          store: store,
          dark: true,
          onUnlocked: () => unlocked = true,
        ),
      );

      // 错误 PIN
      for (final d in ['1', '1', '1', '1']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.byIcon(Icons.check_rounded));
      await tester.pumpAndSettle();
      expect(unlocked, isFalse);

      // 正确 PIN
      for (final d in ['1', '3', '5', '7']) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.tap(find.byIcon(Icons.check_rounded));
      await tester.pumpAndSettle();
      expect(unlocked, isTrue);
    });
  });

  test('AppSettings serializes Phase 1 Step 1 preferences safely', () {
    const original = AppSettings(
      downloadFilenameTemplate: '{site}/{artist}/{id}',
      downloadTagSidecar: 'json',
      incognitoMode: true,
      appLockEnabled: true,
      appLockTimeoutSeconds: 60,
    );
    final restored = AppSettings.fromJson(original.toJson());
    expect(restored.downloadFilenameTemplate, '{site}/{artist}/{id}');
    expect(restored.downloadTagSidecar, 'json');
    expect(restored.incognitoMode, isTrue);
    expect(restored.appLockEnabled, isTrue);
    expect(restored.appLockTimeoutSeconds, 60);
  });
}
