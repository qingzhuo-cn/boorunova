// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 从 PNG `tEXt`/`iTXt`/`zTXt` 与 JPEG EXIF `UserComment` 解析出的 AI 生成参数。
class ImagePromptMetadata {
  const ImagePromptMetadata({
    this.generator = '',
    this.positivePrompt = '',
    this.negativePrompt = '',
    this.parameters = const {},
    this.rawText = '',
  });

  final String generator;
  final String positivePrompt;
  final String negativePrompt;
  final Map<String, String> parameters;
  final String rawText;

  bool get isEmpty =>
      positivePrompt.isEmpty &&
      negativePrompt.isEmpty &&
      parameters.isEmpty &&
      rawText.isEmpty;

  bool get isNotEmpty => !isEmpty;
}

const int _kMaxDecompressedBytes = 2 * 1024 * 1024;

/// 纯 Dart 解析常见 AI 绘画工具写入的图像元数据：
///  - Automatic1111 / Forge / reForge (`parameters` 块)
///  - NovelAI (`Description` + `Comment` JSON + `Software`)
///  - ComfyUI (`prompt` / `workflow` JSON)
ImagePromptMetadata? parseImageMetadataBytes(Uint8List bytes) {
  if (bytes.length < 12) return null;
  if (_isPng(bytes)) {
    return _parsePngChunks(bytes);
  }
  if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return _parseJpegExif(bytes);
  }
  return null;
}

bool _isPng(Uint8List b) =>
    b.length >= 8 &&
    b[0] == 0x89 &&
    b[1] == 0x50 &&
    b[2] == 0x4E &&
    b[3] == 0x47 &&
    b[4] == 0x0D &&
    b[5] == 0x0A &&
    b[6] == 0x1A &&
    b[7] == 0x0A;

