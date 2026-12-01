// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/provider/download_transfers.dart';
import 'package:boorunova/presentation/screens/downloads/download_filters.dart';
import 'package:flutter_test/flutter_test.dart';

/// 下载记录搜索（新功能迭代）：文件名/URL/站点/帖子多关键词 AND。
void main() {
  DownloadEntry entry(
    String postId, {
    String serverId = 'srv-a',
    String path = '/tmp/a.jpg',
  }) =>
      DownloadEntry(
        postId: postId,
        serverId: serverId,
        imageUrl: 'https://x.test/$postId.jpg?token=1',
        localPath: path,
        downloadedAt: DateTime(2026),
      );

  test('文件名优先取本地路径，空路径退回 URL', () {
    expect(downloadEntryFileName(entry('1', path: '/tmp/cat.jpg')),
        'cat.jpg');
    expect(downloadEntryFileName(entry('2', path: '')), '2.jpg');
    expect(downloadEntryKey(entry('3', serverId: 'b')), 'b|3');
  });

  test('失败任务可按原因筛选，null 返回全部', () {
    final items = [
      TransferItem(
        url: 'a',
        postId: 'a',
        state: TransferState.failed,
        failure: DownloadFailure.network,
        updatedAt: DateTime(2026),
      ),
      TransferItem(
        url: 'b',
        postId: 'b',
        state: TransferState.failed,
        failure: DownloadFailure.notFound,
        updatedAt: DateTime(2026),
      ),
      TransferItem(
        url: 'c',
        postId: 'c',
        updatedAt: DateTime(2026),
      ),
    ];
    expect(filterFailedTransfers(items), hasLength(3));
    expect(
      filterFailedTransfers(items, failure: DownloadFailure.notFound)
          .map((e) => e.postId),
      ['b'],
    );
  });

  test('多关键词 AND 匹配文件名/URL/站点/帖子 id', () {
    final entries = [
      entry('cat', path: '/tmp/cat_ears.jpg'),
      entry('dog', serverId: 'srv-b', path: '/tmp/dog.jpg'),
    ];
    expect(filterDownloadEntries(entries), hasLength(2));
    expect(
      filterDownloadEntries(entries, query: 'cat').map((e) => e.postId),
      ['cat'],
    );
    expect(
      filterDownloadEntries(entries, query: 'srv-b dog').map((e) => e.postId),
      ['dog'],
    );
    expect(
      filterDownloadEntries(entries, query: 'x.test cat').map((e) => e.postId),
      ['cat'],
    );
    expect(filterDownloadEntries(entries, query: 'missing'), isEmpty);
  });
}
