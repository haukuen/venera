import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/utils/auth_storage.dart';
import 'package:venera/utils/io.dart';

import '../support/app_test_harness.dart';

List<String> _names(Directory dir) =>
    dir
        .listSync()
        .map((e) => e.path.split(Platform.pathSeparator).last)
        .toList()
      ..sort();

void main() {
  group('File.writeAsStringAtomic', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('venera_atomic_write_test');
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('creates the target when it does not exist', () async {
      final target = File('${dir.path}/target.json');
      await target.writeAsStringAtomic('{"a":1}');
      expect(await target.readAsString(), '{"a":1}');
      expect(_names(dir), ['target.json']);
    });

    test('replaces an existing target and leaves no temp files', () async {
      final target = File('${dir.path}/target.json');
      await target.writeAsString('old content');
      await target.writeAsStringAtomic('new content');
      expect(await target.readAsString(), 'new content');
      expect(_names(dir), ['target.json']);
    });

    test('keeps the original target when rename fails', () async {
      final target = Directory('${dir.path}/target');
      await target.create();
      final inner = File('${target.path}/keep.txt');
      await inner.writeAsString('original');

      await expectLater(
        File(target.path).writeAsStringAtomic('replacement'),
        throwsA(isA<FileSystemException>()),
      );

      expect(target.existsSync(), isTrue);
      expect(await inner.readAsString(), 'original');
      expect(_names(dir), ['target']);
    });

    test('keeps the existing file when writing the temp file fails', () async {
      final blocker = File('${dir.path}/blocker');
      await blocker.writeAsString('original');

      await expectLater(
        File('${blocker.path}/target.json').writeAsStringAtomic('data'),
        throwsA(isA<FileSystemException>()),
      );

      expect(await blocker.readAsString(), 'original');
      expect(_names(dir), ['blocker']);
    });
  });

  group('Appdata.saveData', () {
    setUpAll(() async {
      await initAppForTest();
    });

    test('serializes concurrent calls and writes the latest state', () async {
      final futures = <Future<void>>[];
      for (var i = 0; i < 10; i++) {
        appdata.searchHistory = ['entry-$i'];
        appdata.settings['atomicTestValue'] = i;
        futures.add(appdata.saveData(false));
      }
      await Future.wait(futures);

      final file = File('${App.dataPath}/appdata.json');
      final decoded = jsonDecode(await file.readAsString()) as Map;
      expect(decoded['searchHistory'], equals(['entry-9']));
      expect((decoded['settings'] as Map)['atomicTestValue'], equals(9));
      final leftovers = _names(
        Directory(App.dataPath),
      ).where((name) => name.contains('.tmp.'));
      expect(leftovers, isEmpty);
    });
  });

  group('AuthStorage', () {
    setUpAll(() async {
      await initAppForTest();
    });

    test('setPin and clearPin persist atomically', () async {
      await AuthStorage.init();
      await AuthStorage.setPin('1234');
      expect(AuthStorage.hasPin, isTrue);
      expect(AuthStorage.verifyPin('1234'), isTrue);
      expect(AuthStorage.verifyPin('0000'), isFalse);

      await AuthStorage.init();
      expect(AuthStorage.hasPin, isTrue);
      expect(AuthStorage.verifyPin('1234'), isTrue);
      expect(
        _names(
          Directory(App.dataPath),
        ).where((name) => name.startsWith('auth.json.tmp.')),
        isEmpty,
      );

      await AuthStorage.clearPin();
      await AuthStorage.init();
      expect(AuthStorage.hasPin, isFalse);
      expect(AuthStorage.verifyPin('1234'), isFalse);
      expect(
        _names(
          Directory(App.dataPath),
        ).where((name) => name.startsWith('auth.json.tmp.')),
        isEmpty,
      );
    });
  });
}