ImagePromptMetadata? _parsePngChunks(Uint8List bytes) {
  final textMap = <String, String>{};
  var offset = 8;
  while (offset + 12 <= bytes.length) {
    final len = (bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    if (len < 0 || offset + 12 + len > bytes.length) break;
    final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
    final dataStart = offset + 8;
    final dataEnd = dataStart + len;

    if (type == 'tEXt') {
      _extractTextChunk(bytes.sublist(dataStart, dataEnd), textMap);
    } else if (type == 'zTXt') {
      _extractZtxtChunk(bytes.sublist(dataStart, dataEnd), textMap);
    } else if (type == 'iTXt') {
      _extractItxtChunk(bytes.sublist(dataStart, dataEnd), textMap);
    } else if (type == 'IEND') {
      break;
    }
    offset = dataEnd + 4; // skip CRC
  }
  if (textMap.isEmpty) return null;
  return _buildMetadataFromMap(textMap);
}

void _extractTextChunk(Uint8List data, Map<String, String> out) {
  final nul = data.indexOf(0);
  if (nul <= 0 || nul >= data.length - 1) return;
  final key = latin1.decode(data.sublist(0, nul), allowInvalid: true).trim();
  final val = utf8.decode(data.sublist(nul + 1), allowMalformed: true).trim();
  if (key.isNotEmpty && val.isNotEmpty) out[key] = val;
}

void _extractZtxtChunk(Uint8List data, Map<String, String> out) {
  final nul = data.indexOf(0);
  if (nul <= 0 || nul + 2 >= data.length) return;
  final key = latin1.decode(data.sublist(0, nul), allowInvalid: true).trim();
  final compressionMethod = data[nul + 1];
  if (compressionMethod != 0) return;
  try {
    final inflated = zlib.decode(data.sublist(nul + 2));
    if (inflated.length > _kMaxDecompressedBytes) return;
    final val = utf8.decode(inflated, allowMalformed: true).trim();
    if (key.isNotEmpty && val.isNotEmpty) out[key] = val;
  } catch (_) {}
}

void _extractItxtChunk(Uint8List data, Map<String, String> out) {
  final nul1 = data.indexOf(0);
  if (nul1 <= 0 || nul1 + 3 >= data.length) return;
  final key = latin1.decode(data.sublist(0, nul1), allowInvalid: true).trim();
  final compFlag = data[nul1 + 1];
  final compMethod = data[nul1 + 2];
  var cursor = nul1 + 3;
  final nul2 = data.indexOf(0, cursor);
  if (nul2 < 0) return;
  cursor = nul2 + 1;
  final nul3 = data.indexOf(0, cursor);
  if (nul3 < 0 || nul3 + 1 > data.length) return;
  final payload = data.sublist(nul3 + 1);
  try {
    final rawBytes = compFlag == 1
        ? (compMethod == 0 ? zlib.decode(payload) : const <int>[])
        : payload;
    if (rawBytes.isEmpty || rawBytes.length > _kMaxDecompressedBytes) return;
    final val = utf8.decode(rawBytes, allowMalformed: true).trim();
    if (key.isNotEmpty && val.isNotEmpty) out[key] = val;
  } catch (_) {}
}

ImagePromptMetadata? _parseJpegExif(Uint8List bytes) {
  var offset = 2;
  while (offset + 4 <= bytes.length) {
    if (bytes[offset] != 0xFF) break;
    final marker = bytes[offset + 1];
    if (marker == 0xDA || marker == 0xD9) break; // SOS / EOI
    final segLen = (bytes[offset + 2] << 8) | bytes[offset + 3];
    if (segLen < 2 || offset + 2 + segLen > bytes.length) break;
    if (marker == 0xE1) {
      final seg = bytes.sublist(offset + 4, offset + 2 + segLen);
      final decoded = utf8.decode(seg, allowMalformed: true);
      final idx = decoded.indexOf('Steps:');
      if (idx > 0) {
        final unicodeMarker = decoded.indexOf('UNICODE');
        final start = unicodeMarker >= 0 ? unicodeMarker + 7 : 0;
        final cleaned = decoded
            .substring(start)
            .replaceAll('\x00', '')
            .trim();
        if (cleaned.isNotEmpty) {
          return _parseA1111Parameters(cleaned);
        }
      }
    }
    offset += 2 + segLen;
  }
  return null;
}

ImagePromptMetadata? _buildMetadataFromMap(Map<String, String> map) {
  // 1) Automatic1111 / Forge `parameters`
  final params = map['parameters'] ?? map['Parameters'];
  if (params != null && params.isNotEmpty) {
    return _parseA1111Parameters(params);
  }

  // 2) NovelAI (`Software: NovelAI` or `Comment` JSON with `uc`/`steps`)
  final comment = map['Comment'];
  final description = map['Description'] ?? '';
  if (comment != null && comment.trimLeft().startsWith('{')) {
    try {
      final json = jsonDecode(comment);
      if (json is Map) {
        final positive =
            json['prompt']?.toString().trim() ?? description.trim();
        final negative = json['uc']?.toString().trim() ?? '';
        final kv = <String, String>{};
        for (final k in const ['steps', 'sampler', 'scale', 'seed', 'strength']) {
          if (json[k] != null) kv[k] = json[k].toString();
        }
        if (positive.isNotEmpty || negative.isNotEmpty || kv.isNotEmpty) {
          return ImagePromptMetadata(
            generator: map['Software']?.isNotEmpty ?? false
                ? map['Software']!
                : 'NovelAI',
            positivePrompt: positive,
            negativePrompt: negative,
            parameters: kv,
            rawText: comment,
          );
        }
      }
    } catch (_) {}
  }

  // 3) ComfyUI (`prompt` JSON)
  final comfy = map['prompt'];
  if (comfy != null && comfy.trimLeft().startsWith('{')) {
    try {
      final json = jsonDecode(comfy);
      if (json is Map) {
        final texts = <String>[];
        final kv = <String, String>{};
        for (final node in json.values.whereType<Map>()) {
          final classType = node['class_type']?.toString() ?? '';
          final inputs = node['inputs'];
          if (inputs is! Map) continue;
          if (classType.contains('CLIPTextEncode') &&
              inputs['text'] is String &&
              (inputs['text'] as String).trim().isNotEmpty) {
            texts.add((inputs['text'] as String).trim());
          } else if (classType.contains('KSampler')) {
            for (final k in const [
              'steps',
              'cfg',
              'sampler_name',
              'scheduler',
              'seed',
            ]) {
              if (inputs[k] != null) kv[k] = inputs[k].toString();
            }
          } else if (classType.contains('CheckpointLoader') &&
              inputs['ckpt_name'] is String) {
            kv['model'] = inputs['ckpt_name'] as String;
          }
        }
        if (texts.isNotEmpty || kv.isNotEmpty) {
          return ImagePromptMetadata(
            generator: 'ComfyUI',
            positivePrompt: texts.isNotEmpty ? texts.first : '',
            negativePrompt: texts.length > 1 ? texts[1] : '',
            parameters: kv,
            rawText: comfy,
          );
        }
      }
    } catch (_) {}
  }

  return null;
}

ImagePromptMetadata _parseA1111Parameters(String raw) {
  var positive = '';
  var negative = '';
  var paramLine = '';

  final negIdx = raw.indexOf('Negative prompt:');
  final stepsIdx = raw.indexOf('Steps:');

  if (negIdx >= 0) {
    positive = raw.substring(0, negIdx).trim();
    final afterNeg = raw.substring(negIdx + 'Negative prompt:'.length);
    final sIdx = afterNeg.indexOf('Steps:');
    if (sIdx >= 0) {
      negative = afterNeg.substring(0, sIdx).trim();
      paramLine = afterNeg.substring(sIdx).trim();
    } else {
      negative = afterNeg.trim();
    }
  } else if (stepsIdx >= 0) {
    positive = raw.substring(0, stepsIdx).trim();
    paramLine = raw.substring(stepsIdx).trim();
  } else {
    positive = raw.trim();
  }

  final kv = <String, String>{};
  if (paramLine.isNotEmpty) {
    for (final part in paramLine.split(',')) {
      final colon = part.indexOf(':');
      if (colon <= 0) continue;
      final k = part.substring(0, colon).trim();
      final v = part.substring(colon + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty) kv[k] = v;
    }
  }

  return ImagePromptMetadata(
    generator: 'Stable Diffusion / WebUI',
    positivePrompt: positive,
    negativePrompt: negative,
    parameters: kv,
    rawText: raw,
  );
}
