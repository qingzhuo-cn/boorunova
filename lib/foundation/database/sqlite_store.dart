// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

/// SQLite 引擎运行统计快照（供设置页/存储诊断展示）。
@immutable
class SqliteStoreStats {
  const SqliteStoreStats({
    required this.active,
    required this.sqliteVersion,
    required this.fts5Enabled,
    required this.trigramEnabled,
    required this.favoritesCount,
    required this.historyCount,
    required this.customTagsCount,
    required this.dbBytes,
  });

  final bool active;
  final String sqliteVersion;
  final bool fts5Enabled;
  final bool trigramEnabled;
  final int favoritesCount;
  final int historyCount;
  final int customTagsCount;
  final int dbBytes;
}

/// 嵌入式 SQLite3 + FTS5 本地存储与全文检索引擎（Android arm64 + 跨端通用）。
///
/// 专为承载十万级本地收藏、浏览历史与数十万级中日韩离线标签词典而设计：
/// - 开启 WAL 并发日志与 `synchronous = NORMAL`，显著降低写入抖动；
/// - 内建 FTS5 全文虚拟表（标签词典优先启用 `trigram` 分词以毫秒级命中 CJK 子串）；
/// - 若在缺少本地 `sqlite3.dll` 的受限桌面测试环境运行，初始化安全降级为未开启状态，
///   上层仓库无缝回落至 Hive，绝不崩溃。
class BooruSqliteDatabase {
  BooruSqliteDatabase._();

  static const String dbFileName = 'boorunova_fts.sqlite';

  static Database? _db;
  static String _dbPath = '';
  static bool _fts5Enabled = false;
  static bool _trigramEnabled = false;
  static String _sqliteVersion = '';

  static bool get isOpen => _db != null;
  static bool get fts5Enabled => _fts5Enabled;
  static bool get trigramEnabled => _trigramEnabled;
  static String get dbPath => _dbPath;

  /// 初始化磁盘 SQLite 数据库；传入 [inMemory] = true 仅供单元测试。
  static bool init({String? dirPath, bool inMemory = false}) {
    close();
    try {
      final Database db;
      if (inMemory) {
        db = sqlite3.openInMemory();
        _dbPath = ':memory:';
      } else {
        final clean = dirPath?.trim() ?? '';
        if (clean.isEmpty) return false;
        _dbPath = '$clean${Platform.pathSeparator}$dbFileName';
        db = sqlite3.open(_dbPath);
      }
      _configureAndMigrate(db);
      _db = db;
      return true;
    } catch (e) {
      debugPrint('BooruSqliteDatabase: fallback to Hive ($e)');
      _db = null;
      _dbPath = '';
      _fts5Enabled = false;
      _trigramEnabled = false;
      return false;
    }
  }

  static void close() {
    final old = _db;
    _db = null;
    _dbPath = '';
    _fts5Enabled = false;
    _trigramEnabled = false;
    try {
      old?.dispose();
    } catch (_) {}
  }

