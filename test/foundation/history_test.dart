import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _FakeHistoryModel with HistoryMixin {
  _FakeHistoryModel({required this.id, required this.historyType});

  @override
  final String id;

  @override
  final HistoryType historyType;

  @override
  String get title => 'Comic $id';

  @override
  String? get subTitle => 'Author $id';

  @override
  String get cover => 'cover-$id';
}

History _makeHistory({
  required String id,
  required ComicType type,
  int ep = 1,
  int page = 1,
  Set<String>? readChapters,
  DateTime? time,
}) {
  return History.fromModel(
    model: _FakeHistoryModel(id: id, historyType: type),
    ep: ep,
    page: page,
    readChapters: readChapters,
    time: time,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late HistoryManager manager;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('venera-history-test-');
    PathProviderPlatform.instance = _TestPathProviderPlatform(tempDir.path);
    App.dataPath = tempDir.path;

    HistoryManager.cache = null;
    manager = HistoryManager();
    await appdata.init();
    await manager.init();
    await pumpEventQueue();
  });

  tearDown(() {
    if (manager.isInitialized) {
      manager.close();
    }
    HistoryManager.cache = null;
    final favorites = LocalFavoritesManager.cache;
    if (favorites != null && favorites.isInitialized) {
      favorites.close();
    }
    LocalFavoritesManager.cache = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('HistoryManager cache isolation by (id, type)', () {
    test(
      'stores and finds same comic id across different sources separately',
      () {
        final typeA = ComicType.fromKey('source_a');
        final typeB = ComicType.fromKey('source_b');

        final historyA = _makeHistory(id: '42', type: typeA, ep: 2, page: 10);
        final historyB = _makeHistory(id: '42', type: typeB, ep: 5, page: 20);

        manager.addHistory(historyA);
        manager.addHistory(historyB);

        final foundA = manager.find('42', typeA);
        final foundB = manager.find('42', typeB);

        expect(foundA, isNotNull);
        expect(foundB, isNotNull);
        expect(foundA!.ep, 2);
        expect(foundA.page, 10);
        expect(foundB!.ep, 5);
        expect(foundB.page, 20);
      },
    );

    test('removing one source evicts only that (id, type) cache entry', () {
      final typeA = ComicType.fromKey('source_a');
      final typeB = ComicType.fromKey('source_b');

      manager.addHistory(_makeHistory(id: '42', type: typeA, ep: 1, page: 3));
      manager.addHistory(_makeHistory(id: '42', type: typeB, ep: 4, page: 8));

      manager.remove('42', typeA);

      expect(manager.find('42', typeA), isNull);
      final remaining = manager.find('42', typeB);
      expect(remaining, isNotNull);
      expect(remaining!.ep, 4);
      expect(remaining.page, 8);
    });

    test('addHistoryAsync persists and caches by (id, type)', () async {
      final typeA = ComicType.fromKey('source_a');
      final typeB = ComicType.fromKey('source_b');

      final historyA = _makeHistory(id: '99', type: typeA, ep: 3, page: 7);
      final historyB = _makeHistory(id: '99', type: typeB, ep: 6, page: 12);

      await manager.addHistoryAsync(historyA);
      await manager.addHistoryAsync(historyB);

      expect(manager.find('99', typeA)?.page, 7);
      expect(manager.find('99', typeB)?.page, 12);
    });
  });

  group('HistoryManager.findLatest', () {
    test('ignores (0, 0) placeholder when database is empty', () {
      final type = ComicType.fromKey('source_a');
      final placeholder = _makeHistory(
        id: '10',
        type: type,
        ep: 0,
        page: 0,
        time: DateTime.fromMillisecondsSinceEpoch(2000),
      );

      expect(manager.findLatest(placeholder, '10', type), isNull);
    });

    test('does not let (0, 0) placeholder mask a persisted record', () {
      final type = ComicType.fromKey('source_a');
      final saved = _makeHistory(
        id: '10',
        type: type,
        ep: 2,
        page: 5,
        time: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      manager.addHistory(saved);

      final placeholder = _makeHistory(
        id: '10',
        type: type,
        ep: 0,
        page: 0,
        time: DateTime.fromMillisecondsSinceEpoch(5000),
      );

      final latest = manager.findLatest(placeholder, '10', type);
      expect(latest, isNotNull);
      expect(latest!.ep, 2);
      expect(latest.page, 5);
    });

    test('prefers in-memory current when at least as new as database', () {
      final type = ComicType.fromKey('source_a');
      final persisted = _makeHistory(
        id: '11',
        type: type,
        ep: 1,
        page: 2,
        time: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      manager.addHistory(persisted);
      // Clear in-memory cache so find() reads from SQLite.
      manager.cachedHistories.clear();

      final inMemory = _makeHistory(
        id: '11',
        type: type,
        ep: 1,
        page: 9,
        time: DateTime.fromMillisecondsSinceEpoch(2000),
      );

      final latest = manager.findLatest(inMemory, '11', type);
      expect(identical(latest, inMemory), isTrue);
      expect(latest!.page, 9);
    });

    test('prefers newer database record over stale in-memory instance', () {
      final type = ComicType.fromKey('source_a');
      final stale = _makeHistory(
        id: '12',
        type: type,
        ep: 1,
        page: 2,
        time: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      final synced = _makeHistory(
        id: '12',
        type: type,
        ep: 4,
        page: 15,
        time: DateTime.fromMillisecondsSinceEpoch(3000),
      );
      manager.addHistory(synced);

      final latest = manager.findLatest(stale, '12', type);
      expect(latest, isNotNull);
      expect(latest!.ep, 4);
      expect(latest.page, 15);
    });

    test(
      'retains non-placeholder current when database row is not yet written',
      () {
        final type = ComicType.fromKey('source_a');
        final inMemory = _makeHistory(
          id: '13',
          type: type,
          ep: 1,
          page: 4,
          readChapters: {'1'},
        );

        final latest = manager.findLatest(inMemory, '13', type);
        expect(identical(latest, inMemory), isTrue);
      },
    );
  });

  group('HistoryManager.clearExpiredHistory', () {
    test('keeps expired progress for favorited comics only', () async {
      final favorites = LocalFavoritesManager();
      await favorites.init();
      favorites.createFolder('Default');
      final typeA = ComicType.fromKey('source_a');
      final typeB = ComicType.fromKey('source_b');
      expect(
        favorites.addComic(
          'Default',
          FavoriteItem(
            id: 'fav',
            name: 'Fav',
            coverPath: '',
            author: '',
            type: typeA,
            tags: const [],
          ),
        ),
        isTrue,
      );
      expect(favorites.isExist('fav', typeA), isTrue);

      final old = DateTime.now().subtract(const Duration(days: 30));
      manager.addHistory(
        _makeHistory(
          id: 'fav',
          type: typeA,
          ep: 3,
          page: 12,
          readChapters: {'1', '2'},
          time: old,
        ),
      );
      manager.addHistory(
        _makeHistory(id: 'fav', type: typeB, ep: 2, page: 5, time: old),
      );
      manager.addHistory(
        _makeHistory(id: 'other', type: typeA, ep: 1, page: 2, time: old),
      );
      manager.addHistory(
        _makeHistory(
          id: 'recent',
          type: typeA,
          ep: 1,
          page: 1,
          time: DateTime.now(),
        ),
      );

      manager.clearExpiredHistory(7);

      final kept = manager.find('fav', typeA);
      expect(kept, isNotNull);
      expect(kept!.ep, 3);
      expect(kept.page, 12);
      expect(kept.readEpisode, {'1', '2'});
      expect(manager.find('fav', typeB), isNull);
      expect(manager.find('other', typeA), isNull);
      expect(manager.find('recent', typeA), isNotNull);
    });
  });

  group('HistoryManager.deleteRevision', () {
    test(
      'increments on remove, clearHistory, batchDeleteHistories, and close',
      () async {
        final type = ComicType.fromKey('source_a');
        final initialRevision = manager.deleteRevision;

        manager.addHistory(_makeHistory(id: '1', type: type, ep: 1, page: 1));
        expect(manager.deleteRevision, initialRevision);

        manager.remove('1', type);
        expect(manager.deleteRevision, initialRevision + 1);

        manager.addHistory(_makeHistory(id: '2', type: type, ep: 1, page: 1));
        manager.batchDeleteHistories([ComicID(type, '2')]);
        expect(manager.deleteRevision, initialRevision + 2);

        manager.addHistory(_makeHistory(id: '3', type: type, ep: 1, page: 1));
        manager.clearHistory();
        expect(manager.deleteRevision, initialRevision + 3);

        manager.close();
        expect(manager.deleteRevision, initialRevision + 4);
        await manager.init();
        expect(manager.deleteRevision, initialRevision + 4);
      },
    );
  });
}
