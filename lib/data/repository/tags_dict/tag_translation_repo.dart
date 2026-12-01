// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/sqlite_store.dart';
import 'package:boorunova/foundation/util/json_safe.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

final tagTranslationRepoProvider = Provider<TagTranslationRepo>((ref) {
  return TagTranslationRepo();
});

/// 一条多语种标签词典记录（英文标准标签 ↔ 中/日/韩译名）。
class TagTranslationEntry {
  const TagTranslationEntry({
    required this.tag,
    this.zh = '',
    this.ja = '',
    this.ko = '',
  });

  final String tag;
  final String zh;
  final String ja;
  final String ko;

  String localizedFor(String localeCode) {
    switch (localeCode) {
      case 'ja':
        return ja.isNotEmpty ? ja : zh;
      case 'ko':
        return ko.isNotEmpty ? ko : zh;
      case 'en':
        return '';
      default:
        return zh.isNotEmpty ? zh : ja;
    }
  }
}

/// 离线多语种标签词典：内置高频核心词表 + 支持导入社区 CSV / JSON 扩展词库。
class TagTranslationRepo {
  static const String _customKey = 'custom_tag_dict_v1';

  static Box? _cacheBox;
  static Map<String, TagTranslationEntry>? _mergedCache;
  static Set<String> _customTags = <String>{};
  static List<TagTranslationEntry>? _entriesList;
  static Map<String, List<int>>? _bigramBuckets;
  static Map<String, List<int>>? _unigramBuckets;
  static int _customCount = 0;

