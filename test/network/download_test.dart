import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';

const _chapters = {'c1': 'Chapter 1', 'c2': 'Chapter 2', 'c3': 'Chapter 3'};

const _pagesPerChapter = 2;

// PNG signature, enough for the downloader to detect the file type.
const _png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

List<String> _pages(String chapter) {
  return [
    for (var i = 0; i < _pagesPerChapter; i++)
      'https://example.invalid/$chapter/$i.png',
  ];
}

ComicSource _mockSource(String key, LoadComicPagesFunc loadComicPages) {
  return ComicSource(
    'Mock $key',
    key,
    null,
    null,
    null,
    null,
    const [],
    null,
    null,
    null,
    null,
    loadComicPages,
    null,
    null,
    'mock',
    'mock',
    '1.0',
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    false,
    false,
    null,
    null,
  );
}

/// Puts every page into the image cache so the task never touches the network.
Future<void> _cacheImages(String key, String comicId) async {
  for (var chapter in _chapters.keys) {
    for (var image in _pages(chapter)) {
      await CacheManager().writeCache('$image@$key@$comicId@$chapter', _png);
    }
  }
}

/// Builds a task the way it is restored from disk, with the comic info and
/// cover already resolved, so only the image lists and images are left.
ImagesDownloadTask _task(String key, String comicId) {
  final dir = Directory('${LocalManager().path}/$comicId')
    ..createSync(recursive: true);
  final cover = File('${dir.path}/cover.png')..writeAsBytesSync(_png);
  return ImagesDownloadTask.fromJson({
    'type': 'ImagesDownloadTask',
    'source': key,
    'comicId': comicId,
    'comic': <String, dynamic>{
      'title': 'Comic $comicId',
      'cover': 'cover',
      'tags': <String, dynamic>{},
      'sourceKey': key,
      'comicId': comicId,
      'chapters': _chapters,
    },
    'chapters': null,
    'path': dir.path,
    'cover': 'file://${cover.path}',
    'images': null,
    'downloadedCount': 0,
    'totalCount': 0,
    'index': 0,
    'chapter': 0,
  })!;
}

Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for the download task');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void _expectAllChaptersDownloaded(String key, String comicId) {
  final local = LocalManager().find(comicId, ComicType(key.hashCode));
  expect(local, isNotNull);
  expect(local!.downloadedChapters, unorderedEquals(_chapters.keys));
  for (var chapter in _chapters.keys) {
    final dir = Directory('${local.baseDir}/$chapter');
    expect(dir.existsSync(), isTrue, reason: 'missing directory for $chapter');
    expect(dir.listSync(), hasLength(_pagesPerChapter));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('venera-download-test-');
    App.dataPath = tempDir.path;
    App.cachePath = tempDir.path;
    CacheManager.instance = null;
    // LocalManager.init() never completes in the test VM: its last step waits
    // for ComicSourceManager, which needs the JS engine. The database and the
    // storage path, which are all the download task uses, are ready before it.
    unawaited(LocalManager().init());
    await _waitUntil(() => Directory('${tempDir.path}/local').existsSync());
    await pumpEventQueue();
  });

  tearDown(() {
    LocalManager().downloadingTasks.clear();
    ComicSourceManager().all().forEach((source) {
      if (source.key.startsWith('mock-')) {
        ComicSourceManager().remove(source.key);
      }
    });
  });

  tearDownAll(() async {
    // Close every database holding files in the temp directory, otherwise
    // Windows refuses to delete it and the directory is left behind.
    LocalManager().dispose();
    CacheManager().close();
    await pumpEventQueue();
    tempDir.deleteSync(recursive: true);
  });

  test(
    'retrying after an image list fails to load downloads every chapter',
    () async {
      const key = 'mock-download-retry';
      const comicId = 'retry-comic';
      var failChapter2 = true;
      final requested = <String?>[];
      ComicSourceManager().add(
        _mockSource(key, (id, ep) async {
          requested.add(ep);
          if (ep == 'c2' && failChapter2) {
            return Res.error('network error');
          }
          return Res(_pages(ep!));
        }),
      );
      await _cacheImages(key, comicId);
      final task = _task(key, comicId);

      LocalManager().addTask(task);
      await _waitUntil(() => task.isError);
      expect(LocalManager().find(comicId, ComicType(key.hashCode)), isNull);

      failChapter2 = false;
      requested.clear();
      task.resume();
      await _waitUntil(() => LocalManager().downloadingTasks.isEmpty);

      // The list already fetched for c1 is kept; only the rest is requested.
      expect(requested, ['c2', 'c3']);
      _expectAllChaptersDownloaded(key, comicId);
    },
  );

  test(
    'resuming after a pause while loading image lists downloads every chapter',
    () async {
      const key = 'mock-download-pause';
      const comicId = 'pause-comic';
      late ImagesDownloadTask task;
      var pauseOnChapter2 = true;
      ComicSourceManager().add(
        _mockSource(key, (id, ep) async {
          if (ep == 'c2' && pauseOnChapter2) {
            pauseOnChapter2 = false;
            task.pause();
          }
          return Res(_pages(ep!));
        }),
      );
      await _cacheImages(key, comicId);
      task = _task(key, comicId);

      LocalManager().addTask(task);
      await _waitUntil(() => task.isPaused);
      await pumpEventQueue();

      task.resume();
      await _waitUntil(() => LocalManager().downloadingTasks.isEmpty);

      _expectAllChaptersDownloaded(key, comicId);
    },
  );
}