  static void _configureAndMigrate(Database db) {
    final vRow = db.select('SELECT sqlite_version() AS v;');
    _sqliteVersion = vRow.isNotEmpty ? (vRow.first['v']?.toString() ?? '') : '';

    if (_dbPath != ':memory:') {
      db.execute('PRAGMA journal_mode = WAL;');
    }
    db.execute('PRAGMA synchronous = NORMAL;');
    db.execute('PRAGMA temp_store = MEMORY;');
    db.execute('PRAGMA cache_size = -8000;'); // ~8MB page cache

    db.execute('''
      CREATE TABLE IF NOT EXISTS meta (
        k TEXT PRIMARY KEY,
        v TEXT NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS favorites (
        key TEXT PRIMARY KEY,
        server_id TEXT NOT NULL,
        post_id TEXT NOT NULL,
        rating TEXT NOT NULL,
        score INTEGER NOT NULL DEFAULT 0,
        width INTEGER NOT NULL DEFAULT 0,
        height INTEGER NOT NULL DEFAULT 0,
        is_video INTEGER NOT NULL DEFAULT 0,
        tags_text TEXT NOT NULL DEFAULT '',
        source TEXT NOT NULL DEFAULT '',
        post_url TEXT NOT NULL DEFAULT '',
        payload_json TEXT NOT NULL,
        order_seq INTEGER NOT NULL DEFAULT 0
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_fav_order ON favorites(order_seq DESC);',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_fav_rating ON favorites(rating);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS history (
        key TEXT PRIMARY KEY,
        server_id TEXT NOT NULL,
        post_id TEXT NOT NULL,
        rating TEXT NOT NULL,
        viewed_at_ms INTEGER NOT NULL,
        tags_text TEXT NOT NULL DEFAULT '',
        payload_json TEXT NOT NULL,
        order_seq INTEGER NOT NULL DEFAULT 0
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_hist_order ON history(order_seq DESC);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS tag_dict (
        tag TEXT PRIMARY KEY,
        zh TEXT NOT NULL DEFAULT '',
        ja TEXT NOT NULL DEFAULT '',
        ko TEXT NOT NULL DEFAULT '',
        is_custom INTEGER NOT NULL DEFAULT 1
      );
    ''');

    // FTS5 虚拟表探测与初始化
    try {
      db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS favorites_fts USING fts5(
          key UNINDEXED,
          tags_text,
          source,
          post_url,
          tokenize = 'unicode61 remove_diacritics 0'
        );
      ''');
      db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS history_fts USING fts5(
          key UNINDEXED,
          tags_text,
          tokenize = 'unicode61 remove_diacritics 0'
        );
      ''');
      _fts5Enabled = true;
    } catch (_) {
      _fts5Enabled = false;
    }

