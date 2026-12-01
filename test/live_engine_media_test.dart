import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _enabled = bool.fromEnvironment('boorunova.liveMedia');
const _useDoh = bool.fromEnvironment('boorunova.liveDoh');
const _customDoh = String.fromEnvironment('boorunova.liveDohEndpoint');

class _ObservedDoh extends DohResolver {
  _ObservedDoh();
  final events = <Map<String, Object?>>[];
  @override
  Future<InternetAddress?> lookup(String host) async {
    final timer = Stopwatch()..start();
    final address = await super.lookup(host);
    events.add({
      'host': host,
      'endpoint': activeEndpoint,
      'address': address?.address,
      'source': address == null ? 'system_dns_fallback' : 'doh',
      'elapsedMs': timer.elapsedMilliseconds,
    });
    return address;
  }
}

const _maxBytes = 64 * 1024;
const _stageNames = [
  'initialize',
  'list',
  'resolve',
  'thumbnail',
  'preview',
  'download'
];
typedef _Json = Map<String, Object?>;

_Json _stage([String reason = 'not_reached']) => {
      'status': 'unknown',
      'reason': reason,
      'requests': <_Json>[],
    };

String _errorKind(Object error) => error is DioException
    ? 'dio_${error.type.name}'
    : error is TimeoutException
        ? 'timeout'
        : error.runtimeType.toString();

_Json _errorDetails(Object error) {
  final cause = error is DioException ? error.error : error;
  return {
    'error': _errorKind(error),
    if (cause != null) 'causeType': cause.runtimeType.toString(),
    if (cause is SocketException) 'osErrorCode': cause.osError?.errorCode,
  };
}

// Only hosts and numeric HTTP outcomes leave memory; never stringify exceptions.
void _observe(Dio dio, _Json Function() current) {
  final pending = Expando<_Json>();
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      final entry = <String, Object?>{'host': options.uri.host};
      (current()['requests'] as List<_Json>).add(entry);
      pending[options] = entry;
      handler.next(options);
    },
    onResponse: (response, handler) {
      final entry = pending[response.requestOptions];
      if (entry != null) {
        entry['http'] = response.statusCode;
        entry['redirectHosts'] = response.redirects
            .map((redirect) => redirect.location.host)
            .where((host) => host.isNotEmpty)
            .toSet()
            .toList();
      }
      handler.next(response);
    },
    onError: (error, handler) {
      final entry = pending[error.requestOptions];
      if (entry != null) {
        entry['http'] = error.response?.statusCode;
        entry.addAll(_errorDetails(error));
      }
      handler.next(error);
    },
  ));
}

String? _signature(List<int> bytes) {
  bool starts(List<int> prefix) =>
      bytes.length >= prefix.length &&
      List.generate(prefix.length, (i) => bytes[i] == prefix[i])
          .every((v) => v);
  String text(int start, int end) =>
      latin1.decode(bytes.sublist(start, math.min(end, bytes.length)));
  if (starts([0xff, 0xd8, 0xff])) return 'jpeg';
  if (starts([137, 80, 78, 71, 13, 10, 26, 10])) return 'png';
  if (starts([71, 73, 70, 56])) return 'gif';
  if (bytes.length >= 12 && text(0, 4) == 'RIFF' && text(8, 12) == 'WEBP') {
    return 'webp';
  }
  if (starts([66, 77])) return 'bmp';
  if (bytes.length >= 12 && text(4, 8) == 'ftyp') return 'iso_media';
  if (starts([0x1a, 0x45, 0xdf, 0xa3])) return 'webm';
  final prefix =
      utf8.decode(bytes.take(512).toList(), allowMalformed: true).trimLeft();
  if (prefix.startsWith('#EXTM3U')) return 'hls';
  if (prefix.contains('<MPD')) return 'dash';
  return null;
}

Future<void> _media(
    Dio dio, String rawUrl, _Json stage, Duration timeout) async {
  final uri = Uri.tryParse(rawUrl);
  if (uri == null ||
      !['https', 'http'].contains(uri.scheme) ||
      uri.host.isEmpty) {
    stage['reason'] = 'missing_http_candidate';
    return;
  }
  final cancel = CancelToken();
  try {
    await (() async {
      final response = await dio.get<ResponseBody>(rawUrl,
          cancelToken: cancel,
          options: Options(
            responseType: ResponseType.stream,
            headers: {
              'Range': 'bytes=0-${_maxBytes - 1}',
              'Accept-Encoding': 'identity'
            },
            validateStatus: (_) => true,
            receiveDataWhenStatusError: false,
          ));
      final body = response.data;
      if (body == null) throw StateError('empty_response');
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in body.stream) {
        final remaining = _maxBytes - bytes.length;
        bytes.add(
            chunk.length <= remaining ? chunk : chunk.sublist(0, remaining));
        if (bytes.length >= _maxBytes) break;
      }
      final data = bytes.takeBytes();
      final type = response.headers
          .value('content-type')
          ?.split(';')
          .first
          .toLowerCase();
      final prefix = utf8
          .decode(data.take(512).toList(), allowMalformed: true)
          .trimLeft()
          .toLowerCase();
      final html = (type?.contains('html') ?? false) ||
          prefix.startsWith('<!doctype html') ||
          prefix.startsWith('<html');
      final signature = _signature(data);
      final httpOk = response.statusCode == 200 || response.statusCode == 206;
      stage.addAll({
        'status': !httpOk || html || data.isEmpty
            ? 'failed'
            : type == null || signature == null
                ? 'unknown'
                : 'passed',
        'reason': !httpOk
            ? 'http_failure'
            : html
                ? 'html_response'
                : data.isEmpty
                    ? 'empty_body'
                    : type == null
                        ? 'missing_content_type'
                        : signature == null
                            ? 'unrecognized_signature'
                            : 'non_html_media_signature',
        'bytesChecked': data.length,
        'rangeHonored': response.statusCode == 206,
        'signature': signature,
      });
    })()
        .timeout(timeout);
  } catch (error) {
    stage.addAll({'status': 'failed', 'reason': _errorKind(error)});
  } finally {
    cancel.cancel('bounded_media_check_complete');
  }
}

