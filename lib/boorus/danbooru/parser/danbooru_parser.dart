// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/json_coerce.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/foundation/util/ugoira_decoder.dart';

class DanbooruParser {
  DanbooruParser._();

  static const String searchEndpoint = '/posts.json';
  static const String suggestEndpoint = '/tags.json';

  /// 相对路径补成绝对 URL。
  ///
  /// 空串必须原样返回空串：此前 `url.startsWith('http') ? url : '$baseUrl$url'`
  /// 会把「站点没给这个 URL」（banned/deleted/无文件帖）拼成站点首页——
  /// 于是缩略图和原图都变成一张 HTML 首页，下载下来是网页。
  static String _normalize(String url, String baseUrl) {
    if (url.isEmpty) return '';
    return url.startsWith('http') ? url : '$baseUrl$url';
  }

  static List<BooruPost> parsePosts(
    String serverId,
    String baseUrl,
    List<dynamic> json,
  ) {
    // 逐条 try/catch 丢条保页 + 宽容取值：单条 score=3.5 不该让整页搜索失败。
    return parseEach(json, (post) {
      final id = asStr(post['id']);
      final fileUrl = asStr(post['file_url']);
      final largeUrl = asStr(post['large_file_url']);
      final previewUrl = asStr(post['preview_file_url']);
      final width = asInt(post['image_width']);
      final height = asInt(post['image_height']);
      final tagString = asStr(post['tag_string']);
      final tagGeneral = asStr(post['tag_string_general']);
      final tagArtist = asStr(post['tag_string_artist']);
      final tagCharacter = asStr(post['tag_string_character']);
      final tagCopyright = asStr(post['tag_string_copyright']);
      final tagMeta = asStr(post['tag_string_meta']);
      // 四档归一：s=sensitive 并入 q，g=general 才是 UI 的「安全」。
      final rating = normalizeRatingFourTier(asStr(post['rating']));
      final score = asInt(post['score']);
      final source = asStr(post['source']);
      final uploader = asStr(post['uploader_name']);
      final parentId = asStr(post['parent_id']);
      final hasChildren = post['has_children'] == true ||
          post['has_visible_children'] == true;
      final md5 = asStr(post['md5']).trim().toLowerCase();
      final fileExt = asStr(post['file_ext']).trim().toLowerCase();

      return BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: _normalize(previewUrl, baseUrl),
        sampleUrl: _normalize(largeUrl, baseUrl),
        originalUrl: _normalize(fileUrl, baseUrl),
        tags: _split(tagString),
        tagGeneral: _split(tagGeneral),
        tagArtist: _split(tagArtist),
        tagCharacter: _split(tagCharacter),
        tagCopyright: _split(tagCopyright),
        tagMeta: _split(tagMeta),
        aspectRatio: height > 0 ? width / height : 1.0,
        width: width,
        height: height,
        rating: rating,
        score: score,
        source: asStrOrNull(source),
        postUrl: '$baseUrl/posts/$id',
        uploader: asStrOrNull(uploader),
        parentId: asStrOrNull(parentId),
        hasChildren: hasChildren,
        md5: asStrOrNull(md5),
        fileExt: asStrOrNull(fileExt),
      );
    });
  }

  /// danbooru 的标签在一个空格分隔的字符串里。
  static List<String> _split(String input) =>
      input.isEmpty ? const [] : input.split(' ');

  static List<String> parseSuggestions(List<dynamic> json) {
    return json.whereType<Map<String, dynamic>>().map((tag) {
      return asStr(tag['name']);
    }).where((name) => name.isNotEmpty).toList();
  }

  static List<PostComment> parseComments(
    List<dynamic> json, {
    required String fallbackPostId,
  }) {
    final out = <PostComment>[];
    for (final raw in json) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      if (m['is_deleted'] == true) continue;
      final body = asStr(m['body']).trim();
      if (body.isEmpty) continue;
      final creatorObj = m['creator'];
      final creator = asStr(m['creator_name']).trim().isNotEmpty
          ? asStr(m['creator_name']).trim()
          : (creatorObj is Map && asStr(creatorObj['name']).trim().isNotEmpty
              ? asStr(creatorObj['name']).trim()
              : '#${asStr(m['creator_id'])}');
      out.add(PostComment(
        id: asStr(m['id']),
        postId: asStr(m['post_id'], fallback: fallbackPostId),
        creator: creator,
        body: body,
        createdAt: DateTime.tryParse(asStr(m['created_at'])),
        score: asInt(m['score']),
      ));
    }
    return out;
  }

  /// 解析 Danbooru 单帖返回中的 Ugoira ZIP 地址与帧延迟表。
  static UgoiraMetadata? parseUgoiraMetadata(
    Map<String, dynamic> post, {
    required String baseUrl,
    String? fallbackZipUrl,
  }) {
    final mediaAsset = asMap(post['media_asset']);
    final variants = mediaAsset['variants'];
    var zipUrl = _normalize(asStr(post['file_url']), baseUrl);
    if (zipUrl.isEmpty && variants is List) {
      for (final v in variants) {
        if (v is Map && asStr(v['type']).toLowerCase() == 'original') {
          zipUrl = _normalize(asStr(v['url']), baseUrl);
          break;
        }
      }
    }
    if (zipUrl.isEmpty) zipUrl = fallbackZipUrl ?? '';
    if (zipUrl.isEmpty) return null;

    final rawDelays = post['ugoira_frame_delays'] ??
        asMap(mediaAsset['metadata'])['Ugoira:FrameDelays'];
    final frames = <UgoiraFrameSpec>[];
    if (rawDelays is List) {
      for (var i = 0; i < rawDelays.length; i++) {
        final item = rawDelays[i];
        if (item is Map) {
          final file = asStr(item['file'],
              fallback: '${i.toString().padLeft(6, '0')}.jpg');
          final delay = asInt(item['delay']);
          frames.add(UgoiraFrameSpec(
            fileName: file,
            delayMs: delay > 0 ? delay : 40,
          ));
        } else {
          final delay = asInt(item);
          frames.add(UgoiraFrameSpec(
            fileName: '${i.toString().padLeft(6, '0')}.jpg',
            delayMs: delay > 0 ? delay : 40,
          ));
        }
      }
    }
    return UgoiraMetadata(zipUrl: zipUrl, frames: frames);
  }
}
