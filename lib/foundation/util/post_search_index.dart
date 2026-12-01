// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

/// 本地帖子搜索索引文档：把每条收藏/历史记录抽象成统一可检索字段。
class PostSearchDocument {
  const PostSearchDocument({
    required this.key,
    required this.tags,
    required this.rating,
    required this.serverId,
    this.source,
    this.postUrl,
  });

  final String key;
  final List<String> tags;
  final String rating;
  final String serverId;
  final String? source;
  final String? postUrl;

  List<String> lowerHaystack() => <String>[
        for (final t in tags) t.toLowerCase(),
        if (source != null && source!.isNotEmpty) source!.toLowerCase(),
        if (postUrl != null && postUrl!.isNotEmpty) postUrl!.toLowerCase(),
        if (serverId.isNotEmpty) serverId.toLowerCase(),
      ];
}

/// 内存倒排 + n-gram 索引：加速 10k+ 本地收藏/历史的即时多词子串检索。
///
/// 语义与线性 `filterFavorites` 严格一致（多词 AND、任意 tag/source/postUrl/serverId
/// 大小写不敏感子串命中、保持原始列表顺序）：
/// - 3+ 字符词走 3-gram 倒排求交；
/// - 2 字符词走 2-gram 倒排；
/// - 1 字符词走 1-gram 倒排；
/// - 候选集再做精确子串复核，杜绝 n-gram 假阳性。
class PostSearchIndex<T> {
  List<T> _items = const [];
  List<PostSearchDocument> _docs = const [];
  List<List<String>> _haystacks = const [];

  final Map<String, List<int>> _trigrams = <String, List<int>>{};
  final Map<String, List<int>> _bigrams = <String, List<int>>{};
  final Map<String, List<int>> _unigrams = <String, List<int>>{};
  final Map<String, List<int>> _byRating = <String, List<int>>{};

  int get length => _items.length;

  void rebuild(
    List<T> items,
    PostSearchDocument Function(T item) extractor,
  ) {
    _items = List<T>.of(items, growable: false);
    _docs = List<PostSearchDocument>.generate(
      items.length,
      (i) => extractor(items[i]),
      growable: false,
    );
    _haystacks = List<List<String>>.generate(
      _docs.length,
      (i) => _docs[i].lowerHaystack(),
      growable: false,
    );

    _trigrams.clear();
    _bigrams.clear();
    _unigrams.clear();
    _byRating.clear();

    for (var id = 0; id < _docs.length; id++) {
      final doc = _docs[id];
      final ratingKey = doc.rating.toLowerCase();
      (_byRating[ratingKey] ??= <int>[]).add(id);

      final seen3 = <String>{};
      final seen2 = <String>{};
      final seen1 = <String>{};

      for (final text in _haystacks[id]) {
        final len = text.length;
        for (var i = 0; i < len; i++) {
          final c1 = text.substring(i, i + 1);
          if (seen1.add(c1)) {
            (_unigrams[c1] ??= <int>[]).add(id);
          }
          if (i + 2 <= len) {
            final c2 = text.substring(i, i + 2);
            if (seen2.add(c2)) {
              (_bigrams[c2] ??= <int>[]).add(id);
            }
          }
          if (i + 3 <= len) {
            final c3 = text.substring(i, i + 3);
            if (seen3.add(c3)) {
              (_trigrams[c3] ??= <int>[]).add(id);
            }
          }
        }
      }
    }
  }

  /// 按查询词、评级、集合白名单与自定义谓词检索，结果保持原始顺序。
  List<T> search({
    String query = '',
    String? rating,
    Set<String>? allowedKeys,
    bool Function(T item)? predicate,
  }) {
    if (_items.isEmpty) return const [];

    final ratingFilter = (rating ?? '').trim().toLowerCase();
    final filterByRating = ratingFilter.isNotEmpty && ratingFilter != 'all';
    final tokens = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    if (tokens.isEmpty) {
      final sourceIds = filterByRating
          ? (_byRating[ratingFilter] ?? const <int>[])
          : null;
      final out = <T>[];
      if (sourceIds != null) {
        for (final id in sourceIds) {
          if (allowedKeys != null && !allowedKeys.contains(_docs[id].key)) {
            continue;
          }
          final item = _items[id];
          if (predicate != null && !predicate(item)) continue;
          out.add(item);
        }
      } else {
        for (var id = 0; id < _items.length; id++) {
          if (allowedKeys != null && !allowedKeys.contains(_docs[id].key)) {
            continue;
          }
          final item = _items[id];
          if (predicate != null && !predicate(item)) continue;
          out.add(item);
        }
      }
      return out;
    }

    // 为所有词收集倒排列表，并按列表长度从小到大求交集，最小化遍历开销。
    final postings = <List<int>>[];
    if (filterByRating) {
      final ratingIds = _byRating[ratingFilter];
      if (ratingIds == null || ratingIds.isEmpty) return const [];
      postings.add(ratingIds);
    }

    for (final token in tokens) {
      if (token.length >= 3) {
        final seen = <String>{};
        for (var i = 0; i <= token.length - 3; i++) {
          final gram = token.substring(i, i + 3);
          if (!seen.add(gram)) continue;
          final list = _trigrams[gram];
          if (list == null || list.isEmpty) return const [];
          postings.add(list);
        }
      } else if (token.length == 2) {
        final list = _bigrams[token];
        if (list == null || list.isEmpty) return const [];
        postings.add(list);
      } else {
        final list = _unigrams[token];
        if (list == null || list.isEmpty) return const [];
        postings.add(list);
      }
    }

    postings.sort((a, b) => a.length.compareTo(b.length));
    var candidates = postings.first;
    for (var i = 1; i < postings.length; i++) {
      candidates = _intersectSorted(candidates, postings[i]);
      if (candidates.isEmpty) return const [];
    }

    final out = <T>[];
    for (final id in candidates) {
      if (allowedKeys != null && !allowedKeys.contains(_docs[id].key)) {
        continue;
      }
      final haystack = _haystacks[id];
      var allMatched = true;
      for (final token in tokens) {
        var found = false;
        for (final field in haystack) {
          if (field.contains(token)) {
            found = true;
            break;
          }
        }
        if (!found) {
          allMatched = false;
          break;
        }
      }
      if (!allMatched) continue;
      final item = _items[id];
      if (predicate != null && !predicate(item)) continue;
      out.add(item);
    }
    return out;
  }

  /// 两个严格升序文档 ID 列表求交集（O(min + max)，且天然保持原顺序）。
  static List<int> _intersectSorted(List<int> a, List<int> b) {
    final result = <int>[];
    var i = 0;
    var j = 0;
    while (i < a.length && j < b.length) {
      final av = a[i];
      final bv = b[j];
      if (av == bv) {
        result.add(av);
        i++;
        j++;
      } else if (av < bv) {
        i++;
      } else {
        j++;
      }
    }
    return result;
  }
}