    if (_fts5Enabled) {
      try {
        db.execute('''
          CREATE VIRTUAL TABLE IF NOT EXISTS tag_dict_fts USING fts5(
            tag,
            zh,
            ja,
            ko,
            tokenize = 'trigram'
          );
        ''');
        _trigramEnabled = true;
      } catch (_) {
        _trigramEnabled = false;
        try {
          db.execute('''
            CREATE VIRTUAL TABLE IF NOT EXISTS tag_dict_fts USING fts5(
              tag,
              zh,
              ja,
              ko,
              tokenize = 'unicode61 remove_diacritics 0'
            );
          ''');
        } catch (_) {}
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 元数据标记（幂等一次性 Hive → SQLite 迁移）
  // ---------------------------------------------------------------------------

  static String? getMeta(String key) {
    final db = _db;
    if (db == null) return null;
    final rows = db.select('SELECT v FROM meta WHERE k = ?;', [key]);
    return rows.isEmpty ? null : rows.first['v']?.toString();
  }

  static void setMeta(String key, String value) {
    final db = _db;
    if (db == null) return;
    db.execute(
      'INSERT OR REPLACE INTO meta(k, v) VALUES(?, ?);',
      [key, value],
    );
  }

  // ---------------------------------------------------------------------------
  // 收藏表（Favorites + FTS5）
  // ---------------------------------------------------------------------------

  /// 在单事务中用全量快照覆盖同步收藏表（供首次 Hive 迁移、批量导入、全量清空）。
  static void replaceAllFavorites(List<Map<String, dynamic>> orderedNewestFirst) {
    final db = _db;
    if (db == null) return;
    db.execute('BEGIN IMMEDIATE;');
    try {
      db.execute('DELETE FROM favorites;');
      if (_fts5Enabled) db.execute('DELETE FROM favorites_fts;');
      final insertStmt = db.prepare('''
        INSERT OR REPLACE INTO favorites(
          key, server_id, post_id, rating, score, width, height, is_video,
          tags_text, source, post_url, payload_json, order_seq
        ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''');
      final ftsStmt = _fts5Enabled
          ? db.prepare(
              'INSERT INTO favorites_fts(key, tags_text, source, post_url) VALUES(?, ?, ?, ?);',
            )
          : null;
      try {
        final total = orderedNewestFirst.length;
        for (var i = 0; i < total; i++) {
          final m = orderedNewestFirst[i];
          final id = '${m['id'] ?? ''}';
          final sid = '${m['serverId'] ?? ''}';
          final key = '$sid|$id';
          final tags = _tagsTextFromJson(m['tags']);
          final source = m['source']?.toString() ?? '';
          final postUrl = m['postUrl']?.toString() ?? '';
          final seq = total - i;
          insertStmt.execute([
            key,
            sid,
            id,
            (m['rating']?.toString() ?? 'q').toLowerCase(),
            (m['score'] as num?)?.toInt() ?? 0,
            (m['width'] as num?)?.toInt() ?? 0,
            (m['height'] as num?)?.toInt() ?? 0,
            m['isVideo'] == true ? 1 : 0,
            tags,
            source,
            postUrl,
            jsonEncode(m),
            seq,
          ]);
          ftsStmt?.execute([key, tags, source, postUrl]);
        }
      } finally {
        insertStmt.dispose();
        ftsStmt?.dispose();
      }
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  /// 读取收藏表（按 `order_seq DESC` 保持最新在前）。
  static List<Map<String, dynamic>> readAllFavorites() {
    final db = _db;
    if (db == null) return const [];
    final rows = db.select(
      'SELECT payload_json FROM favorites ORDER BY order_seq DESC;',
    );
    return _decodePayloadRows(rows);
  }

  /// 使用 SQLite + FTS5 毫秒级检索收藏（支持多关键词、评级过滤、画集键集合过滤）。
  static List<Map<String, dynamic>> searchFavorites({
    String query = '',
    String? rating,
    Set<String>? allowedKeys,
  }) {
    final db = _db;
    if (db == null) return const [];
    final tokens = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final where = <String>[];
    final args = <Object?>[];

    if (rating != null && rating.isNotEmpty && rating != 'all') {
      where.add('f.rating = ?');
      args.add(rating.toLowerCase());
    }

    String fromClause = 'favorites f';
    if (tokens.isNotEmpty) {
      final ftsTokens = <String>[];
      final likeTokens = <String>[];
      for (final tok in tokens) {
        final safe = tok.replaceAll('"', '');
        if (_fts5Enabled && _isAsciiWordToken(safe)) {
          ftsTokens.add('"$safe"*');
        } else {
          likeTokens.add(tok);
        }
      }
      if (ftsTokens.isNotEmpty) {
        fromClause = 'favorites f JOIN favorites_fts fts ON f.key = fts.key';
        where.add('favorites_fts MATCH ?');
        args.add(ftsTokens.join(' AND '));
      }
      for (final tok in likeTokens) {
        where.add(
          '(LOWER(f.tags_text) LIKE ? OR LOWER(f.source) LIKE ? OR LOWER(f.post_url) LIKE ?)',
        );
        final pattern = '%$tok%';
        args
          ..add(pattern)
          ..add(pattern)
          ..add(pattern);
      }
    }

    final sql = StringBuffer('SELECT f.key, f.payload_json FROM $fromClause');
    if (where.isNotEmpty) {
      sql.write(' WHERE ${where.join(' AND ')}');
    }
    sql.write(' ORDER BY f.order_seq DESC;');

    final rows = db.select(sql.toString(), args);
    final out = <Map<String, dynamic>>[];
    for (final row in rows) {
      final key = row['key']?.toString() ?? '';
      if (allowedKeys != null && !allowedKeys.contains(key)) continue;
      final raw = row['payload_json']?.toString();
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) out.add(Map<String, dynamic>.from(decoded));
      } catch (_) {}
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // 历史表（History + FTS5）
  // ---------------------------------------------------------------------------

  static void replaceAllHistory(List<Map<String, dynamic>> orderedNewestFirst) {
    final db = _db;
    if (db == null) return;
    db.execute('BEGIN IMMEDIATE;');
    try {
      db.execute('DELETE FROM history;');
      if (_fts5Enabled) db.execute('DELETE FROM history_fts;');
      final insertStmt = db.prepare('''
        INSERT OR REPLACE INTO history(
          key, server_id, post_id, rating, viewed_at_ms, tags_text, payload_json, order_seq
        ) VALUES(?, ?, ?, ?, ?, ?, ?, ?);
      ''');
      final ftsStmt = _fts5Enabled
          ? db.prepare('INSERT INTO history_fts(key, tags_text) VALUES(?, ?);')
          : null;
      try {
        final total = orderedNewestFirst.length;
        for (var i = 0; i < total; i++) {
          final m = orderedNewestFirst[i];
          final id = '${m['postId'] ?? ''}';
          final sid = '${m['serverId'] ?? ''}';
          final key = '$sid|$id';
          final tags = _tagsTextFromJson(m['tags']);
          final viewedAt =
              DateTime.tryParse(m['viewedAt']?.toString() ?? '')?.millisecondsSinceEpoch ??
                  0;
          insertStmt.execute([
            key,
            sid,
            id,
            (m['rating']?.toString() ?? 'q').toLowerCase(),
            viewedAt,
            tags,
            jsonEncode(m),
            total - i,
          ]);
          ftsStmt?.execute([key, tags]);
        }
      } finally {
        insertStmt.dispose();
        ftsStmt?.dispose();
      }
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  static List<Map<String, dynamic>> searchHistory({
    String query = '',
    String? rating,
  }) {
    final db = _db;
    if (db == null) return const [];
    final tokens = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final where = <String>[];
    final args = <Object?>[];

    if (rating != null && rating.isNotEmpty && rating != 'all') {
      where.add('h.rating = ?');
      args.add(rating.toLowerCase());
    }

    String fromClause = 'history h';
    if (tokens.isNotEmpty) {
      final ftsTokens = <String>[];
      final likeTokens = <String>[];
      for (final tok in tokens) {
        final safe = tok.replaceAll('"', '');
        if (_fts5Enabled && _isAsciiWordToken(safe)) {
          ftsTokens.add('"$safe"*');
        } else {
          likeTokens.add(tok);
        }
      }
      if (ftsTokens.isNotEmpty) {
        fromClause = 'history h JOIN history_fts fts ON h.key = fts.key';
        where.add('history_fts MATCH ?');
        args.add(ftsTokens.join(' AND '));
      }
      for (final tok in likeTokens) {
        where.add('LOWER(h.tags_text) LIKE ?');
        args.add('%$tok%');
      }
    }

    final sql = StringBuffer('SELECT h.payload_json FROM $fromClause');
    if (where.isNotEmpty) sql.write(' WHERE ${where.join(' AND ')}');
    sql.write(' ORDER BY h.order_seq DESC;');

    return _decodePayloadRows(db.select(sql.toString(), args));
  }

  // ---------------------------------------------------------------------------
  // 离线多语种标签词典表（支持 30 万级词条 FTS5 检索）
  // ---------------------------------------------------------------------------

  /// 批量写入自定义/导入标签词条（单事务提交，十万级导入无需常驻 Dart 堆内存）。
  static void upsertCustomTagDict(
    Map<String, ({String zh, String ja, String ko})> entries, {
    bool clearExisting = false,
  }) {
    final db = _db;
    if (db == null) return;
    db.execute('BEGIN IMMEDIATE;');
    try {
      if (clearExisting) {
        db.execute('DELETE FROM tag_dict;');
        if (_fts5Enabled) db.execute('DELETE FROM tag_dict_fts;');
      }
      final delFts = _fts5Enabled
          ? db.prepare('DELETE FROM tag_dict_fts WHERE tag = ?;')
          : null;
      final upsert = db.prepare('''
        INSERT OR REPLACE INTO tag_dict(tag, zh, ja, ko, is_custom)
        VALUES(?, ?, ?, ?, 1);
      ''');
      final insFts = _fts5Enabled
          ? db.prepare(
              'INSERT INTO tag_dict_fts(tag, zh, ja, ko) VALUES(?, ?, ?, ?);',
            )
          : null;
      try {
        entries.forEach((tag, v) {
          final cleanTag = tag.trim().toLowerCase();
          if (cleanTag.isEmpty) return;
          upsert.execute([cleanTag, v.zh, v.ja, v.ko]);
          if (delFts != null && insFts != null) {
            if (!clearExisting) delFts.execute([cleanTag]);
            insFts.execute([cleanTag, v.zh, v.ja, v.ko]);
          }
        });
      } finally {
        delFts?.dispose();
        upsert.dispose();
        insFts?.dispose();
      }
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  static void deleteCustomTag(String tag) {
    final db = _db;
    if (db == null) return;
    final clean = tag.trim().toLowerCase();
    if (clean.isEmpty) return;
    db.execute('DELETE FROM tag_dict WHERE tag = ?;', [clean]);
    if (_fts5Enabled) {
      db.execute('DELETE FROM tag_dict_fts WHERE tag = ?;', [clean]);
    }
  }

  /// 在 SQLite 标签词典中执行 FTS5（trigram / prefix）或精确子串检索。
  static List<({String tag, String zh, String ja, String ko})> searchCustomTags(
    String query, {
    int limit = 30,
  }) {
    final db = _db;
    if (db == null) return const [];
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final cap = limit.clamp(1, 200);

    ResultSet rows;
    if (_fts5Enabled && _trigramEnabled && q.length >= 3) {
      final safe = q.replaceAll('"', '');
      rows = db.select(
        '''
        SELECT d.tag, d.zh, d.ja, d.ko
        FROM tag_dict d
        JOIN tag_dict_fts f ON d.tag = f.tag
        WHERE tag_dict_fts MATCH ?
        LIMIT ?;
        ''',
        ['"$safe"', cap],
      );
    } else {
      final like = '%$q%';
      rows = db.select(
        '''
        SELECT tag, zh, ja, ko FROM tag_dict
        WHERE tag LIKE ? OR LOWER(zh) LIKE ? OR LOWER(ja) LIKE ? OR LOWER(ko) LIKE ?
        ORDER BY CASE WHEN tag = ? THEN 0 WHEN tag LIKE ? THEN 1 ELSE 2 END, length(tag) ASC
        LIMIT ?;
        ''',
        [like, like, like, like, q, '$q%', cap],
      );
    }
    return [
      for (final r in rows)
        (
          tag: r['tag']?.toString() ?? '',
          zh: r['zh']?.toString() ?? '',
          ja: r['ja']?.toString() ?? '',
          ko: r['ko']?.toString() ?? '',
        ),
    ];
  }

  static int customTagCount() {
    final db = _db;
    if (db == null) return 0;
    final rows = db.select('SELECT COUNT(*) AS c FROM tag_dict;');
    return rows.isEmpty ? 0 : (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  static SqliteStoreStats stats() {
    final db = _db;
    if (db == null) {
      return const SqliteStoreStats(
        active: false,
        sqliteVersion: '',
        fts5Enabled: false,
        trigramEnabled: false,
        favoritesCount: 0,
        historyCount: 0,
        customTagsCount: 0,
        dbBytes: 0,
      );
    }
    int countTable(String table) {
      final r = db.select('SELECT COUNT(*) AS c FROM $table;');
      return r.isEmpty ? 0 : (r.first['c'] as num?)?.toInt() ?? 0;
    }

    var bytes = 0;
    if (_dbPath.isNotEmpty && _dbPath != ':memory:') {
      for (final suffix in const ['', '-wal', '-shm']) {
        final f = File('$_dbPath$suffix');
        if (f.existsSync()) {
          try {
            bytes += f.lengthSync();
          } catch (_) {}
        }
      }
    }
    return SqliteStoreStats(
      active: true,
      sqliteVersion: _sqliteVersion,
      fts5Enabled: _fts5Enabled,
      trigramEnabled: _trigramEnabled,
      favoritesCount: countTable('favorites'),
      historyCount: countTable('history'),
      customTagsCount: countTable('tag_dict'),
      dbBytes: bytes,
    );
  }

  static String _tagsTextFromJson(Object? raw) {
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).join(' ');
    }
    return raw?.toString() ?? '';
  }

  static bool _isAsciiWordToken(String s) =>
      s.isNotEmpty && RegExp(r'^[a-z0-9_]+$').hasMatch(s);

  static List<Map<String, dynamic>> _decodePayloadRows(ResultSet rows) {
    final out = <Map<String, dynamic>>[];
    for (final row in rows) {
      final raw = row['payload_json']?.toString();
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) out.add(Map<String, dynamic>.from(decoded));
      } catch (_) {}
    }
    return out;
  }
}