  static void _rebuildSearchBuckets(Map<String, TagTranslationEntry> map) {
    final entries = map.values.toList(growable: false);
    final bigrams = <String, List<int>>{};
    final unigrams = <String, List<int>>{};
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final seen2 = <String>{};
      final seen1 = <String>{};
      for (final raw in [e.tag, e.zh, e.ja, e.ko]) {
        if (raw.isEmpty) continue;
        final lower = raw.toLowerCase();
        for (var j = 0; j < lower.length; j++) {
          final c1 = lower.substring(j, j + 1);
          if (seen1.add(c1)) (unigrams[c1] ??= <int>[]).add(i);
          if (j + 2 <= lower.length) {
            final c2 = lower.substring(j, j + 2);
            if (seen2.add(c2)) (bigrams[c2] ??= <int>[]).add(i);
          }
        }
      }
    }
    _entriesList = entries;
    _bigramBuckets = bigrams;
    _unigramBuckets = unigrams;
  }

  static Map<String, TagTranslationEntry> _ensureLoaded() {
    Box? box;
    try {
      box = HiveSetup.settingsBox;
    } catch (_) {
      box = null;
    }
    if (_mergedCache != null && identical(_cacheBox, box)) {
      return _mergedCache!;
    }
    _cacheBox = box;
    final map = <String, TagTranslationEntry>{
      for (final e in _builtinEntries) e.tag: e,
    };
    _customCount = 0;
    final customTags = <String>{};
    if (box != null) {
      final raw = asStringOrNull(box.get(_customKey));
      if (raw != null && raw.isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              final key = entry.key.toString().trim().toLowerCase();
              if (key.isEmpty) continue;
              final val = entry.value;
              if (val is String && val.trim().isNotEmpty) {
                map[key] = TagTranslationEntry(tag: key, zh: val.trim());
                customTags.add(key);
                _customCount++;
              } else if (val is Map) {
                final zh = val['zh']?.toString().trim() ?? '';
                final ja = val['ja']?.toString().trim() ?? '';
                final ko = val['ko']?.toString().trim() ?? '';
                if (zh.isNotEmpty || ja.isNotEmpty || ko.isNotEmpty) {
                  map[key] = TagTranslationEntry(
                    tag: key,
                    zh: zh,
                    ja: ja,
                    ko: ko,
                  );
                  customTags.add(key);
                  _customCount++;
                }
              }
            }
          }
        } catch (_) {}
      }
    }
    _customTags = customTags;
    _mergedCache = map;
    _rebuildSearchBuckets(map);
    return map;
  }

  int get builtinCount => _builtinEntries.length;

  int get customCount {
    _ensureLoaded();
    return _customCount;
  }

  int get totalCount => _ensureLoaded().length;

  /// 查询单个标签在指定语言下的译名（未命中或英文界面返回 null）。
  String? translate(String tag, {required String localeCode}) {
    if (localeCode == 'en') return null;
    final key = tag.trim().toLowerCase().replaceAll(' ', '_');
    if (key.isEmpty) return null;
    final entry = _ensureLoaded()[key];
    if (entry == null) return null;
    final text = entry.localizedFor(localeCode);
    return text.isEmpty ? null : text;
  }

  /// 用中文 / 日文 / 韩文或英文前缀反查标准英文标签，用于搜索框即时本地补全。
  /// 基于倒排 1/2-gram 候选桶筛选，导入数万条社区扩展词库后仍可亚毫秒响应。
  List<TagTranslationEntry> search(
    String query, {
    int limit = 10,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final normalized = q.replaceAll(' ', '_');
    _ensureLoaded();
    final entries = _entriesList!;
    final candidates = _candidateIndices(q, normalized);
    final exact = <TagTranslationEntry>[];
    final prefix = <TagTranslationEntry>[];
    final contains = <TagTranslationEntry>[];

    for (final idx in candidates) {
      final entry = entries[idx];
      final tag = entry.tag;
      final zh = entry.zh.toLowerCase();
      final ja = entry.ja.toLowerCase();
      final ko = entry.ko.toLowerCase();
      if (tag == normalized || zh == q || ja == q || ko == q) {
        exact.add(entry);
      } else if (tag.startsWith(normalized) ||
          zh.startsWith(q) ||
          ja.startsWith(q) ||
          ko.startsWith(q)) {
        prefix.add(entry);
      } else if (tag.contains(normalized) ||
          zh.contains(q) ||
          ja.contains(q) ||
          ko.contains(q)) {
        contains.add(entry);
      }
    }
    final out = <TagTranslationEntry>[...exact, ...prefix, ...contains];
    if (BooruSqliteDatabase.isOpen && out.length < limit) {
      try {
        final seen = {for (final e in out) e.tag};
        for (final row in BooruSqliteDatabase.searchCustomTags(q, limit: limit)) {
          if (seen.add(row.tag)) {
            out.add(TagTranslationEntry(
              tag: row.tag,
              zh: row.zh,
              ja: row.ja,
              ko: row.ko,
            ));
          }
          if (out.length >= limit) break;
        }
      } catch (_) {}
    }
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  static Iterable<int> _candidateIndices(String q, String normalized) {
    final bigrams = _bigramBuckets!;
    final unigrams = _unigramBuckets!;

    List<int>? smallestFor(String term) {
      if (term.isEmpty) return const [];
      if (term.length == 1) return unigrams[term] ?? const [];
      List<int>? best;
      for (var i = 0; i <= term.length - 2; i++) {
        final list = bigrams[term.substring(i, i + 2)];
        if (list == null || list.isEmpty) return const [];
        if (best == null || list.length < best.length) best = list;
      }
      return best ?? const [];
    }

    if (q == normalized) {
      return smallestFor(q) ?? const [];
    }
    final merged = <int>{
      ...?smallestFor(q),
      ...?smallestFor(normalized),
    };
    return merged;
  }

  /// 解析并导入外部词典（支持社区常见 CSV `tag,中文[,日文,韩文]` 与 JSON 对象/数组）。
  /// 返回成功导入条数。
  Future<int> importText(String content) async {
    final parsed = parseTagDictionaryText(content);
    if (parsed.isEmpty) return 0;

    final existing = <String, Map<String, String>>{};
    final box = HiveSetup.settingsBox;
    final raw = asStringOrNull(box.get(_customKey));
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final e in decoded.entries) {
            final k = e.key.toString().trim().toLowerCase();
            if (k.isEmpty) continue;
            if (e.value is String) {
              existing[k] = {'zh': e.value.toString()};
            } else if (e.value is Map) {
              existing[k] = {
                for (final kv in (e.value as Map).entries)
                  kv.key.toString(): kv.value.toString(),
              };
            }
          }
        }
      } catch (_) {}
    }

    for (final entry in parsed) {
      existing[entry.tag] = <String, String>{
        if (entry.zh.isNotEmpty) 'zh': entry.zh,
        if (entry.ja.isNotEmpty) 'ja': entry.ja,
        if (entry.ko.isNotEmpty) 'ko': entry.ko,
      };
    }
    await box.put(_customKey, jsonEncode(existing));
    if (BooruSqliteDatabase.isOpen) {
      try {
        BooruSqliteDatabase.upsertCustomTagDict({
          for (final entry in parsed)
            entry.tag: (zh: entry.zh, ja: entry.ja, ko: entry.ko),
        });
      } catch (_) {}
    }
    _mergedCache = null;
    _ensureLoaded();
    return parsed.length;
  }

  Future<void> clearCustom() async {
    await HiveSetup.settingsBox.delete(_customKey);
    if (BooruSqliteDatabase.isOpen) {
      try {
        BooruSqliteDatabase.upsertCustomTagDict(const {}, clearExisting: true);
      } catch (_) {}
    }
    _mergedCache = null;
    _ensureLoaded();
  }

  static Map<String, Map<String, String>> _readCustomMap() {
    final existing = <String, Map<String, String>>{};
    Box? box;
    try {
      box = HiveSetup.settingsBox;
    } catch (_) {
      return existing;
    }
    final raw = asStringOrNull(box.get(_customKey));
    if (raw == null || raw.isEmpty) return existing;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final e in decoded.entries) {
          final k = e.key.toString().trim().toLowerCase().replaceAll(' ', '_');
          if (k.isEmpty) continue;
          if (e.value is String && (e.value as String).trim().isNotEmpty) {
            existing[k] = {'zh': (e.value as String).trim()};
          } else if (e.value is Map) {
            final m = e.value as Map;
            final zh = m['zh']?.toString().trim() ?? '';
            final ja = m['ja']?.toString().trim() ?? '';
            final ko = m['ko']?.toString().trim() ?? '';
            if (zh.isNotEmpty || ja.isNotEmpty || ko.isNotEmpty) {
              existing[k] = <String, String>{
                if (zh.isNotEmpty) 'zh': zh,
                if (ja.isNotEmpty) 'ja': ja,
                if (ko.isNotEmpty) 'ko': ko,
              };
            }
          }
        }
      }
    } catch (_) {}
    return existing;
  }

  /// 返回所有自定义词条（按标签字母序）。
  List<TagTranslationEntry> getAllCustomEntries() {
    final merged = _ensureLoaded();
    final out = <TagTranslationEntry>[
      for (final tag in _customTags)
        if (merged[tag] != null) merged[tag]!,
    ]..sort((a, b) => a.tag.compareTo(b.tag));
    return out;
  }

  /// 判断某个标签是否存在用户自定义覆盖词条。
  bool hasCustomEntry(String tag) {
    _ensureLoaded();
    final key = tag.trim().toLowerCase().replaceAll(' ', '_');
    return _customTags.contains(key);
  }

  /// 新增或覆盖单条自定义标签译名；三语皆空时自动移除自定义覆盖。
  Future<void> upsertCustomEntry({
    required String tag,
    String zh = '',
    String ja = '',
    String ko = '',
  }) async {
    final key = tag.trim().toLowerCase().replaceAll(' ', '_');
    if (key.isEmpty) return;
    final existing = _readCustomMap();
    final nZh = zh.trim();
    final nJa = ja.trim();
    final nKo = ko.trim();
    if (nZh.isEmpty && nJa.isEmpty && nKo.isEmpty) {
      existing.remove(key);
    } else {
      existing[key] = <String, String>{
        if (nZh.isNotEmpty) 'zh': nZh,
        if (nJa.isNotEmpty) 'ja': nJa,
        if (nKo.isNotEmpty) 'ko': nKo,
      };
    }
    await HiveSetup.settingsBox.put(_customKey, jsonEncode(existing));
    if (BooruSqliteDatabase.isOpen) {
      try {
        if (nZh.isEmpty && nJa.isEmpty && nKo.isEmpty) {
          BooruSqliteDatabase.deleteCustomTag(key);
        } else {
          BooruSqliteDatabase.upsertCustomTagDict({
            key: (zh: nZh, ja: nJa, ko: nKo),
          });
        }
      } catch (_) {}
    }
    _mergedCache = null;
    _ensureLoaded();
  }

  /// 删除单条自定义覆盖词条（若内置词典存在则自动恢复内置译名）。
  Future<void> removeCustomEntry(String tag) async {
    final key = tag.trim().toLowerCase().replaceAll(' ', '_');
    if (key.isEmpty) return;
    final existing = _readCustomMap();
    if (existing.remove(key) == null) return;
    await HiveSetup.settingsBox.put(_customKey, jsonEncode(existing));
    if (BooruSqliteDatabase.isOpen) {
      try {
        BooruSqliteDatabase.deleteCustomTag(key);
      } catch (_) {}
    }
    _mergedCache = null;
    _ensureLoaded();
  }

  /// 导出全部自定义词条映射，供备份 v4 序列化。
  Map<String, Map<String, String>> exportCustomMap() => _readCustomMap();

  /// 从备份 v4 合并导入自定义词条映射，返回成功合并条数。
  Future<int> mergeCustomMap(Map<String, dynamic> incoming) async {
    if (incoming.isEmpty) return 0;
    final existing = _readCustomMap();
    var mergedCount = 0;
    for (final entry in incoming.entries) {
      final key = entry.key.toString().trim().toLowerCase().replaceAll(' ', '_');
      if (key.isEmpty) continue;
      final val = entry.value;
      if (val is String && val.trim().isNotEmpty) {
        existing[key] = {'zh': val.trim()};
        mergedCount++;
      } else if (val is Map) {
        final zh = val['zh']?.toString().trim() ?? '';
        final ja = val['ja']?.toString().trim() ?? '';
        final ko = val['ko']?.toString().trim() ?? '';
        if (zh.isNotEmpty || ja.isNotEmpty || ko.isNotEmpty) {
          existing[key] = <String, String>{
            if (zh.isNotEmpty) 'zh': zh,
            if (ja.isNotEmpty) 'ja': ja,
            if (ko.isNotEmpty) 'ko': ko,
          };
          mergedCount++;
        }
      }
    }
    if (mergedCount > 0) {
      await HiveSetup.settingsBox.put(_customKey, jsonEncode(existing));
      _mergedCache = null;
      _ensureLoaded();
    }
    return mergedCount;
  }
}

