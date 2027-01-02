import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';

ComicSource _source(String key) {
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
    null,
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

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('venera-source-save-test-');
    App.dataPath = tempDir.path;
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('saveData completes on later calls after a write failure', () async {
    // A plain file at the directory path makes creating comic_source/<key>.data
    // fail, simulating a transient disk/permission error.
    File('${tempDir.path}/comic_source').writeAsStringSync('blocker');

    final source = _source('mock-save-failure');
    await source.saveData().timeout(const Duration(seconds: 5));

    // The old implementation left _isSaving set forever, so this second call
    // spun in its wait loop without ever completing.
    await source.saveData().timeout(const Duration(seconds: 5));
  });
}
