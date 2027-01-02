import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/local.dart';

void main() {
  test(
    'saveCurrentDownloadingTasks does not propagate write failures',
    () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'venera-local-save-test-',
      );
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });
      App.dataPath = tempDir.path;
      LocalManager().downloadingTasks.clear();

      // A directory at the target path makes the atomic rename fail.
      Directory('${tempDir.path}/downloading_tasks.json').createSync();

      await expectLater(
        LocalManager().saveCurrentDownloadingTasks(),
        completes,
      );
      await expectLater(
        LocalManager().saveCurrentDownloadingTasks(),
        completes,
      );
    },
  );
}
