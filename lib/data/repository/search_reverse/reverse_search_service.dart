// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/data/repository/search_reverse/reverse_search_key_store.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_models.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_parsers.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/util/reverse_search_upload.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 应用内以图搜图服务（SauceNAO / Trace.moe / IQDB），支持本地图片字节上传与 URL 检索。
class ReverseSearchService {
  ReverseSearchService({
    required ReverseSearchKeyStore keyStore,
    this.sauceNaoEndpoint = 'https://saucenao.com/search.php',
    this.traceMoeEndpoint = 'https://api.trace.moe/search',
    this.iqdbEndpoint = 'https://iqdb.org/',
  }) : _keyStore = keyStore;

  final ReverseSearchKeyStore _keyStore;
  final String sauceNaoEndpoint;
  final String traceMoeEndpoint;
  final String iqdbEndpoint;

  Future<List<ReverseSearchMatch>> search({
    required ReverseSearchEngine engine,
    required ReverseSearchSource source,
    CancelToken? cancelToken,
  }) async {
    final dio = DioFactory.create();
    try {
      switch (engine) {
        case ReverseSearchEngine.saucenao:
          return await _searchSauceNao(dio, source, cancelToken);
        case ReverseSearchEngine.traceMoe:
          return await _searchTraceMoe(dio, source, cancelToken);
        case ReverseSearchEngine.iqdb:
          return await _searchIqdb(dio, source, cancelToken);
      }
    } finally {
      dio.close(force: true);
    }
  }

  Future<List<ReverseSearchMatch>> _searchSauceNao(
    Dio dio,
    ReverseSearchSource source,
    CancelToken? cancelToken,
  ) async {
    final apiKey = await _keyStore.readSauceNaoKey();
    final params = <String, dynamic>{
      'db': 999,
      'output_type': 2,
      'numres': 12,
      if (apiKey != null && apiKey.isNotEmpty) 'api_key': apiKey,
    };

    Response<dynamic> resp;
    if (source.hasBytes) {
      final uploadBytes = await prepareReverseSearchUploadBytes(source.bytes!);
      final form = FormData.fromMap({
        ...params,
        'file': MultipartFile.fromBytes(uploadBytes, filename: source.filename),
      });
      resp = await dio.post<dynamic>(
        sauceNaoEndpoint,
        data: form,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
    } else if (source.imageUrl != null && source.imageUrl!.isNotEmpty) {
      resp = await dio.get<dynamic>(
        sauceNaoEndpoint,
        queryParameters: {
          ...params,
          'url': source.imageUrl,
        },
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
    } else {
      return const [];
    }

    final raw = resp.data?.toString() ?? '';
    if (raw.trim().isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      final header = decoded['header'];
      if (header is Map) {
        final status = header['status'];
        if (status is num && status < 0) {
          final msg = header['message']?.toString().trim() ?? '';
          throw StateError(
            msg.isNotEmpty
                ? msg
                : 'SauceNAO API requires a free personal API key.',
          );
        }
      }
    }
    return parseSauceNaoJson(decoded);
  }

  Future<List<ReverseSearchMatch>> _searchTraceMoe(
    Dio dio,
    ReverseSearchSource source,
    CancelToken? cancelToken,
  ) async {
    Response<dynamic> resp;
    if (source.hasBytes) {
      final uploadBytes = await prepareReverseSearchUploadBytes(source.bytes!);
      final form = FormData.fromMap({
        'image': MultipartFile.fromBytes(uploadBytes, filename: source.filename),
      });
      resp = await dio.post<dynamic>(
        traceMoeEndpoint,
        queryParameters: const {'anilistInfo': ''},
        data: form,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
    } else if (source.imageUrl != null && source.imageUrl!.isNotEmpty) {
      resp = await dio.get<dynamic>(
        traceMoeEndpoint,
        queryParameters: {
          'anilistInfo': '',
          'url': source.imageUrl,
        },
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
    } else {
      return const [];
    }

    final raw = resp.data?.toString() ?? '';
    if (raw.trim().isEmpty) return const [];
    return parseTraceMoeJson(jsonDecode(raw));
  }

  Future<List<ReverseSearchMatch>> _searchIqdb(
    Dio dio,
    ReverseSearchSource source,
    CancelToken? cancelToken,
  ) async {
    Response<dynamic> resp;
    if (source.hasBytes) {
      final uploadBytes = await prepareReverseSearchUploadBytes(source.bytes!);
      final form = FormData.fromMap({
        'file': MultipartFile.fromBytes(uploadBytes, filename: source.filename),
      });
      resp = await dio.post<dynamic>(
        iqdbEndpoint,
        data: form,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
    } else if (source.imageUrl != null && source.imageUrl!.isNotEmpty) {
      resp = await dio.get<dynamic>(
        iqdbEndpoint,
        queryParameters: {'url': source.imageUrl},
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
    } else {
      return const [];
    }

    return parseIqdbHtml(resp.data?.toString() ?? '');
  }
}

final reverseSearchServiceProvider = Provider<ReverseSearchService>((ref) {
  return ReverseSearchService(
    keyStore: ref.watch(reverseSearchKeyStoreProvider),
  );
});