Future<_Json> _site(BooruRegistry registry, SitePreset preset) async {
  final stages = <String, _Json>{
    for (final name in _stageNames) name: _stage()
  };
  final report = <String, Object?>{
    'site': preset.name,
    'engine': preset.type.value,
    'stages': stages
  };
  final clock = Stopwatch()..start();
  Dio? api;
  Dio? media;
  var current = stages['initialize']!;
  Duration remaining() =>
      Duration(milliseconds: math.max(1, 30000 - clock.elapsedMilliseconds));
  Duration phaseLimit() =>
      Duration(milliseconds: math.min(10000, remaining().inMilliseconds));
  final timer = Timer(const Duration(seconds: 30), () {
    api?.close(force: true);
    media?.close(force: true);
  });
  try {
    final engine = registry.get(preset.type);
    if (engine == null) throw StateError('unregistered_engine');
    api = registry.createDio(preset.type, baseUrl: preset.baseUrl);
    api.interceptors.removeWhere((value) => value is RetryInterceptor);
    api.options.connectTimeout = const Duration(seconds: 10);
    api.options.receiveTimeout = const Duration(seconds: 10);
    api.options.sendTimeout = const Duration(seconds: 10);
    _observe(api, () => current);
    final repo = engine.repositoryFactory(api, serverId: preset.name);
    current.addAll({
      'status': 'passed',
      'reason': 'provider_registry_repository_initialized'
    });

    current = stages['list']!;
    final supportsRating = engine.booru.capabilities.ratingFilter;
    current['ratingFilter'] = supportsRating ? 's' : 'unsupported';
    BooruPageResult result;
    try {
      result = await repo
          .searchPosts(BooruQuery(
              tags: '', limit: 2, rating: supportsRating ? 's' : null))
          .timeout(phaseLimit(), onTimeout: () {
        api?.close(force: true);
        throw TimeoutException('list_deadline');
      });
    } catch (error) {
      current.addAll({'status': 'failed', 'reason': _errorKind(error)});
      return report;
    }
    final posts = result.posts.take(2).toList();
    current.addAll({
      'status': posts.isEmpty ? 'unknown' : 'passed',
      'reason': posts.isEmpty ? 'empty_list' : 'parsed_list',
      'postCount': posts.length
    });
    if (posts.isEmpty) return report;
    final first = posts.first;
    final dynamicMedia =
        preset.type == BooruType.shimmie2 || preset.type == BooruType.kvs;
    String? resolved;
    if (dynamicMedia) {
      current = stages['resolve']!;
      final page = first.postUrl;
      if (page == null || page.isEmpty) {
        current['reason'] = 'missing_post_page';
      } else {
        try {
          resolved = await repo.resolveMediaUrl(page).timeout(phaseLimit(),
              onTimeout: () {
            api?.close(force: true);
            throw TimeoutException('resolve_deadline');
          });
          final requests = current['requests'] as List<_Json>;
          final requestFailed = requests.any((r) =>
              r['error'] != null ||
              (r['http'] is int && (r['http'] as int) >= 400));
          current.addAll({
            'status': requestFailed
                ? 'failed'
                : resolved == null || resolved.isEmpty
                    ? 'unknown'
                    : 'passed',
            'reason': requestFailed
                ? 'request_failed'
                : resolved == null || resolved.isEmpty
                    ? 'no_resolved_candidate'
                    : 'resolved_http_candidate'
          });
        } catch (error) {
          current.addAll({'status': 'failed', 'reason': _errorKind(error)});
        }
      }
    } else {
      stages['resolve']!['reason'] = 'not_required';
    }

    media = DioFactory.createDownload(headers: {
      ...engine.booru.defaultHeaders,
      ...repo.mediaHeaders,
      if (permalinkOf(first).isNotEmpty) 'Referer': permalinkOf(first),
    });
    media.options.connectTimeout = const Duration(seconds: 10);
    media.options.receiveTimeout = const Duration(seconds: 10);
    _observe(media, () => current);
    final candidates = {
      'thumbnail': first.thumbnailUrl,
      'preview': resolved ?? previewUrlOf(first, preferOriginal: false),
      'download': resolved ?? downloadUrlOf(first),
    };
    final checked = <String, _Json>{};
    for (final name in ['thumbnail', 'preview', 'download']) {
      current = stages[name]!;
      if (clock.elapsedMilliseconds >= 30000) {
        current['reason'] = 'site_deadline';
        continue;
      }
      final url = candidates[name]!;
      if (url.isNotEmpty && checked.containsKey(url)) {
        current.addAll({
          ...checked[url]!,
          'requests': <_Json>[],
          'reusedStage': checked[url]!['stage']
        });
        current.remove('stage');
        continue;
      }
      await _media(media, url, current, phaseLimit());
      if (url.isNotEmpty) checked[url] = {...current, 'stage': name};
    }
  } catch (error) {
    current.addAll({'status': 'failed', 'reason': _errorKind(error)});
  } finally {
    timer.cancel();
    api?.close(force: true);
    media?.close(force: true);
    clock.stop();
  }
  return report;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bounded live registry list and media availability report', () async {
    // Widget tests replace HttpClient with HTTP 400; restore the real app transport.
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    final container = ProviderContainer();
    final previousDoh = DioFactory.sharedDohResolver;
    final results = List<_Json?>.filled(kSitePresets.length, null);
    Directory? settingsDir;
    final endpointResults = <Map<String, Object?>>[];
    _ObservedDoh? observed;
    String? selectedEndpoint;
    try {
      if (_useDoh) {
        settingsDir = Directory.systemTemp.createTempSync('engine_doh_live');
        Hive.init(settingsDir.path);
        await Hive.openBox(HiveSetup.settingsBoxName);
        final candidates = _customDoh.isEmpty
            ? kDohPresets
            : [const DohPreset('custom', 'Custom', _customDoh)];
        final probes = await Future.wait(candidates.map((preset) async {
          final resolver = DohResolver(
              enabled: true,
              endpoint: preset.endpoint,
              timeout: const Duration(seconds: 3));
          final clock = Stopwatch()..start();
          final address = await resolver.lookup('safebooru.org');
          return <String, Object?>{
            'provider': preset.id,
            'endpoint': preset.endpoint,
            'address': address?.address,
            'status': address == null ? 'failed' : 'passed',
            'elapsedMs': clock.elapsedMilliseconds,
          };
        }));
        endpointResults.addAll(probes);
        final working = probes
            .where((probe) => probe['status'] == 'passed')
            .toList()
          ..sort((a, b) =>
              (a['elapsedMs'] as int).compareTo(b['elapsedMs'] as int));
        selectedEndpoint = working.isEmpty
            ? candidates.first.endpoint
            : working.first['endpoint'] as String;
        await HiveSetup.settingsBox.put('app_settings', {
          'dohEnabled': true,
          'dohEndpoint': selectedEndpoint,
          'hostsEnabled': false,
        });
      }
      final registry = container.read(booruRegistryProvider);
      if (_useDoh) {
        observed = _ObservedDoh();
        DioFactory.sharedDohResolver = observed;
      }
      var next = 0;
      Future<void> worker() async {
        while (next < kSitePresets.length) {
          final index = next++;
          results[index] = await _site(registry, kSitePresets[index]);
        }
      }

      await Future.wait([worker(), worker()]);
      const reportPath = _useDoh
          ? 'build/engine_availability_doh.json'
          : 'build/engine_availability.json';
      if (_useDoh) {
        await File('build/doh_live_diagnostics.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'sampledAt': DateTime.now().toIso8601String(),
            'selectedEndpoint': selectedEndpoint,
            'endpointProbes': endpointResults,
            'lookups': observed!.events,
          }),
        );
      }
      final file = File(reportPath);
      await file.parent.create(recursive: true);
      await file
          .writeAsString(const JsonEncoder.withIndent('  ').convert(results));
      final report = jsonDecode(await file.readAsString()) as List;
      expect(report.length, kSitePresets.length);
      expect(report.whereType<Map>().map((r) => r['site']).toSet(),
          kSitePresets.map((p) => p.name).toSet());
      for (final entry in report.cast<Map>()) {
        expect(entry['engine'], isNotEmpty);
        final stages = entry['stages'] as Map;
        expect(stages.keys.toSet(), _stageNames.toSet());
        for (final stage in stages.values.cast<Map>()) {
          expect(stage['status'], isIn(['passed', 'failed', 'unknown']));
          expect(stage['reason'], isNotEmpty);
          expect(stage['requests'], isA<List>());
        }
      }
      // A passing test means the report is complete, never that the network passed.
      // ignore: avoid_print
      print('Live engine report: ${report.length} sites; $reportPath');
    } finally {
      container.dispose();
      DioFactory.sharedDohResolver = previousDoh;
      HttpOverrides.global = previousOverrides;
      if (settingsDir != null) {
        await Hive.deleteFromDisk();
        settingsDir.deleteSync(recursive: true);
      }
    }
  },
      skip: _enabled
          ? false
          : 'Enable explicitly with --dart-define=boorunova.liveMedia=true',
      timeout: const Timeout(Duration(minutes: 5)));
}
