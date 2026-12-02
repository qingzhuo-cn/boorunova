// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:boorunova/boorus/engine/booru_link_matcher.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/source_pack_codec.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/entitlement/entitlement_spi.dart';
import 'package:boorunova/foundation/util/diagnostic_log.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:boorunova/presentation/widgets/common/incoming_intent_coordinator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _TestEnforcingFreeSpi extends CommunityDefaultEntitlementSpi {
  @override
  bool get enforceCommercialGates => true;
}

void main() {
  group('SourcePackCodec universal importer & safe export', () {
    test('accepts schema/engine/url aliases matching README spec', () {
      const jsonText = '''
      {
        "schema": 1,
        "name": "Community Sample",
        "sources": [
          {
            "name": "Mirror A",
            "url": "https://mirror-a.example/",
            "engine": "danbooru"
          },
          {
            "name": "Mirror B",
            "baseUrl": "https://mirror-b.example",
            "booruType": "gelbooru_v2"
          }
        ]
      }
      ''';
      final pack = SourcePackCodec.decode(jsonText);
      expect(pack.version, 1);
      expect(pack.entries.length, 2);
      expect(pack.entries[0].baseUrl, 'https://mirror-a.example');
      expect(pack.entries[0].type, BooruType.danbooru);
      expect(pack.entries[1].baseUrl, 'https://mirror-b.example');
      expect(pack.entries[1].type, BooruType.gelbooruV2);
    });

    test('parses Flexbooru JSON backup by numeric protocol ID without hardcoded domains', () {
      const flexJson = '''
      {
        "boorus": [
          {"name": "Board One", "scheme": "https", "host": "board-one.example", "type": 0},
          {"name": "Board Two", "scheme": "https", "host": "board-two.example", "type": 2},
          {"name": "Board Three", "scheme": "https", "host": "board-three.example", "type": 3},
          {"name": "Board Four", "scheme": "https", "host": "board-four.example", "type": 7}
        ]
      }
      ''';
      final pack = SourcePackCodec.decode(flexJson);
      expect(pack.entries.length, 4);
      expect(pack.entries[0].type, BooruType.danbooru);
      expect(pack.entries[1].type, BooruType.moebooru);
      expect(pack.entries[2].type, BooruType.gelbooruV2);
      expect(pack.entries[3].type, BooruType.e621);
    });

    test('parses Boorusama-style JSON inside .zip backup archive', () {
      final backupJson = jsonEncode({
        'data': [
          {
            'name': 'My Board',
            'url': 'https://my-board.example',
            'booruType': 'danbooru',
          },
          {
            'name': 'DAPI Board',
            'url': 'https://dapi-board.example/index.php?page=post&s=list',
            'booruId': 999,
          },
        ],
      });
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'boorus.json',
            utf8.encode(backupJson).length,
            utf8.encode(backupJson),
          ),
        );
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive)!);

      final pack = SourcePackCodec.tryDecodeBytes(zipBytes);
      expect(pack, isNotNull);
      expect(pack!.entries.length, 2);
      expect(pack.entries[0].type, BooruType.danbooru);
      expect(pack.entries[1].type, BooruType.gelbooruV2);
    });

    test('extracts deduplicated URLs and offline path heuristics from bookmarks.html & messy text', () {
      const bookmarksHtml = '''
      <!DOCTYPE NETSCAPE-Bookmark-file-1>
      <DL><p>
        <DT><A HREF="https://moe-sample.example/post/show/12345">Moe Gallery</A>
        <DT><A HREF="https://dapi-sample.example/index.php?page=post&s=view&id=99">DAPI Board</A>
        <DT><A HREF="https://kvs-sample.example/videos/42/demo-clip/">Clip Hub</A>
        <DT><A HREF="https://github.com/qingzhuo-cn/boorunova">GitHub Repo</A>
        <DT><A HREF="https://moe-sample.example/post/show/99999">Duplicate Host</A>
      </DL><p>
      Also check https://dan-sample.example/posts/77777 and https://shimmie-sample.example/post/view/88!
      ''';

      final candidates = SourcePackCodec.extractCandidateUrls(bookmarksHtml);
      final byRoot = {for (final c in candidates) c.rootBaseUrl: c};

      expect(byRoot.containsKey('https://github.com'), isFalse);
      expect(byRoot['https://moe-sample.example']?.heuristicType, BooruType.moebooru);
      expect(byRoot['https://moe-sample.example']?.displayName, 'Moe Gallery');
      expect(byRoot['https://dapi-sample.example']?.heuristicType, BooruType.gelbooruV2);
      expect(byRoot['https://kvs-sample.example']?.heuristicType, BooruType.kvs);
      expect(byRoot['https://dan-sample.example']?.heuristicType, BooruType.danbooru);
      expect(byRoot['https://shimmie-sample.example']?.heuristicType, BooruType.shimmie2);
    });

    test('detects private/LAN URLs and wraps share code with guide header', () {
      expect(SourcePackCodec.isPrivateOrLanUrl('http://127.0.0.1:45869'), isTrue);
      expect(SourcePackCodec.isPrivateOrLanUrl('http://localhost:8080'), isTrue);
      expect(SourcePackCodec.isPrivateOrLanUrl('http://192.168.1.50:3000'), isTrue);
      expect(SourcePackCodec.isPrivateOrLanUrl('http://10.0.0.5'), isTrue);
      expect(SourcePackCodec.isPrivateOrLanUrl('http://172.16.0.9'), isTrue);
      expect(SourcePackCodec.isPrivateOrLanUrl('http://nas.local'), isTrue);
      expect(SourcePackCodec.isPrivateOrLanUrl('https://safebooru.org'), isFalse);

      final server = BooruServer.create(
        name: 'Safebooru',
        baseUrl: 'https://safebooru.org',
        type: BooruType.safebooru,
      );
      final msg = SourcePackCodec.encodeShareMessageWithGuide(
        [server],
        guideHeader: 'Open BooruNova to import:',
      );
      expect(msg.startsWith('Open BooruNova to import:\nBN1\$'), isTrue);
      final decoded = SourcePackCodec.decode(msg);
      expect(decoded.entries.single.baseUrl, 'https://safebooru.org');
    });
  });

  group('DiagnosticLog third-party host redaction', () {
    test('preserves built-in preset hosts while redacting custom hosts', () {
      const sample =
          'GET https://safebooru.org/index.php ok; err on https://custom-private-board.example/posts/123?tag=abc';
      final redacted = DiagnosticLog.redactThirdPartyHosts(sample);
      expect(redacted, contains('https://safebooru.org/index.php'));
      expect(redacted, contains('https://[custom-host]/posts/123?tag=abc'));
      expect(redacted, isNot(contains('custom-private-board.example')));
    });
  });

  group('BooruRegistry DAPI probing & URL normalization', () {
    test('normalizes arbitrary post/video URLs to root origin', () {
      expect(
        BooruRegistry.normalizeRootBaseUrl(
          'https://sample-board.example/index.php?page=post&s=view&id=123',
        ),
        'https://sample-board.example',
      );
      expect(
        BooruRegistry.normalizeRootBaseUrl('sample-board.example:8443/posts/1'),
        'https://sample-board.example:8443',
      );
    });

    test('matches gelbooruV2 XML and recognizes DAPI Missing authentication', () {
      const xmlBody =
          '<?xml version="1.0"?><posts count="1"><post id="1" file_url="https://img.example/1.jpg"/></posts>';
      expect(
        BooruRegistry.matchesProbeResponse(200, xmlBody, BooruType.gelbooruV2),
        isTrue,
      );
      expect(
        BooruRegistry.matchesProbeResponse(200, xmlBody, BooruType.rule34),
        isFalse,
      );

      const authBody = '"Missing authentication. Go to api.example for details."';
      expect(
        BooruRegistry.isDapiAuthRequiredResponse(200, authBody, BooruType.rule34),
        isTrue,
      );
      expect(
        BooruRegistry.isDapiAuthRequiredResponse(401, authBody, BooruType.gelbooruV2),
        isTrue,
      );
      expect(
        BooruRegistry.isDapiAuthRequiredResponse(200, authBody, BooruType.danbooru),
        isFalse,
      );
    });
  });

  group('IncomingIntentCoordinator BN1\$ & deep-link priority', () {
    test('routes boorunova://import and mixed text with URL + BN1\$ to importSourcePack', () {
      final server = BooruServer.create(
        name: 'Safebooru',
        baseUrl: 'https://safebooru.org',
        type: BooruType.safebooru,
      );
      final code = SourcePackCodec.encodeShareCode([server]);

      final deepLink = resolveIncomingIntent(
        IncomingIntentPayload(
          type: 'text',
          url: 'boorunova://import?code=${Uri.encodeQueryComponent(code)}',
        ),
        const [],
      );
      expect(deepLink.kind, IncomingIntentActionKind.importSourcePack);
      expect(deepLink.sourcePackRaw, code);

      final mixedText = resolveIncomingIntent(
        IncomingIntentPayload(
          type: 'text',
          text: 'https://example.org/docs\nCheck this pack: $code',
        ),
        const [],
      );
      expect(mixedText.kind, IncomingIntentActionKind.importSourcePack);
      expect(mixedText.sourcePackRaw, code);
    });
  });

  group('BooruLinkMatcher URL-path heuristic', () {
    test('infers engine & extracts post ID for unknown hosts without domain hardcoding', () {
      final dan = matchBooruPostUrlWithHeuristic(
        Uri.parse('https://unknown-dan.example/posts/54321'),
        const [],
      );
      expect(dan?.inferredType, BooruType.danbooru);
      expect(dan?.postId, '54321');
      expect(dan?.matchedServerId, isNull);

      final moe = matchBooruPostUrlWithHeuristic(
        Uri.parse('https://unknown-moe.example/post/show/98765'),
        const [],
      );
      expect(moe?.inferredType, BooruType.moebooru);
      expect(moe?.postId, '98765');

      final dapi = matchBooruPostUrlWithHeuristic(
        Uri.parse('https://unknown-dapi.example/index.php?page=post&s=view&id=112233'),
        const [],
      );
      expect(dapi?.inferredType, BooruType.gelbooruV2);
      expect(dapi?.postId, '112233');
    });
  });

  group('UserServerRepo built-in preset quota exemption', () {
    late Directory tempDir;
    late UserServerRepo repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bn_preset_quota_');
      await HiveSetup.init(dirPath: tempDir.path);
      repo = UserServerRepo();
    });

    tearDown(() async {
      await Hive.close();
      HiveSetup.resetForTest();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('8 built-in SFW presets do not consume maxRegularServers custom quota', () async {
      for (final preset in kSitePresets) {
        await repo.save(
          BooruServer.create(
            name: preset.name,
            baseUrl: preset.baseUrl,
            type: preset.type,
          ),
        );
      }
      expect(repo.getAll().length, kSitePresets.length);
      expect(repo.countCustomRegularServers(), 0);

      final customEntries = List<SourcePackEntry>.generate(
        7,
        (i) => SourcePackEntry(
          name: 'Custom $i',
          baseUrl: 'https://custom-$i.example',
          type: BooruType.danbooru,
        ),
      );
      final result = await repo.importSourcePack(
        SourcePack(entries: customEntries),
        maxRegularServers: 6,
      );
      expect(result.addedCount, 6);
      expect(result.quotaCappedCount, 1);
      expect(repo.countCustomRegularServers(), 6);
    });
  });

  group('EntitlementGate enforcement flag', () {
    tearDown(() {
      EntitlementRegistry.install(CommunityDefaultEntitlementSpi());
    });

    testWidgets('open-source default does not block when enforceCommercialGates is false', (tester) async {
      EntitlementRegistry.install(CommunityDefaultEntitlementSpi());
      expect(EntitlementRegistry.instance.enforceCommercialGates, isFalse);

      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                captured = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(await EntitlementGate.checkMultiSiteAggregate(captured), isTrue);
      expect(await EntitlementGate.checkCustomJsonOrHydrus(captured), isTrue);
      expect(EntitlementGate.effectiveBatchThreads(12), 12);
    });

    testWidgets('enforces commercial gates when SPI sets enforceCommercialGates = true', (tester) async {
      EntitlementRegistry.install(_TestEnforcingFreeSpi());
      expect(EntitlementRegistry.instance.enforceCommercialGates, isTrue);

      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                captured = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      // Batch threads clamped to Free limit (1)
      expect(EntitlementGate.effectiveBatchThreads(12), 1);
      // Keyless reverse search bypasses quota deduction
      expect(
        await EntitlementGate.checkReverseSearch(captured, consumesQuota: false),
        isTrue,
      );
      // Pro/Plus gated feature opens upgrade sheet and returns false
      final allowed = await EntitlementGate.checkMultiSiteAggregate(captured);
      await tester.pumpAndSettle();
      expect(allowed, isFalse);
    });
  });
}
