import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/network/file_downloader.dart';

void main() {
  test(
    'failed download stops its progress timer and closes the stream',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((request) async {
        if (request.method == 'HEAD') {
          request.response.headers.contentLength = 1024;
          await request.response.close();
        } else {
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
        }
      });

      final tempDir = Directory.systemTemp.createTempSync('venera-fd-test-');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final downloader = FileDownloader(
        'http://127.0.0.1:${server.port}/file.bin',
        '${tempDir.path}/file.bin',
      );

      final done = Completer<void>();
      Object? error;
      downloader.start().listen(
        (_) {},
        onError: (Object e, StackTrace s) {
          error = e;
        },
        onDone: done.complete,
      );

      await done.future.timeout(const Duration(seconds: 10));
      expect(error, isNotNull);

      // A leftover periodic timer would fire here and add to the closed stream
      // controller, producing an uncaught StateError that fails this test.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      await downloader.stop();
    },
  );

  test(
    'a failed block waits for other in-flight blocks before reporting error',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final allDataRequestsSeen = Completer<void>();
      final releaseHeldBlocks = Completer<void>();
      var dataRequests = 0;

      server.listen((request) async {
        if (request.method == 'HEAD') {
          request.response.headers.contentLength = 64 * 1024 * 1024 + 1;
          await request.response.close();
          return;
        }
        dataRequests++;
        if (dataRequests == 4 && !allDataRequestsSeen.isCompleted) {
          allDataRequestsSeen.complete();
        }
        await allDataRequestsSeen.future;
        final range = request.headers.value('range') ?? '';
        if (range.startsWith('bytes=0-')) {
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
        } else {
          await releaseHeldBlocks.future;
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
        }
      });
      addTearDown(() async {
        if (!releaseHeldBlocks.isCompleted) {
          releaseHeldBlocks.complete();
        }
        await server.close(force: true);
      });

      final tempDir = Directory.systemTemp.createTempSync('venera-fd-test-');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final downloader = FileDownloader(
        'http://127.0.0.1:${server.port}/file.bin',
        '${tempDir.path}/file.bin',
      );

      final done = Completer<void>();
      Object? error;
      downloader.start().listen(
        (_) {},
        onError: (Object e, StackTrace s) {
          error = e;
        },
        onDone: () {
          if (!done.isCompleted) {
            done.complete();
          }
        },
      );

      await allDataRequestsSeen.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 500));

      // The first block failed, but the other in-flight blocks have not
      // finished yet, so the error must not be reported / file closed yet.
      expect(done.isCompleted, isFalse);
      expect(error, isNull);

      releaseHeldBlocks.complete();
      await done.future.timeout(const Duration(seconds: 10));
      expect(error, isNotNull);
      await downloader.stop();
    },
  );
}