/// 纯函数解析外部词典文本（JSON 或 CSV）。
List<TagTranslationEntry> parseTagDictionaryText(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const [];
  final out = <TagTranslationEntry>[];

  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        for (final e in decoded.entries) {
          final tag = e.key.toString().trim().toLowerCase().replaceAll(' ', '_');
          if (tag.isEmpty) continue;
          if (e.value is String && (e.value as String).trim().isNotEmpty) {
            out.add(TagTranslationEntry(tag: tag, zh: (e.value as String).trim()));
          } else if (e.value is Map) {
            final m = e.value as Map;
            final zh = m['zh']?.toString().trim() ?? '';
            final ja = m['ja']?.toString().trim() ?? '';
            final ko = m['ko']?.toString().trim() ?? '';
            if (zh.isNotEmpty || ja.isNotEmpty || ko.isNotEmpty) {
              out.add(TagTranslationEntry(tag: tag, zh: zh, ja: ja, ko: ko));
            }
          }
        }
        return out;
      }
      if (decoded is List) {
        for (final item in decoded.whereType<Map>()) {
          final tag = (item['tag'] ?? item['name'])
                  ?.toString()
                  .trim()
                  .toLowerCase()
                  .replaceAll(' ', '_') ??
              '';
          if (tag.isEmpty) continue;
          final zh = (item['zh'] ?? item['cn'] ?? item['translation'])
                  ?.toString()
                  .trim() ??
              '';
          final ja = item['ja']?.toString().trim() ?? '';
          final ko = item['ko']?.toString().trim() ?? '';
          if (zh.isNotEmpty || ja.isNotEmpty || ko.isNotEmpty) {
            out.add(TagTranslationEntry(tag: tag, zh: zh, ja: ja, ko: ko));
          }
        }
        return out;
      }
    } catch (_) {
      return const [];
    }
  }

  // CSV：`tag,译名` 或 `tag,zh,ja,ko`（兼容带双引号与 # 注释行）
  for (final line in const LineSplitter().convert(trimmed)) {
    final s = line.trim();
    if (s.isEmpty || s.startsWith('#')) continue;
    final cols = s.split(',').map((c) => c.trim().replaceAll('"', '')).toList();
    if (cols.length < 2) continue;
    final tag = cols[0].toLowerCase().replaceAll(' ', '_');
    if (tag.isEmpty || tag == 'tag' || tag == 'name') continue;
    final zh = cols[1];
    final ja = cols.length >= 3 ? cols[2] : '';
    final ko = cols.length >= 4 ? cols[3] : '';
    if (zh.isEmpty && ja.isEmpty && ko.isEmpty) continue;
    out.add(TagTranslationEntry(tag: tag, zh: zh, ja: ja, ko: ko));
  }
  return out;
}

