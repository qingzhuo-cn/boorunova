import 'package:boorunova/boorus/danbooru/danbooru.dart';
import 'package:boorunova/boorus/e621/e621.dart';
import 'package:boorunova/boorus/engine/booru_engine.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';
import 'package:boorunova/boorus/gelbooru_v2/gelbooru_v2.dart';
import 'package:boorunova/boorus/kvs/kvs.dart';
import 'package:boorunova/boorus/moebooru/moebooru.dart';
import 'package:boorunova/boorus/rule34/rule34.dart';
import 'package:boorunova/boorus/safebooru/safebooru.dart';
import 'package:boorunova/boorus/sankaku/sankaku.dart';
import 'package:boorunova/boorus/shimmie2/shimmie2.dart';
import 'package:boorunova/boorus/zerochan/zerochan.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/onboarding_state.dart';
import 'package:boorunova/presentation/screens/server/booru_site_template.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 出厂预置及其消费方共用同一份数据。
void main() {
  group('预置齐全且只有一个来源', () {
    test('模板/计划模板/域名表都不为空（出厂仅保留 8 个全年龄公开站点）', () {
      expect(kSitePresets, hasLength(8));
      expect(kPlannedSitePresets, isEmpty);
      expect(kPresetDomains, hasLength(8));
      for (final preset in kSitePresets) {
        expect(preset.baseUrl.contains('rule34'), isFalse);
        expect(preset.baseUrl.contains('paheal'), isFalse);
        expect(preset.baseUrl.contains('sankaku'), isFalse);
      }
    });

    test('BooruSiteTemplate 只是给预置补图标，数据同源', () {
      expect(BooruSiteTemplate.all, hasLength(kSitePresets.length));
      for (var i = 0; i < kSitePresets.length; i++) {
        final preset = kSitePresets[i];
        final template = BooruSiteTemplate.all[i];
        expect(template.name, preset.name);
        expect(template.baseUrl, preset.baseUrl);
        expect(template.type, preset.type);
        expect(template.description, preset.description);
      }
    });

    test('引擎显示名保留普通 APK 名称', () {
      expect(const Danbooru().name, 'Danbooru');
      expect(const GelbooruV2().name, 'Gelbooru v2');
      expect(const Moebooru().name, 'Moebooru');
      expect(const E621().name, 'e621');
      expect(const Sankaku().name, 'Sankaku Complex');
      expect(const Zerochan().name, 'Zerochan');
      expect(const Rule34().name, 'Rule34');
      expect(const Safebooru().name, 'Safebooru');
      expect(const Shimmie2().name, 'Shimmie2');
      expect(const KvsTube().name, 'Video (KVS)');
    });

    test('引擎默认域名 == 预置常量（不是各自抄一份）', () {
      expect(const Danbooru().baseUrl, kDanbooruBaseUrl);
      expect(const E621().baseUrl, kE621BaseUrl);
      expect(const Moebooru().baseUrl, kMoebooruBaseUrl);
      expect(const Safebooru().baseUrl, kSafebooruBaseUrl);
    });

    test('引导默认勾选 = safebooru 一个（按 baseUrl，模板粒度）', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(onboardingProvider).selected,
          kPresetOnboardingSelection);
      expect(kPresetOnboardingSelection, {kSafebooruBaseUrl});
    });

    test('同引擎的镜像站互不牵连：勾一个不会连带另一个', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final moebooru = kSitePresets
          .where((p) => p.type == BooruType.moebooru)
          .toList();
      expect(moebooru.length, greaterThanOrEqualTo(2),
          reason: '这个用例的前提是 moebooru 家族有多个模板');
      final first = moebooru.first.baseUrl;
      final second = moebooru[1].baseUrl;

      container.read(onboardingProvider.notifier).preset(<String>{});
      container.read(onboardingProvider.notifier).toggle(first, true);
      final selected = container.read(onboardingProvider).selected;
      expect(selected, {first});
      expect(selected.contains(second), isFalse,
          reason: '按类型勾选时这里会把同类型镜像站一起选中');
    });

    test('探测捷径按 host 边界命中', () {
      final registry = BooruRegistry();
      expect(registry.scanner('https://danbooru.donmai.us/x'),
          BooruType.danbooru);
      expect(registry.scanner('https://zerochan.net.evil.com'), isNull);
    });

    test('界面占位示例不含真实站点域名', () {
      // 用户自行添加站点时，占位示例保持通用。
      const domains = [
        'donmai.us',
        'gelbooru.com',
        'safebooru.org',
        'yande.re',
        'e621.net',
        'sankakucomplex',
        'zerochan.net',
        'rule34',
        'paheal.net',
        'rule34video.com',
      ];
      final hints = [
        T.serverUrlHint,
        T.urlHint,
        T.domainHint,
      ];
      for (final hint in hints) {
        for (final domain in domains) {
          expect(hint.contains(domain), isFalse,
              reason: '提示文案里出现了站点域名：$hint');
        }
      }
    });
  });

  test('引擎默认地址可用，显式空地址仍明确抛错', () {
    final registry = BooruRegistry()
      ..register(
        BooruType.danbooru,
        () => BooruEngine(
          booru: const Danbooru(),
          repositoryFactory: (dio, {serverId}) => throw UnimplementedError(),
        ),
      );
    final dio = registry.createDio(BooruType.danbooru);
    expect(dio.options.baseUrl, kDanbooruBaseUrl);
    dio.close(force: true);
    expect(() => registry.createDio(BooruType.danbooru, baseUrl: ''),
        throwsStateError);
  });
}
