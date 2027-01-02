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
}
