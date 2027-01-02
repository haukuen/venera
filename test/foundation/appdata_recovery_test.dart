import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('venera-appdata-test-');
    App.dataPath = tempDir.path;
    PathProviderPlatform.instance = _TestPathProviderPlatform(tempDir.path);
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('corrupt appdata files are kept as .bak instead of deleted', () async {
    final appdataFile = File('${tempDir.path}/appdata.json')
      ..writeAsStringSync('{not valid json');
    final implicitFile = File('${tempDir.path}/implicitData.json')
      ..writeAsStringSync('{also broken');

    await appdata.init();

    expect(appdata.searchHistory, isEmpty);
    final appdataBackup = File('${appdataFile.path}.bak');
    expect(appdataBackup.existsSync(), isTrue);
    expect(appdataBackup.readAsStringSync(), '{not valid json');
    final implicitBackup = File('${implicitFile.path}.bak');
    expect(implicitBackup.existsSync(), isTrue);
    expect(implicitBackup.readAsStringSync(), '{also broken');
  });
}
