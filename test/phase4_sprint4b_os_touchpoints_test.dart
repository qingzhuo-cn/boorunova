// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/home_widget_bridge.dart';
import 'package:boorunova/presentation/widgets/common/incoming_intent_coordinator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

BooruPost _fav({
  required String id,
  String serverId = 's1',
  String rating = 's',
  bool isVideo = false,
  String? fileExt,
  List<String> artists = const [],
}) =>
    BooruPost(
      id: id,
      serverId: serverId,
      thumbnailUrl: 'https://cdn.test/t_$id.jpg',
      sampleUrl: 'https://cdn.test/s_$id.jpg',
      originalUrl: isVideo
          ? 'https://cdn.test/v_$id.mp4'
          : (fileExt == 'zip'
              ? 'https://cdn.test/u_$id.zip'
              : 'https://cdn.test/o_$id.png'),
      tags: const ['1girl'],
      tagArtist: artists,
      aspectRatio: 1,
      width: 1000,
      height: 1000,
      rating: rating,
      score: 10,
      isVideo: isVideo,
      fileExt: fileExt,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Home Widget entry selection & privacy rules', () {
    test('selectWidgetEntries filters NSFW, videos, ugoira, uncached files, and honors mode',
        () {
      final favs = <BooruPost>[
        _fav(id: '1', rating: 's', artists: const ['alice_art']),
        _fav(id: '2', rating: 'q'),
        _fav(id: '3', rating: 'e'),
        _fav(id: '4', rating: 's', isVideo: true),
        _fav(id: '5', rating: 's', fileExt: 'zip'),
        _fav(id: '6', rating: 's'), // uncached
      ];
      final cache = <String, String?>{
        's1/1': '/cache/1.jpg',
        's1/2': '/cache/2.jpg',
        's1/3': '/cache/3.jpg',
        's1/4': '/cache/4.jpg',
        's1/5': '/cache/5.jpg',
      };

      final safeOnly = selectWidgetEntries(
        favs,
        mode: WidgetFeedMode.safeFavoritesOnly,
        cachedFilesByPostKey: cache,
      );
      expect(safeOnly.length, 1);
      expect(safeOnly.first.postId, '1');
      expect(safeOnly.first.caption, 'alice art');

      final allFavs = selectWidgetEntries(
        favs,
        mode: WidgetFeedMode.allFavorites,
        cachedFilesByPostKey: cache,
      );
      expect(allFavs.map((e) => e.postId), ['1', '2', '3']);

      final disabled = selectWidgetEntries(
        favs,
        mode: WidgetFeedMode.disabled,
        cachedFilesByPostKey: cache,
      );
      expect(disabled, isEmpty);
    });
  });

  group('Shortcut & Widget deep links + PendingIntentGate lock safety', () {
    test('resolveIncomingIntent parses shortcut routes, incognito toggle, and widget post',
        () {
      final favAct = resolveIncomingIntent(
        const IncomingIntentPayload(
          type: 'url',
          url: 'boorunova://route/favorites',
        ),
        const [],
      );
      expect(favAct.kind, IncomingIntentActionKind.openRoute);
      expect(favAct.routePath, '/favorites');

      final revAct = resolveIncomingIntent(
        const IncomingIntentPayload(
          type: 'url',
          url: 'boorunova://route/reverse-search',
        ),
        const [],
      );
      expect(revAct.kind, IncomingIntentActionKind.openRoute);
      expect(revAct.routePath, '/reverse-search');

      final unknownRoute = resolveIncomingIntent(
        const IncomingIntentPayload(
          type: 'url',
          url: 'boorunova://route/evil-admin',
        ),
        const [],
      );
      expect(unknownRoute.kind, IncomingIntentActionKind.none);

      final incogAct = resolveIncomingIntent(
        const IncomingIntentPayload(
          type: 'url',
          url: 'boorunova://action/incognito',
        ),
        const [],
      );
      expect(incogAct.kind, IncomingIntentActionKind.toggleIncognito);

      final widgetAct = resolveIncomingIntent(
        const IncomingIntentPayload(
          type: 'url',
          url: 'boorunova://widget/post?serverId=s1&id=42',
        ),
        const [],
      );
      expect(widgetAct.kind, IncomingIntentActionKind.openFavoritePost);
      expect(widgetAct.serverId, 's1');
      expect(widgetAct.postId, '42');
    });

    test('PendingIntentGate blocks widget/shortcut intents while locked until unlocked',
        () {
      final gate = PendingIntentGate();
      const payload = IncomingIntentPayload(
        type: 'url',
        url: 'boorunova://widget/post?serverId=s1&id=42',
      );
      expect(
        gate.submit(payload, locked: true, splashVisible: false),
        isNull,
      );
      expect(
        gate.flushIfReady(locked: false, splashVisible: false),
        same(payload),
      );
    });
  });

  group('MethodChannel adapters & AppSettings widgetFeedMode', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidHomeWidgetPlatform.channel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidAppShortcutsPlatform.channel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidAppLocalePlatform.channel, null);
    });

    test('HomeWidget, AppShortcuts, and AppLocale MethodChannels round-trip',
        () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidHomeWidgetPlatform.channel,
              (call) async {
        calls.add(call);
        return true;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidAppShortcutsPlatform.channel,
              (call) async {
        calls.add(call);
        return null;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidAppLocalePlatform.channel,
              (call) async {
        calls.add(call);
        if (call.method == 'getAppLocale') return 'zh-Hant';
        return null;
      });

      final widgetPlatform = AndroidHomeWidgetPlatform(isAndroidOverride: true);
      expect(
        await widgetPlatform.syncFeed(
          const [
            WidgetPostEntry(
              postId: '1',
              serverId: 's1',
              imagePath: '/cache/1.jpg',
              caption: 'art',
              rating: 's',
            ),
          ],
          locked: false,
        ),
        isTrue,
      );
      expect(await widgetPlatform.isPinSupported(), isTrue);
      expect(await widgetPlatform.requestPinWidget(), isTrue);

      final shortcuts = AndroidAppShortcutsPlatform(isAndroidOverride: true);
      await shortcuts.setDynamicShortcuts(const [
        DynamicShortcutSpec(
          id: 'srv_1',
          shortLabel: 'Danbooru',
          longLabel: 'Open Danbooru',
          uri: 'boorunova://route/favorites',
        ),
      ]);

      final locale = AndroidAppLocalePlatform(isAndroidOverride: true);
      expect(AndroidAppLocalePlatform.toBcp47Tag('zh_Hant'), 'zh-Hant');
      expect(AndroidAppLocalePlatform.toBcp47Tag('zh'), 'zh-Hans');
      expect(AndroidAppLocalePlatform.toBcp47Tag('system'), '');
      await locale.syncSystemAppLocale('ja');
      expect(await locale.readSystemAppLocale(), 'zh-Hant');

      expect(calls.map((c) => c.method), [
        'syncFeed',
        'isPinSupported',
        'requestPinWidget',
        'setDynamicShortcuts',
        'setAppLocale',
        'getAppLocale',
      ]);
    });

    test('AppSettings persists widgetFeedMode and syncRemoteFavorites', () {
      const s = AppSettings(
        widgetFeedMode: WidgetFeedMode.allFavorites,
        syncRemoteFavorites: true,
      );
      final restored = AppSettings.fromJson(s.toJson());
      expect(restored.widgetFeedMode, WidgetFeedMode.allFavorites);
      expect(restored.syncRemoteFavorites, isTrue);
    });
  });
}
