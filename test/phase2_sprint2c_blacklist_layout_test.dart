import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/tags_blocker/blacklist_rule.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/screens/blacklist/blacklist_page.dart';
import 'package:boorunova/presentation/screens/post/post_detail_page.dart';
import 'package:boorunova/presentation/widgets/common/adaptive_nav_shell.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _post(
  String id, {
  String serverId = 's1',
  List<String> tags = const ['1girl', 'sky'],
}) =>
    PostSummary(
      id: id,
      serverId: serverId,
      thumbnailUrl: 'https://example.test/thumb/$id.jpg',
      sampleUrl: 'https://example.test/sample/$id.jpg',
      originalUrl: 'https://example.test/orig/$id.jpg',
      tags: tags,
      aspectRatio: 1,
      width: 1000,
      height: 1000,
      rating: 's',
      score: 10,
    );

class _MemSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

void main() {
  group('BlacklistRule & CompiledBlacklist', () {
    test('supports combo (+), wildcard (*), exception (-), and server scope', () {
      final compiled = compileBlacklist({
        1: const BooruTag(serverId: '', name: 'ai_generated'),
        2: const BooruTag(serverId: '', name: 'cat + dog'),
        3: const BooruTag(serverId: '', name: 'guro*'),
        4: const BooruTag(serverId: '', name: 'blood + -safe'),
        5: const BooruTag(serverId: 'site_b', name: 'only_b'),
      });

      expect(isPostBlocked(_post('1', tags: const ['1girl', 'AI_GENERATED']), compiled), isTrue);
      expect(isPostBlocked(_post('2', tags: const ['cat', 'sky']), compiled), isFalse);
      expect(isPostBlocked(_post('3', tags: const ['cat', 'dog']), compiled), isTrue);
      expect(matchingBlockRules(_post('3', tags: const ['cat', 'dog']), compiled),
          contains('cat + dog'));

      expect(isPostBlocked(_post('4', tags: const ['guro_lite']), compiled), isTrue);
      expect(isPostBlocked(_post('5', tags: const ['blood', 'safe']), compiled), isFalse);
      expect(isPostBlocked(_post('6', tags: const ['blood', 'dark']), compiled), isTrue);

      expect(isPostBlocked(_post('7', serverId: 'site_a', tags: const ['only_b']), compiled),
          isFalse);
      expect(isPostBlocked(_post('8', serverId: 'site_b', tags: const ['only_b']), compiled),
          isTrue);
    });

    test('splitBlockedTagInput keeps combo rules intact while splitting spaces', () {
      expect(
        splitBlockedTagInput('cat + dog   guro*  blood + -safe'),
        ['cat+dog', 'guro*', 'blood+-safe'],
      );
      expect(
        splitBlockedTagInput('cat  dog\tfox\nbird'),
        ['cat', 'dog', 'fox', 'bird'],
      );
    });

    test('partitionPostsByBlacklist supports hide and blur modes and skips unrevealed in gallery', () {
      final compiled = compileBlacklist({
        1: const BooruTag(serverId: '', name: 'nsfw*'),
      });
      final posts = [
        _post('1', tags: const ['1girl']),
        _post('2', tags: const ['nsfw_tag']),
        _post('3', tags: const ['landscape']),
      ];

      final hidden = partitionPostsByBlacklist(posts, compiled, mode: 'hide');
      expect(hidden.visiblePosts.map((p) => p.id), ['1', '3']);
      expect(hidden.blockedRulesByKey, isEmpty);

      final blurred = partitionPostsByBlacklist(posts, compiled, mode: 'blur');
      expect(blurred.visiblePosts.map((p) => p.id), ['1', '2', '3']);
      expect(blurred.blockedRulesByKey['s1/2'], ['nsfw*']);

      // Tapping post 1 skips unrevealed blocked post 2 in viewer gallery
      final g1 = buildViewerGalleryForTap(
        visiblePosts: blurred.visiblePosts,
        tappedIndex: 0,
        blockedRulesByKey: blurred.blockedRulesByKey,
        revealedBlockedKeys: const {},
      );
      expect(g1.gallery.map((p) => p.id), ['1', '3']);
      expect(g1.index, 0);

      // Once post 2 is revealed, tapping post 1 includes post 2
      final g2 = buildViewerGalleryForTap(
        visiblePosts: blurred.visiblePosts,
        tappedIndex: 0,
        blockedRulesByKey: blurred.blockedRulesByKey,
        revealedBlockedKeys: const {'s1/2'},
      );
      expect(g2.gallery.map((p) => p.id), ['1', '2', '3']);
    });
  });

  group('Responsive layout & blur-fold UI', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('sprint2c_test');
      await HiveSetup.init(dirPath: tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      HiveSetup.resetForTest();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('responsiveGridColumns preserves phone setting and scales up on tablets', () {
      expect(responsiveGridColumns(userColumns: 2, contentWidth: 390), 2);
      expect(responsiveGridColumns(userColumns: 3, contentWidth: 679), 3);
      expect(responsiveGridColumns(userColumns: 2, contentWidth: 840), 4);
      expect(responsiveGridColumns(userColumns: 5, contentWidth: 840), 5);
      expect(responsiveGridColumns(userColumns: 3, contentWidth: 1600), maxGridColumns);
    });

    testWidgets('Timeline blur-fold peels on first tap and opens on second tap',
        (tester) async {
      final revealed = <String>{};
      final opened = <int>[];
      final post = _post('10', tags: const ['guro']);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsProvider.overrideWith(_MemSettings.new)],
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: CustomScrollView(
                  slivers: [
                    Timeline(
                      posts: [post],
                      crossAxisCount: 2,
                      blockedRulesByKey: const {
                        's1/10': ['guro'],
                      },
                      revealedBlockedKeys: revealed,
                      onRevealBlocked: (key) => setState(() => revealed.add(key)),
                      onPostTap: opened.add,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('guro'), findsOneWidget);
      expect(find.text(T.blacklistTapToReveal), findsOneWidget);

      await tester.tap(find.text(T.blacklistTapToReveal));
      await tester.pump();
      expect(revealed, contains('s1/10'));
      expect(opened, isEmpty);
      expect(find.text(T.blacklistTapToReveal), findsNothing);

      // Second tap now opens post
      await tester.tap(find.byType(GestureDetector).first);
      await tester.pump();
      expect(opened, [0]);
    });

    testWidgets('AdaptiveNavShell shows NavigationRail >= 680dp and hides < 680dp',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Widget buildApp() => MaterialApp(
            home: Scaffold(
              body: AdaptiveNavShell(
                destinations: [
                  AdaptiveNavDestination(
                    icon: Icons.favorite,
                    label: 'Favs',
                    onTap: () {},
                  ),
                  AdaptiveNavDestination(
                    icon: Icons.settings,
                    label: 'Settings',
                    onTap: () {},
                  ),
                ],
                body: const Center(child: Text('Body')),
              ),
            ),
          );

      tester.view.physicalSize = const Size(390, 800);
      await tester.pumpWidget(buildApp());
      await tester.pump();
      expect(find.byType(NavigationRail), findsNothing);

      tester.view.physicalSize = const Size(900, 600);
      await tester.pumpWidget(buildApp());
      await tester.pump();
      expect(find.byType(NavigationRail), findsOneWidget);
    });

    testWidgets('PostDetailPage renders 2-pane split layout on wide screens without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(960, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final errors = <FlutterErrorDetails>[];
      final prev = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prev);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: PostDetailPage(post: _post('99', tags: const ['1girl', 'sky'])),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(VerticalDivider), findsOneWidget);
      expect(
        errors.where((e) => e.exception.toString().contains('RenderFlex overflowed')),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });
  });
}
