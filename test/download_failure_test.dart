// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 下载失败原因与判重（OPT B1-3 的第一批）。
///
/// 两件事必须锁住：
///  1. 底层异常能被归类成「可操作」的原因（404 重试无意义、403 要登录、
///     429 要等、磁盘满要清理），UI 文案随之一一对应；
///  2. 「已保存过」必须同时满足「有记录」和「文件还在」——否则文件被系统
///     清掉后，用户永远下不了这张图。
DioException _dio({int? status, DioExceptionType? type}) => DioException(
      requestOptions: RequestOptions(path: 'https://x.test/a.jpg'),
      type: type ?? DioExceptionType.badResponse,
      response: status == null
          ? null
          : Response(
              requestOptions: RequestOptions(path: 'https://x.test/a.jpg'),
              statusCode: status,
            ),
    );

void main() {
  group('失败原因归类', () {
    test('HTTP 状态码', () {
      expect(classifyDownloadError(_dio(status: 404)),
          DownloadFailure.notFound);
      expect(classifyDownloadError(_dio(status: 410)),
          DownloadFailure.notFound);
      expect(classifyDownloadError(_dio(status: 401)),
          DownloadFailure.forbidden);
      expect(classifyDownloadError(_dio(status: 403)),
          DownloadFailure.forbidden);
      expect(classifyDownloadError(_dio(status: 429)),
          DownloadFailure.rateLimited);
      expect(
          classifyDownloadError(_dio(status: 500)), DownloadFailure.server);
    });

    test('连接类异常 → 网络', () {
      for (final type in [
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.connectionError,
      ]) {
        expect(classifyDownloadError(_dio(type: type)),
            DownloadFailure.network,
            reason: '$type 应归为网络问题');
      }
    });

    test('取消、挂起、磁盘满、未知', () {
      expect(
        classifyDownloadError(_dio(type: DioExceptionType.cancel)),
        DownloadFailure.cancelled,
      );
      expect(classifyDownloadError(const DownloadStalledException()),
          DownloadFailure.stalled);
      expect(
        classifyDownloadError(const FileSystemException(
          'write',
          '/tmp/a.jpg',
          OSError('No space left on device', 28),
        )),
        DownloadFailure.diskFull,
      );
      expect(classifyDownloadError(StateError('boom')),
          DownloadFailure.unknown);
    });
  });

  group('结果文案', () {
    DownloadResult failed(DownloadFailure f) =>
        DownloadResult(success: false, failure: f);

    test('每种原因都有独立、可操作的文案', () {
      final messages = <String>{};
      for (final failure in DownloadFailure.values) {
        final message = downloadResultMessage(failed(failure));
        expect(message, isNotEmpty);
        messages.add(message);
      }
      // cancelled 与 unknown 之外的文案不应重复（unknown 走通用「下载失败」）
      expect(messages.length, greaterThanOrEqualTo(
          DownloadFailure.values.length - 1));
    });

    test('成功/已保存/记录失败的文案保持不变', () {
      expect(
        downloadResultMessage(const DownloadResult(success: true)),
        T.savedToGallery,
      );
      expect(
        downloadResultMessage(
            const DownloadResult(success: true, alreadySaved: true)),
        T.alreadySaved,
      );
      expect(
        downloadResultMessage(
            const DownloadResult(success: true, warning: kGalleryRecordFailed)),
        T.savedWithoutRecord,
      );
    });

    test('只有 error 串的老数据仍能兜底', () {
      expect(
        downloadResultMessage(const DownloadResult(
          success: false,
          error: kGalleryPermissionDenied,
        )),
        T.galleryPermissionDenied,
      );
      expect(
        downloadResultMessage(const DownloadResult(
          success: false,
          error: kDownloadStalled,
        )),
        T.downloadStalled,
      );
    });
  });

  group('判重：记录 + 文件都还在才算已保存', () {
    test('文件存在 → 已保存；文件被清理 → 允许重下', () {
      final dir = Directory.systemTemp.createTempSync('boorunova_dl');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
      final entry = DownloadEntry(
        postId: '42',
        imageUrl: 'https://x.test/a.jpg',
        localPath: file.path,
        downloadedAt: DateTime.now(),
        serverId: 'srv',
      );
      expect(ImageDownloader.savedFileStillExists(entry), isTrue);

      file.deleteSync();
      expect(
        ImageDownloader.savedFileStillExists(entry),
        isFalse,
        reason: '文件没了还报「已保存过」，用户就永远下不了这张图',
      );
    });

    test('空路径视为没有文件', () {
      final entry = DownloadEntry(
        postId: '1',
        imageUrl: 'https://x.test/a.jpg',
        localPath: '',
        downloadedAt: DateTime.now(),
      );
      expect(ImageDownloader.savedFileStillExists(entry), isFalse);
    });
  });
}
