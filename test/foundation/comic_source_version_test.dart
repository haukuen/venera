import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';

void main() {
  group('compareSemVer', () {
    test('compares numeric segments', () {
      expect(compareSemVer('1.2.0', '1.1.9'), isTrue);
      expect(compareSemVer('1.1.9', '1.2.0'), isFalse);
      expect(compareSemVer('1.2.0', '1.2.0'), isFalse);
    });

    test('pads missing segments with zero', () {
      expect(compareSemVer('1.2', '1.2.0'), isFalse);
      expect(compareSemVer('1.2', '1.1.9'), isTrue);
      expect(compareSemVer('2', '1.9.9'), isTrue);
    });

    test('ignores build metadata', () {
      expect(compareSemVer('1.2.3+4', '1.2.3'), isFalse);
      expect(compareSemVer('1.2.4+1', '1.2.3'), isTrue);
      expect(isValidSemVer('1.2.3+build.5'), isTrue);
    });

    test('keeps prerelease and hotfix ordering', () {
      expect(compareSemVer('1.2.3-beta', '1.2.3-alpha'), isTrue);
      expect(compareSemVer('1.2.3', '1.2.3-beta'), isTrue);
      expect(compareSemVer('1.2.3-beta', '1.2.3'), isFalse);
      expect(compareSemVer('1.2.3-hotfix', '1.2.3'), isTrue);
      expect(compareSemVer('1.2.3', '1.2.3-hotfix'), isFalse);
      expect(compareSemVer('1.2.3-rc.1', '1.2.3'), isFalse);
    });

    test('invalid versions compare as not greater instead of throwing', () {
      expect(compareSemVer('', '1.0.0'), isFalse);
      expect(compareSemVer('1.0.0', ''), isFalse);
      expect(compareSemVer('1.0.0', 'abc'), isFalse);
      expect(compareSemVer('1.x.0', '1.0.0'), isFalse);
      expect(compareSemVer('1.0.0', '1.0.0-'), isFalse);
      expect(isValidSemVer(''), isFalse);
      expect(isValidSemVer('1.x.0'), isFalse);
      expect(isValidSemVer('1.0'), isTrue);
      expect(isValidSemVer('1.0.0-rc.1'), isTrue);
    });
  });

  group('isUpdateEffectiveVersion', () {
    test('rejects stale same-version download while an update is pending', () {
      expect(isUpdateEffectiveVersion('2.0.0', '1.0.0', '2.0.0'), isTrue);
      expect(isUpdateEffectiveVersion('1.5.0', '1.0.0', '2.0.0'), isTrue);
      expect(isUpdateEffectiveVersion('1.0.0', '1.0.0', '2.0.0'), isFalse);
      expect(isUpdateEffectiveVersion('0.9.0', '1.0.0', '2.0.0'), isFalse);
      expect(isUpdateEffectiveVersion('bad', '1.0.0', '2.0.0'), isFalse);
    });

    test('allows reinstalling the same version on manual update', () {
      expect(isUpdateEffectiveVersion('1.0.0', '1.0.0', null), isTrue);
      expect(isUpdateEffectiveVersion('1.1.0', '1.0.0', null), isTrue);
      expect(isUpdateEffectiveVersion('0.9.0', '1.0.0', null), isFalse);
      expect(isUpdateEffectiveVersion('bad', '1.0.0', null), isFalse);
    });
  });

  group('ComicSourceManager update state', () {
    final manager = ComicSourceManager();

    tearDown(() {
      manager.setAvailableUpdates({});
      manager.replaceUpdateUrls({});
    });

    test('setAvailableUpdates drops stale entries', () {
      manager.setAvailableUpdates({'a': '2.0.0', 'b': '3.0.0'});
      manager.setAvailableUpdates({'b': '3.1.0'});
      expect(manager.availableUpdates, {'b': '3.1.0'});
    });

    test('updateAvailableUpdates merges entries', () {
      manager.setAvailableUpdates({'a': '2.0.0'});
      manager.updateAvailableUpdates({'a': '2.1.0', 'b': '1.0.0'});
      expect(manager.availableUpdates, {'a': '2.1.0', 'b': '1.0.0'});
    });

    test('replaceUpdateUrls drops URLs of removed list entries', () {
      manager.setUpdateUrl('a', 'https://example.com/a.js');
      manager.replaceUpdateUrls({'b': 'https://example.com/b.js'});
      expect(manager.updateUrlFor('a'), isNull);
      expect(manager.updateUrlFor('b'), 'https://example.com/b.js');
    });
  });
}
