import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/data/repository/server/source_pack_codec.dart';
import 'package:boorunova/foundation/entitlement/entitlement_spi.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/host_rate_limiter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SourcePackCodec & BN1\$ 防吞评口令', () {
    test('往返编解码剥离凭据并从聊天文案中提取口令', () {
      final servers = [
        BooruServer.create(
          name: 'Safebooru',
          baseUrl: 'https://safebooru.org/',
          type: BooruType.safebooru,
          login: 'secret_user',
          apiKey: 'secret_key_12345',
        ),
        BooruServer.create(
          name: 'Sakugabooru',
          baseUrl: 'https://sakugabooru.com',
          type: BooruType.moebooru,
        ),
      ];

      final code = SourcePackCodec.encodeShareCode(servers);
      expect(code.startsWith('BN1\$'), isTrue);
      // 口令里绝不含明文域名或密钥
      expect(code.contains('safebooru'), isFalse);
      expect(code.contains('secret_key_12345'), isFalse);

      final wrappedMessage = '推荐一个本地看图参考工具，复制整段进软件自动导入：$code 亲测好用！';
      final extracted = SourcePackCodec.extractShareCode(wrappedMessage);
      expect(extracted, code);

      final decoded = SourcePackCodec.decode(wrappedMessage);
      expect(decoded.entries, hasLength(2));
      expect(decoded.entries[0].baseUrl, 'https://safebooru.org');
      expect(decoded.entries[1].type, BooruType.moebooru);

      final jsonText = SourcePackCodec.encodeJson(servers);
      expect(jsonText.contains('secret_key_12345'), isFalse);
      expect(SourcePackCodec.decode(jsonText).entries, hasLength(2));
    });

    test('订阅 URL 识别与非法输入拦截', () {
      expect(
        SourcePackCodec.tryParseRemoteSubscriptionUrl(
          'https://cdn.jsdelivr.net/gh/demo/boorunova-sources@main/index.json',
        ),
        isNotNull,
      );
      expect(SourcePackCodec.tryParseRemoteSubscriptionUrl('not a url'), isNull);
      expect(() => SourcePackCodec.decode('invalid payload'), throwsFormatException);
    });
  });

  group('单站点防封策略（ServerPreferences + 智能 UA + 代理 + 礼貌并发限流）', () {
    test('ServerPreferences JSON 往返与隐式过滤词去重合并', () {
      const prefs = ServerPreferences(
        visibleRating: 's',
        uaMode: 'custom',
        customUserAgent: 'MyBrowser/1.0\r\nInjected: bad',
        customHeaders: {'X-Test': 'ok'},
        proxyOverride: 'custom',
        customProxyUrl: 'socks5://127.0.0.1:10808',
        pageLimit: 60,
        implicitTags: '-ai_generated score:>10',
      );
      final restored = ServerPreferences.fromJson(prefs.toJson());
      expect(restored.uaMode, 'custom');
      expect(restored.customUserAgent.contains('\n'), isFalse);
      expect(restored.proxyOverride, 'custom');
      expect(restored.pageLimit, 60);
      expect(
        restored.mergeImplicitTags('1girl -ai_generated'),
        '1girl -ai_generated score:>10',
      );

      final parsedProxy = DioFactory.resolveProxyOverride(restored);
      expect(parsedProxy?.isSocks5, isTrue);
      expect(parsedProxy?.port, 10808);
      expect(
        DioFactory.resolveProxyOverride(
          const ServerPreferences(proxyOverride: 'direct'),
        )?.isActive,
        isFalse,
      );
    });

    test('智能分流 UA：公开 API 走客户端标识，网页/流媒体引擎走 Chrome 浏览器标识', () {
      expect(
        DioFactory.resolveUserAgentForEngine(BooruType.e621),
        startsWith('BooruNova/'),
      );
      expect(
        DioFactory.resolveUserAgentForEngine(BooruType.kvs),
        DioFactory.browserUserAgent,
      );
      expect(
        DioFactory.resolveUserAgentForEngine(BooruType.sankaku),
        DioFactory.browserUserAgent,
      );
      expect(
        DioFactory.resolveUserAgentForEngine(
          BooruType.kvs,
          const ServerPreferences(uaMode: 'app'),
        ),
        startsWith('BooruNova/'),
      );
      expect(
        DioFactory.resolveUserAgentForEngine(
          BooruType.e621,
          const ServerPreferences(
            uaMode: 'custom',
            customUserAgent: 'CustomAgent/9.9',
          ),
        ),
        'CustomAgent/9.9',
      );
    });

    test('HostRateLimiter 外网单域名严格限制并发为 2 且回环不阻塞', () async {
      final limiter = HostRateLimiter(
        hostIntervals: const {},
        defaultExternalInterval: Duration.zero,
        maxConcurrentPerHost: 2,
      );

      await limiter.acquire('media.example.org');
      await limiter.acquire('media.example.org');

      var thirdEntered = false;
      final third = limiter.acquire('media.example.org').then((_) {
        thirdEntered = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(thirdEntered, isFalse);

      limiter.release('media.example.org');
      await third.timeout(const Duration(seconds: 1));
      expect(thirdEntered, isTrue);

      limiter.release('media.example.org');
      limiter.release('media.example.org');
    });
  });

  group('EntitlementProviderSpi 三档刻度与防改系统时间', () {
    test('Free / Plus / Pro 配额刻度符合方案设计', () {
      expect(EntitlementQuotas.communityFree.dailyOriginalImageDownloads, 30);
      expect(EntitlementQuotas.communityFree.dailyVideoAndGifDownloads, 2);
      expect(EntitlementQuotas.communityFree.dailyStreamingSitePlays, 3);
      expect(EntitlementQuotas.communityFree.maxFavorites, 2000);
      expect(EntitlementQuotas.communityFree.maxRegularSites, 6);
      expect(EntitlementQuotas.communityFree.maxStreamingSites, 1);

      expect(EntitlementQuotas.plusStarlight.dailyOriginalImageDownloads, 250);
      expect(EntitlementQuotas.plusStarlight.dailyVideoAndGifDownloads, 20);
      expect(EntitlementQuotas.plusStarlight.dailyStreamingSitePlays, isNull);
      expect(EntitlementQuotas.plusStarlight.maxFavorites, 20000);
      expect(EntitlementQuotas.plusStarlight.allowBatchImageDownload, isTrue);
      expect(EntitlementQuotas.plusStarlight.allowDualPinVault, isFalse);

      expect(EntitlementQuotas.proSupernova.dailyOriginalImageDownloads, isNull);
      expect(EntitlementQuotas.proSupernova.dailyVideoAndGifDownloads, isNull);
      expect(EntitlementQuotas.proSupernova.allowBatchVideoDownload, isTrue);
      expect(EntitlementQuotas.proSupernova.allowDualPinVault, isTrue);
      expect(EntitlementQuotas.proSupernova.allowSupernovaHoloAndShaderFx, isTrue);
    });

    test('CommunityDefaultEntitlementSpi 接收权威 HTTP Date 高水位防倒拨时钟', () async {
      final spi = CommunityDefaultEntitlementSpi();
      spi.observeAuthoritativeHttpDate(DateTime.utc(2099, 12, 31, 12, 0));

      final first = await spi.checkAndConsume(QuotaAction.videoOrGifDownload);
      final second = await spi.checkAndConsume(QuotaAction.videoOrGifDownload);
      final third = await spi.checkAndConsume(QuotaAction.videoOrGifDownload);
      expect(first.allowed, isTrue);
      expect(second.allowed, isTrue);
      expect(third.allowed, isFalse);
      expect(third.usedToday, 2);
      expect(third.dailyLimit, 2);

      // 即使输入更早的日期也不会清空配额
      spi.observeAuthoritativeHttpDate(DateTime.utc(2020, 1, 1));
      final stillBlocked =
          await spi.checkAndConsume(QuotaAction.videoOrGifDownload);
      expect(stillBlocked.allowed, isFalse);

      // 真实跨到新一天才自动重置
      spi.observeAuthoritativeHttpDate(DateTime.utc(2100, 1, 1, 0, 5));
      final nextDay = await spi.checkAndConsume(QuotaAction.videoOrGifDownload);
      expect(nextDay.allowed, isTrue);
      expect(nextDay.usedToday, 1);
    });
  });
}
