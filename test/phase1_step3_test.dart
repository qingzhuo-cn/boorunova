import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/danbooru/danbooru_repository.dart';
import 'package:boorunova/boorus/danbooru/parser/danbooru_parser.dart';
import 'package:boorunova/boorus/e621/parser/e621_parser.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/moebooru/moebooru_repository.dart';
import 'package:boorunova/boorus/moebooru/parser/moebooru_parser.dart';
import 'package:boorunova/presentation/widgets/media/post_notes_overlay.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Parsers extract parentId and hasChildren', () {
    test('DanbooruParser extracts parent_id and has_children', () {
      final posts = DanbooruParser.parsePosts('s1', 'https://danbooru.donmai.us', [
        {
          'id': 100,
          'file_url': 'https://cdn/100.jpg',
          'large_file_url': 'https://cdn/100_s.jpg',
          'preview_file_url': 'https://cdn/100_t.jpg',
          'image_width': 1000,
          'image_height': 1200,
          'tag_string': 'artist_a 1girl',
          'rating': 'g',
          'score': 50,
          'parent_id': 90,
          'has_children': true,
        },
      ]);
      expect(posts.single.parentId, '90');
      expect(posts.single.hasChildren, isTrue);
    });

    test('MoebooruParser extracts parent_id and has_children', () {
      final posts = MoebooruParser.parsePosts('s2', [
        {
          'id': 200,
          'file_url': 'https://cdn/200.jpg',
          'sample_url': 'https://cdn/200_s.jpg',
          'preview_url': 'https://cdn/200_t.jpg',
          'width': 800,
          'height': 600,
          'tags': 'tag1',
          'rating': 's',
          'score': 20,
          'parent_id': 199,
          'has_children': false,
        },
      ]);
      expect(posts.single.parentId, '199');
      expect(posts.single.hasChildren, isFalse);
    });

    test('E621Parser extracts relationships.parent_id and has_children', () {
      final posts = E621Parser.parsePosts('s3', [
        {
          'id': 300,
          'file': {'url': 'https://cdn/300.png', 'width': 1200, 'height': 900},
          'sample': {'url': 'https://cdn/300_s.jpg'},
          'preview': {'url': 'https://cdn/300_t.jpg'},
          'tags': {'general': ['sky']},
          'rating': 's',
          'score': {'total': 88},
          'relationships': {'parent_id': 299, 'has_active_children': true},
        },
      ]);
      expect(posts.single.parentId, '299');
      expect(posts.single.hasChildren, isTrue);
    });
  });

  group('PostNote plainText & PostNotesOverlay', () {
    test('strips HTML tags and decodes common entities', () {
      const note = PostNote(
        id: '1',
        x: 10,
        y: 20,
        width: 100,
        height: 60,
        body: '<p>Hello &amp; &quot;World&quot;<br/>Line 2</p>',
      );
      expect(note.plainText, 'Hello & "World"\nLine 2');
    });

    testWidgets('PostNotesOverlay renders boxes and opens dialog on tap',
        (tester) async {
      const notes = [
        PostNote(
          id: 'n1',
          x: 100,
          y: 100,
          width: 300,
          height: 120,
          body: '<p>Translated dialogue</p>',
        ),
      ];
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: PostNotesOverlay(
                notes: notes,
                imageWidth: 1000,
                imageHeight: 1000,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Translated dialogue'), findsOneWidget);
      await tester.tap(find.text('Translated dialogue'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });
  });

  group('Danbooru & Moebooru rich metadata HTTP endpoints', () {
    late HttpServer server;

    setUp(() async {
      HttpOverrides.global = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final path = req.uri.path;
        req.response.headers.contentType = ContentType.json;
        if (path == '/posts.json' && req.uri.queryParameters['tags'] == 'parent:90') {
          req.response.write(jsonEncode([
            {
              'id': 100,
              'file_url': 'https://cdn/100.jpg',
              'large_file_url': 'https://cdn/100.jpg',
              'preview_file_url': 'https://cdn/100_t.jpg',
              'image_width': 800,
              'image_height': 800,
              'tag_string': 'a',
              'rating': 'g',
              'score': 5,
              'parent_id': 90,
            },
            {
              'id': 90,
              'file_url': 'https://cdn/90.jpg',
              'large_file_url': 'https://cdn/90.jpg',
              'preview_file_url': 'https://cdn/90_t.jpg',
              'image_width': 800,
              'image_height': 800,
              'tag_string': 'a',
              'rating': 'g',
              'score': 10,
              'has_children': true,
            },
          ]));
        } else if (path == '/notes.json') {
          req.response.write(jsonEncode([
            {
              'id': 1,
              'x': 50,
              'y': 60,
              'width': 120,
              'height': 40,
              'body': 'Note A',
              'is_active': true,
            },
            {
              'id': 2,
              'x': 50,
              'y': 60,
              'width': 120,
              'height': 40,
              'body': 'Deleted Note',
              'is_active': false,
            },
          ]));
        } else if (path == '/artists.json') {
          req.response.write(jsonEncode([
            {
              'id': 7,
              'name': 'mika_pikazo',
              'other_names': ['MikaPikaZo'],
              'urls': [
                {'url': 'https://www.pixiv.net/users/1039353', 'is_active': true},
                {'url': 'https://dead.example.com', 'is_active': false},
              ],
            },
          ]));
        } else if (path == '/note.json') {
          req.response.write(jsonEncode([
            {
              'id': 9,
              'x': 10,
              'y': 10,
              'width': 80,
              'height': 30,
              'body': 'Moe note',
              'is_active': true,
            },
          ]));
        } else {
          req.response.write('[]');
        }
        await req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('Danbooru fetches related posts sorted parent-first, notes, and artist',
        () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:${server.port}'));
      final repo = DanbooruRepository(dio: dio, serverId: 'dan');
      addTearDown(repo.dispose);

      const post = PostSummary(
        id: '100',
        serverId: 'dan',
        thumbnailUrl: '',
        sampleUrl: '',
        originalUrl: '',
        tags: ['a'],
        aspectRatio: 1,
        width: 800,
        height: 800,
        rating: 's',
        score: 5,
        parentId: '90',
      );
      final related = await repo.fetchRelatedPosts(post);
      expect(related.map((p) => p.id), ['90', '100']);

      final notes = await repo.fetchNotes('100');
      expect(notes.length, 1);
      expect(notes.single.plainText, 'Note A');

      final artist = await repo.fetchArtistProfile('mika_pikazo');
      expect(artist?.name, 'mika_pikazo');
      expect(artist?.otherNames, ['MikaPikaZo']);
      expect(artist?.urls, ['https://www.pixiv.net/users/1039353']);
    });

    test('Moebooru fetches active notes', () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:${server.port}'));
      final repo = MoebooruRepository(dio: dio, serverId: 'moe');
      addTearDown(repo.dispose);

      final notes = await repo.fetchNotes('100');
      expect(notes.length, 1);
      expect(notes.single.plainText, 'Moe note');
    });
  });
}