/// 内置高频核心 Booru 词表（覆盖人物、发色瞳色、服饰、构图、场景、画质、常见热门作品）。
const List<TagTranslationEntry> _builtinEntries = <TagTranslationEntry>[
  // 人物与人数
  TagTranslationEntry(tag: '1girl', zh: '单人女性', ja: '女の子1人', ko: '소녀 1명'),
  TagTranslationEntry(tag: '2girls', zh: '双人女性', ja: '女の子2人', ko: '소녀 2명'),
  TagTranslationEntry(tag: 'multiple_girls', zh: '多名女性', ja: '複数の女の子', ko: '여러 소녀'),
  TagTranslationEntry(tag: '1boy', zh: '单人男性', ja: '男の子1人', ko: '소년 1명'),
  TagTranslationEntry(tag: 'solo', zh: '单人', ja: 'ソロ', ko: '솔로'),
  TagTranslationEntry(tag: 'couple', zh: '情侣/双人', ja: 'カップル', ko: '커플'),
  TagTranslationEntry(tag: 'chibi', zh: 'Q版/二头身', ja: 'ちびキャラ', ko: '치비'),
  TagTranslationEntry(tag: 'elf', zh: '精灵', ja: 'エルフ', ko: '엘프'),
  TagTranslationEntry(tag: 'angel', zh: '天使', ja: '天使', ko: '천사'),
  TagTranslationEntry(tag: 'demon_girl', zh: '恶魔少女', ja: '悪魔っ娘', ko: '악마 소녀'),
  TagTranslationEntry(tag: 'cat_girl', zh: '猫娘', ja: '猫耳娘', ko: '고양이 소녀'),
  TagTranslationEntry(tag: 'fox_girl', zh: '狐娘', ja: '狐娘', ko: '여우 소녀'),
  TagTranslationEntry(tag: 'maid', zh: '女仆', ja: 'メイド', ko: '메이드'),
  TagTranslationEntry(tag: 'witch', zh: '魔女', ja: '魔女', ko: '마녀'),
  TagTranslationEntry(tag: 'knight', zh: '骑士', ja: '騎士', ko: '기사'),
  TagTranslationEntry(tag: 'miko', zh: '巫女', ja: '巫女', ko: '무녀'),
  // 发型与发色
  TagTranslationEntry(tag: 'long_hair', zh: '长发', ja: 'ロングヘア', ko: '긴 머리'),
  TagTranslationEntry(tag: 'short_hair', zh: '短发', ja: 'ショートヘア', ko: '단발'),
  TagTranslationEntry(tag: 'twintails', zh: '双马尾', ja: 'ツインテール', ko: '트윈테일'),
  TagTranslationEntry(tag: 'ponytail', zh: '马尾', ja: 'ポニーテール', ko: '포니테일'),
  TagTranslationEntry(tag: 'braid', zh: '麻花辫', ja: '三つ編み', ko: '땋은 머리'),
  TagTranslationEntry(tag: 'ahoge', zh: '呆毛', ja: 'アホ毛', ko: '바보털'),
  TagTranslationEntry(tag: 'white_hair', zh: '白发', ja: '白髪', ko: '백발'),
  TagTranslationEntry(tag: 'silver_hair', zh: '银发', ja: '銀髪', ko: '은발'),
  TagTranslationEntry(tag: 'black_hair', zh: '黑发', ja: '黒髪', ko: '흑발'),
  TagTranslationEntry(tag: 'blonde_hair', zh: '金发', ja: '金髪', ko: '금발'),
  TagTranslationEntry(tag: 'pink_hair', zh: '粉发', ja: 'ピンク髪', ko: '분홍 머리'),
  TagTranslationEntry(tag: 'blue_hair', zh: '蓝发', ja: '青髪', ko: '파란 머리'),
  TagTranslationEntry(tag: 'red_hair', zh: '红发', ja: '赤髪', ko: '빨간 머리'),
  TagTranslationEntry(tag: 'purple_hair', zh: '紫发', ja: '紫髪', ko: '보라 머리'),
  TagTranslationEntry(tag: 'green_hair', zh: '绿发', ja: '緑髪', ko: '초록 머리'),
  TagTranslationEntry(tag: 'brown_hair', zh: '棕发', ja: '茶髪', ko: '갈색 머리'),
  TagTranslationEntry(tag: 'multicolored_hair', zh: '渐变/挑染发', ja: 'マルチカラー髪', ko: '투톤 헤어'),
  // 瞳色与表情
  TagTranslationEntry(tag: 'blue_eyes', zh: '蓝瞳', ja: '青い瞳', ko: '파란 눈'),
  TagTranslationEntry(tag: 'red_eyes', zh: '红瞳', ja: '赤い瞳', ko: '빨간 눈'),
  TagTranslationEntry(tag: 'yellow_eyes', zh: '金瞳', ja: '金色の瞳', ko: '금안'),
  TagTranslationEntry(tag: 'green_eyes', zh: '绿瞳', ja: '緑の瞳', ko: '초록 눈'),
  TagTranslationEntry(tag: 'purple_eyes', zh: '紫瞳', ja: '紫の瞳', ko: '보라 눈'),
  TagTranslationEntry(tag: 'heterochromia', zh: '异色瞳', ja: 'オッドアイ', ko: '오드아이'),
  TagTranslationEntry(tag: 'smile', zh: '微笑', ja: '笑顔', ko: '미소'),
  TagTranslationEntry(tag: 'blush', zh: '脸红', ja: '赤面', ko: '홍조'),
  TagTranslationEntry(tag: 'looking_at_viewer', zh: '注视镜头', ja: 'カメラ目線', ko: '시선 집중'),
  TagTranslationEntry(tag: 'wink', zh: '眨眼', ja: 'ウインク', ko: '윙크'),
  TagTranslationEntry(tag: 'expressionless', zh: '无表情/三无', ja: '無表情', ko: '무표정'),
  TagTranslationEntry(tag: 'tears', zh: '泪水', ja: '涙', ko: '눈물'),
  // 服饰与配饰
  TagTranslationEntry(tag: 'school_uniform', zh: '校服/JK制服', ja: '制服', ko: '교복'),
  TagTranslationEntry(tag: 'serafuku', zh: '水手服', ja: 'セーラー服', ko: '세일러복'),
  TagTranslationEntry(tag: 'dress', zh: '连衣裙', ja: 'ドレス', ko: '드레스'),
  TagTranslationEntry(tag: 'wedding_dress', zh: '婚纱', ja: 'ウェディングドレス', ko: '웨딩드레스'),
  TagTranslationEntry(tag: 'kimono', zh: '和服', ja: '着物', ko: '기모노'),
  TagTranslationEntry(tag: 'yukata', zh: '浴衣', ja: '浴衣', ko: '유카타'),
  TagTranslationEntry(tag: 'china_dress', zh: '旗袍', ja: 'チャイナドレス', ko: '치파오'),
  TagTranslationEntry(tag: 'swimsuit', zh: '泳装', ja: '水着', ko: '수영복'),
  TagTranslationEntry(tag: 'bikini', zh: '比基尼', ja: 'ビキニ', ko: '비키니'),
  TagTranslationEntry(tag: 'hoodie', zh: '卫衣', ja: 'パーカー', ko: '후드티'),
  TagTranslationEntry(tag: 'sweater', zh: '毛衣', ja: 'セーター', ko: '스웨터'),
  TagTranslationEntry(tag: 'coat', zh: '大衣', ja: 'コート', ko: '코트'),
  TagTranslationEntry(tag: 'armor', zh: '盔甲', ja: '鎧', ko: '갑옷'),
  TagTranslationEntry(tag: 'thighhighs', zh: '过膝袜', ja: 'ニーソックス', ko: '니삭스'),
  TagTranslationEntry(tag: 'pantyhose', zh: '连裤袜/黑丝', ja: 'タイツ', ko: '스타킹'),
  TagTranslationEntry(tag: 'glasses', zh: '眼镜', ja: '眼鏡', ko: '안경'),
  TagTranslationEntry(tag: 'cat_ears', zh: '猫耳', ja: '猫耳', ko: '고양이 귀'),
  TagTranslationEntry(tag: 'animal_ears', zh: '兽耳', ja: 'ケモミミ', ko: '동물 귀'),
  TagTranslationEntry(tag: 'halo', zh: '光环', ja: 'ヘイロー', ko: '헤일로'),
  TagTranslationEntry(tag: 'wings', zh: '翅膀', ja: '翼', ko: '날개'),
  TagTranslationEntry(tag: 'ribbon', zh: '丝带/蝴蝶结', ja: 'リボン', ko: '리본'),
  TagTranslationEntry(tag: 'hat', zh: '帽子', ja: '帽子', ko: '모자'),
  TagTranslationEntry(tag: 'headphones', zh: '头戴式耳机', ja: 'ヘッドホン', ko: '헤드폰'),
  TagTranslationEntry(tag: 'katana', zh: '武士刀', ja: '日本刀', ko: '일본도'),
  TagTranslationEntry(tag: 'sword', zh: '剑', ja: '剣', ko: '검'),
  TagTranslationEntry(tag: 'umbrella', zh: '雨伞', ja: '傘', ko: '우산'),
  // 场景、光影与构图
  TagTranslationEntry(tag: 'scenery', zh: '风景', ja: '風景', ko: '풍경'),
  TagTranslationEntry(tag: 'landscape', zh: '自然风光', ja: '景色', ko: '풍경화'),
  TagTranslationEntry(tag: 'outdoors', zh: '室外', ja: '屋外', ko: '야외'),
  TagTranslationEntry(tag: 'indoors', zh: '室内', ja: '屋内', ko: '실내'),
  TagTranslationEntry(tag: 'sky', zh: '天空', ja: '空', ko: '하늘'),
  TagTranslationEntry(tag: 'night', zh: '夜景/夜晚', ja: '夜', ko: '밤'),
  TagTranslationEntry(tag: 'night_sky', zh: '夜空', ja: '夜空', ko: '밤하늘'),
  TagTranslationEntry(tag: 'starry_sky', zh: '星空', ja: '星空', ko: '별하늘'),
  TagTranslationEntry(tag: 'sunset', zh: '黄昏/夕阳', ja: '夕焼け', ko: '노을'),
  TagTranslationEntry(tag: 'cherry_blossoms', zh: '樱花', ja: '桜', ko: '벚꽃'),
  TagTranslationEntry(tag: 'flower', zh: '花朵', ja: '花', ko: '꽃'),
  TagTranslationEntry(tag: 'rain', zh: '雨景', ja: '雨', ko: '비'),
  TagTranslationEntry(tag: 'snow', zh: '雪景', ja: '雪', ko: '눈'),
  TagTranslationEntry(tag: 'ocean', zh: '大海', ja: '海', ko: '바다'),
  TagTranslationEntry(tag: 'beach', zh: '海滩', ja: 'ビーチ', ko: '해변'),
  TagTranslationEntry(tag: 'city', zh: '城市', ja: '街並み', ko: '도시'),
  TagTranslationEntry(tag: 'cyberpunk', zh: '赛博朋克', ja: 'サイバーパンク', ko: '사이버펑크'),
  TagTranslationEntry(tag: 'fantasy', zh: '奇幻', ja: 'ファンタジー', ko: '판타지'),
  TagTranslationEntry(tag: 'full_body', zh: '全身像', ja: '全身', ko: '전신'),
  TagTranslationEntry(tag: 'upper_body', zh: '半身像', ja: '上半身', ko: '상반신'),
  TagTranslationEntry(tag: 'portrait', zh: '肖像/特写', ja: 'ポートレート', ko: '인물화'),
  TagTranslationEntry(tag: 'backlighting', zh: '逆光', ja: '逆光', ko: '역광'),
  TagTranslationEntry(tag: 'sunlight', zh: '阳光', ja: '太陽光', ko: '햇빛'),
  TagTranslationEntry(tag: 'moonlight', zh: '月光', ja: '月明かり', ko: '달빛'),
  TagTranslationEntry(tag: 'reflection', zh: '倒影', ja: '反射', ko: '반사'),
  TagTranslationEntry(tag: 'depth_of_field', zh: '景深虚化', ja: '被写界深度', ko: '피사계 심도'),
  // 画风、元标签与媒体
  TagTranslationEntry(tag: 'highres', zh: '高分辨率', ja: '高解像度', ko: '고해상도'),
  TagTranslationEntry(tag: 'absurdres', zh: '超高分辨率', ja: '超高解像度', ko: '초고해상도'),
  TagTranslationEntry(tag: 'wallpaper', zh: '壁纸', ja: '壁紙', ko: '배경화면'),
  TagTranslationEntry(tag: 'animated', zh: '动态/动画', ja: 'アニメーション', ko: '애니메이션'),
  TagTranslationEntry(tag: 'video', zh: '视频', ja: '動画', ko: '동영상'),
  TagTranslationEntry(tag: 'comic', zh: '漫画', ja: '漫画', ko: '만화'),
  TagTranslationEntry(tag: '4koma', zh: '四格漫画', ja: '4コマ', ko: '4컷 만화'),
  TagTranslationEntry(tag: 'translated', zh: '已翻译', ja: '翻訳済み', ko: '번역됨'),
  TagTranslationEntry(tag: 'watercolor_(medium)', zh: '水彩风', ja: '水彩画', ko: '수채화'),
  TagTranslationEntry(tag: 'monochrome', zh: '黑白/单色', ja: 'モノクロ', ko: '흑백'),
  TagTranslationEntry(tag: 'sketch', zh: '草图/速写', ja: 'スケッチ', ko: '스케치'),
  TagTranslationEntry(tag: 'official_art', zh: '官方插画', ja: '公式イラスト', ko: '공식 일러스트'),
  TagTranslationEntry(tag: 'original', zh: '原创', ja: 'オリジナル', ko: '오리지널'),
  // 热门作品与角色
  TagTranslationEntry(tag: 'genshin_impact', zh: '原神', ja: '原神', ko: '원신'),
  TagTranslationEntry(tag: 'honkai:_star_rail', zh: '崩坏：星穹铁道', ja: '崩壊：スターレイル', ko: '붕괴: 스타레일'),
  TagTranslationEntry(tag: 'blue_archive', zh: '蔚蓝档案', ja: 'ブルーアーカイブ', ko: '블루 아카이브'),
  TagTranslationEntry(tag: 'arknights', zh: '明日方舟', ja: 'アークナイツ', ko: '명일방주'),
  TagTranslationEntry(tag: 'azur_lane', zh: '碧蓝航线', ja: 'アズールレーン', ko: '벽람항로'),
  TagTranslationEntry(tag: 'fate/grand_order', zh: '命运-冠位指定 (FGO)', ja: 'Fate/Grand Order', ko: '페이트/그랜드 오더'),
  TagTranslationEntry(tag: 'touhou', zh: '东方Project', ja: '東方Project', ko: '동방 프로젝트'),
  TagTranslationEntry(tag: 'vocaloid', zh: 'V家 / Vocaloid', ja: 'ボーカロイド', ko: '보컬로이드'),
  TagTranslationEntry(tag: 'hatsune_miku', zh: '初音未来', ja: '初音ミク', ko: '하츠네 미쿠'),
  TagTranslationEntry(tag: 'hololive', zh: 'Hololive', ja: 'ホロライブ', ko: '홀로라이브'),
  TagTranslationEntry(tag: 'bocchi_the_rock!', zh: '孤独摇滚！', ja: 'ぼっち・ざ・ろっく！', ko: '봇치 더 록!'),
  TagTranslationEntry(tag: 'sousou_no_frieren', zh: '葬送的芙莉莲', ja: '葬送のフリーレン', ko: '장송의 프리렌'),
  TagTranslationEntry(tag: 'frieren', zh: '芙莉莲', ja: 'フリーレン', ko: '프리렌'),
  TagTranslationEntry(tag: 'zenless_zone_zero', zh: '绝区零', ja: 'ゼンレスゾーンゼロ', ko: '젠레스 존 제로'),
  TagTranslationEntry(tag: 'wuthering_waves', zh: '鸣潮', ja: '鳴潮', ko: '명조'),
  TagTranslationEntry(tag: 'girls_frontline', zh: '少女前线', ja: 'ドールズフロントライン', ko: '소녀전선'),
  TagTranslationEntry(tag: 'kantai_collection', zh: '舰队Collection', ja: '艦隊これくしょん', ko: '칸코레'),
  TagTranslationEntry(tag: 'neon_genesis_evangelion', zh: '新世纪福音战士', ja: '新世紀エヴァンゲリオン', ko: '에반게리온'),
  TagTranslationEntry(tag: 'pokemon', zh: '宝可梦', ja: 'ポケモン', ko: '포켓몬'),
];
