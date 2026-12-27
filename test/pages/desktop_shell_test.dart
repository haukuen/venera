import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/categories_page.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/desktop/desktop_shell.dart';
import 'package:venera/pages/desktop/explore_page.dart';
import 'package:venera/pages/desktop/library_page.dart';
import 'package:venera/pages/desktop/sources_page.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/pages/local_comics_page.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/utils/data_sync.dart';

import '../support/app_test_harness.dart';

/// A 1x1 transparent PNG, so a History tile's cover resolves to a real image.
const _kTransparentPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

Comic _comic(String id) =>
    Comic(id, '', 'Title $id', null, null, '', 'test', null, null);

ThemeData _theme() =>
    AppTheme.build(primary: Colors.blue, brightness: Brightness.light);

/// Tears the tree down and drains the image loader's timeout timers, which
/// an empty cover arms (same remedy as component_smoke_test).
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 15));
  await tester.pump(const Duration(seconds: 5));
}

Widget _tileHost(Widget tile) => MaterialApp(
  theme: _theme(),
  // 400px is wider than any grid cell, so the detailed (horizontal) tile
  // lays out without overflow.
  home: Scaffold(
    body: Center(child: SizedBox(width: 400, height: 400, child: tile)),
  ),
);

Iterable<Border> _primaryBorders(WidgetTester tester) {
  final scheme = Theme.of(tester.element(find.byType(ComicTile))).colorScheme;
  return tester
      .widgetList<Container>(find.byType(Container))
      .where((c) => c.decoration is BoxDecoration)
      .map((c) => (c.decoration! as BoxDecoration).border)
      .whereType<Border>()
      .where((b) => b.top.color == scheme.primary);
}

void main() {
  setUpAll(() async {
    await initLocalManagerForTest();
  });

  group('DesktopShell.tabFromInitialPage', () {
    test('maps the legacy Home/Favorites pages to the library tab', () {
      expect(DesktopShell.tabFromInitialPage('0'), 0);
      expect(DesktopShell.tabFromInitialPage('1'), 0);
      expect(DesktopShell.tabFromInitialPage(0), 0);
    });

    test('maps the legacy Explore/Categories pages to the source browser', () {
      expect(DesktopShell.tabFromInitialPage('2'), 1);
      expect(DesktopShell.tabFromInitialPage('3'), 1);
    });

    test('falls back to the library for anything unrecognised', () {
      expect(DesktopShell.tabFromInitialPage(null), 0);
      expect(DesktopShell.tabFromInitialPage('nonsense'), 0);
      expect(DesktopShell.tabFromInitialPage('99'), 0);
    });
  });

  group('LibraryPage layout', () {
    Future<void> pumpLibrary(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: LibraryPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets(
      'shows the side bar and keeps the preview hidden until selected',
      (tester) async {
        await pumpLibrary(tester, const Size(1400, 900));

        expect(find.byType(LibraryPage), findsOneWidget);
        // Quick views are always present; they are entries, not content.
        expect(find.text('All Favorites'), findsWidgets);
        expect(find.text('History'), findsOneWidget);
        expect(find.text('Local'), findsOneWidget);
        // The preview opens on a comic click, so nothing is shown at first.
        expect(find.text('Select a comic to preview'), findsNothing);
        expect(
          find.byTooltip('Click to preview · Double-click to open'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await _settle(tester);
      },
    );

    testWidgets('hides the preview pane when the grid would be too narrow', (
      tester,
    ) async {
      await pumpLibrary(tester, const Size(900, 700));

      expect(find.text('All Favorites'), findsWidgets);
      expect(find.text('Select a comic to preview'), findsNothing);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });
  });

  group('ComicTile desktop selection', () {
    testWidgets('draws no outline when not selected', (tester) async {
      await tester.pumpWidget(_tileHost(ComicTile(comic: _comic('1'))));
      await tester.pump();
      expect(_primaryBorders(tester), isEmpty);
      await _settle(tester);
    });

    testWidgets('draws a primary outline when selected', (tester) async {
      await tester.pumpWidget(
        _tileHost(ComicTile(comic: _comic('1'), selected: true)),
      );
      await tester.pump();
      expect(_primaryBorders(tester), isNotEmpty);
      await _settle(tester);
    });

    testWidgets('a single tap only previews; the double tap opens', (
      tester,
    ) async {
      var taps = 0;
      var doubleTaps = 0;
      await tester.pumpWidget(
        _tileHost(
          ComicTile(
            comic: _comic('1'),
            onTap: () => taps++,
            onDoubleTap: () => doubleTaps++,
          ),
        ),
      );
      await tester.pump();

      // A single tap previews immediately instead of waiting for the
      // double-tap timeout.
      await tester.tap(find.byType(ComicTile));
      await tester.pump();
      expect(taps, 1);
      expect(doubleTaps, 0);
      await tester.pump(const Duration(milliseconds: 400));

      // Two quick taps: the first previews, the second opens.
      taps = 0;
      await tester.tap(find.byType(ComicTile));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byType(ComicTile));
      await tester.pump(const Duration(milliseconds: 400));
      expect(taps, 1, reason: 'only the first click of the pair previews');
      expect(doubleTaps, 1);
      await _settle(tester);
    });
  });

  group('SliverGridComics selection plumbing', () {
    testWidgets('marks only the selectedComic tile', (tester) async {
      final a = _comic('a');
      final b = _comic('b');
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverGridComics(comics: [a, b], selectedComic: b),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final tiles = tester
          .widgetList<ComicTile>(find.byType(ComicTile))
          .toList();
      expect(tiles.length, 2);
      expect(tiles[0].selected, isFalse);
      expect(tiles[1].selected, isTrue);
      await _settle(tester);
    });
  });

  group('FavoritesPage embedded mode', () {
    testWidgets('forwards a tap to onComicTap and does not open', (
      tester,
    ) async {
      // Seed one favorite so the grid has a tile to tap.
      final manager = LocalFavoritesManager();
      if (!manager.existsFolder('smoke')) {
        manager.createFolder('smoke');
      }
      manager.addComic(
        'smoke',
        FavoriteItem(
          id: 'fav-1',
          name: 'Fav One',
          author: '',
          coverPath: '',
          type: const ComicType(0),
          tags: const [],
        ),
      );

      Comic? tapped;
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(
            body: FavoritesPage(
              embedded: true,
              folder: kLocalAllFolderLabel,
              onComicTap: (c) {
                tapped = c;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final scope = tester.state<NavigatorState>(find.byType(Navigator));
      expect(scope.canPop(), isFalse, reason: 'nothing pushed yet');

      await tester.tap(find.byType(ComicTile).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));

      expect(tapped, isNotNull);
      expect(scope.canPop(), isFalse, reason: 'a single tap must not navigate');
      expect(
        tester
            .widget<SliverGridComics>(find.byType(SliverGridComics))
            .onDoubleTap,
        isNotNull,
      );

      manager.deleteComicWithId('smoke', 'fav-1', const ComicType(0));
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('does not register double-tap outside the desktop library', (
      tester,
    ) async {
      final manager = LocalFavoritesManager();
      if (!manager.existsFolder('smoke')) {
        manager.createFolder('smoke');
      }
      manager.addComic(
        'smoke',
        FavoriteItem(
          id: 'fav-2',
          name: 'Fav Two',
          author: '',
          coverPath: '',
          type: const ComicType(0),
          tags: const [],
        ),
      );
      appdata.implicitData['favoriteFolder'] = {
        'name': kLocalAllFolderLabel,
        'isNetwork': false,
      };
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: FavoritesPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // A double-tap recognizer would delay every single tap on mobile.
      expect(
        tester
            .widget<SliverGridComics>(find.byType(SliverGridComics))
            .onDoubleTap,
        isNull,
      );

      manager.deleteComicWithId('smoke', 'fav-2', const ComicType(0));
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });
  });

  group('NetworkFavoritePage desktop hooks', () {
    testWidgets('embedded mode previews instead of opening and hides Folders', (
      tester,
    ) async {
      final comic = _comic('net-1');
      final data = FavoriteData(
        key: 'test-source',
        title: 'Net Fav',
        multiFolder: false,
        loadComic: (page, [folder]) => Future.value(Res([comic])),
        loadNext: null,
      );
      Comic? tapped;
      tester.view.physicalSize = const Size(700, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(
            body: NetworkFavoritePage(
              data,
              embedded: true,
              selectedComic: comic,
              onComicTap: (c) {
                tapped = c;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The narrow-window Folders drawer button is hidden when embedded.
      expect(find.byTooltip('Folders'), findsNothing);
      expect(find.byType(ComicTile), findsWidgets);
      expect(
        tester.widgetList<ComicTile>(find.byType(ComicTile)).first.selected,
        isTrue,
      );

      await tester.tap(find.byType(ComicTile).first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tapped?.id, comic.id);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });
  });

  group('HistoryPage desktop hooks', () {
    testWidgets('forwards a single tap to onComicTap and does not open', (
      tester,
    ) async {
      // A History tile loads its cover through HistoryImageProvider, which
      // resolves a local comic for the cover file when the source is local.
      final dir = Directory.systemTemp.createTempSync('venera_hist_test');
      // The image cache may still hold the cover file open; a failed cleanup
      // is harmless in a temp directory.
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows keeps the file locked while the decoded image is cached.
        }
      });
      File(
        '${dir.path}/cover.png',
      ).writeAsBytesSync(base64Decode(_kTransparentPng));

      final local = LocalComic(
        id: 'hist-1',
        title: 'Hist One',
        subtitle: '',
        tags: const [],
        directory: dir.path.replaceAll('\\', '/'),
        chapters: null,
        cover: 'cover.png',
        comicType: ComicType.local,
        downloadedChapters: const [],
        createdAt: DateTime(2024, 1, 1),
      );
      await LocalManager().add(local);
      HistoryManager().addHistory(
        History.fromMap({
          'type': 0,
          'time': DateTime.now().millisecondsSinceEpoch,
          'title': 'Hist One',
          'subtitle': '',
          'cover': 'cover.png',
          'ep': 1,
          'page': 1,
          'id': 'hist-1',
          'readEpisode': <String>[],
          'max_page': 10,
          'chapter_group': null,
        }),
      );

      Comic? tapped;
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(
            body: HistoryPage(
              embedded: true,
              onComicTap: (c) {
                tapped = c;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final scope = tester.state<NavigatorState>(find.byType(Navigator));
      expect(find.byType(ComicTile), findsWidgets);

      await tester.tap(find.byType(ComicTile).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));

      expect(tapped, isNotNull);
      expect(scope.canPop(), isFalse, reason: 'a single tap must not navigate');

      HistoryManager().remove('hist-1', const ComicType(0));
      LocalManager().deleteComic(local, false);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });
  });

  group('LocalComicsPage desktop hooks', () {
    testWidgets('forwards a single tap to onComicTap and does not open', (
      tester,
    ) async {
      final local = LocalComic(
        id: 'local-1',
        title: 'Local One',
        subtitle: '',
        tags: const [],
        directory: 'local-1',
        chapters: null,
        cover: '',
        comicType: ComicType.local,
        downloadedChapters: const [],
        createdAt: DateTime(2024, 1, 1),
      );
      await LocalManager().add(local);

      Comic? tapped;
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(
            body: LocalComicsPage(
              embedded: true,
              onComicTap: (c) {
                tapped = c;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final scope = tester.state<NavigatorState>(find.byType(Navigator));
      expect(find.byType(ComicTile), findsWidgets);

      await tester.tap(find.byType(ComicTile).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));

      expect(tapped, isNotNull);
      expect(scope.canPop(), isFalse, reason: 'a single tap must not navigate');

      LocalManager().deleteComic(local, false);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });
  });

  group('Desktop shell tabs', () {
    testWidgets('comic-source tab hosts the source management page', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: DesktopSourcesPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(ComicSourcePage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('each tab keeps its own pushed page stack', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // The real instance schedules a delayed WindowFrame lookup that needs
      // the full App root, which this bare MaterialApp does not provide.
      DataSync.instance = DataSync.forTesting();
      addTearDown(() => DataSync.instance = null);

      await tester.pumpWidget(
        MaterialApp(theme: _theme(), home: const DesktopShell()),
      );
      await tester.pump();
      final shell = tester.state<DesktopShellState>(find.byType(DesktopShell));
      shell.navigatorKey.currentState!.push(
        PageRouteBuilder(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, __, ___) =>
              const Scaffold(body: Text('Pushed Page')),
        ),
      );
      await tester.pump();
      expect(find.text('Pushed Page'), findsOneWidget);
      final library = tester.state<LibraryState>(
        find.byType(LibraryPage, skipOffstage: false),
      );
      final libraryNav = shell.navigatorKey.currentState!;

      shell.setTab(1);
      await tester.pump();
      // Each tab has its own navigator: the pushed page is hidden with the
      // library tab, not popped, and the explore tab starts at its root.
      expect(find.text('Pushed Page'), findsNothing);
      expect(libraryNav.canPop(), isTrue);
      expect(shell.navigatorKey.currentState!.canPop(), isFalse);
      expect(find.byType(DesktopExplorePage), findsOneWidget);
      expect(
        tester.state<LibraryState>(
          find.byType(LibraryPage, skipOffstage: false),
        ),
        same(library),
      );

      // Switching back restores the library's pushed page.
      shell.setTab(0);
      await tester.pump();
      expect(find.text('Pushed Page'), findsOneWidget);
      expect(libraryNav.canPop(), isTrue);

      // Re-tapping the active tab returns it to its root.
      shell.setTab(0);
      await tester.pump();
      expect(find.text('Pushed Page'), findsNothing);
      expect(libraryNav.canPop(), isFalse);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('empty search opens the search landing page directly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      DataSync.instance = DataSync.forTesting();
      addTearDown(() => DataSync.instance = null);
      appdata.settings['searchSources'] = <String>[];

      await tester.pumpWidget(
        MaterialApp(theme: _theme(), home: const DesktopShell()),
      );
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      field.onSubmitted!('');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(SearchPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('title bar fits without overflow at default and min widths', (
      tester,
    ) async {
      DataSync.instance = DataSync.forTesting();
      addTearDown(() => DataSync.instance = null);
      for (final size in const [Size(900, 600), Size(500, 600)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(theme: _theme(), home: const DesktopShell()),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'overflow at $size');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      }
    });

    testWidgets('search box Esc clears the text instead of popping the tab', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      DataSync.instance = DataSync.forTesting();
      addTearDown(() => DataSync.instance = null);

      await tester.pumpWidget(
        MaterialApp(theme: _theme(), home: const DesktopShell()),
      );
      await tester.pump();
      final shell = tester.state<DesktopShellState>(find.byType(DesktopShell));
      shell.navigatorKey.currentState!.push(
        PageRouteBuilder(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, __, ___) =>
              const Scaffold(body: Text('Below Search')),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'keyword');
      await tester.pump();
      expect(shell.searchController.text, 'keyword');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(shell.searchController.text, isEmpty);
      // The route under the search box is still there.
      expect(find.text('Below Search'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('sync chip distinguishes never synced, syncing and failure', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      DataSync.instance = DataSync.forTesting();
      addTearDown(() => DataSync.instance = null);
      appdata.settings['webdav'] = const ['https://example.com/dav', 'u', 'p'];
      appdata.implicitData['webdavAutoSync'] = true;
      appdata.settings['lastSyncTime'] = 0;
      addTearDown(() {
        appdata.settings['webdav'] = null;
        appdata.implicitData['webdavAutoSync'] = false;
      });

      await tester.pumpWidget(
        MaterialApp(theme: _theme(), home: const DesktopShell()),
      );
      await tester.pump();
      expect(find.text('Not synced'), findsOneWidget);
      expect(find.text('Synced'), findsNothing);

      // An invalid config fails synchronously and should surface as failure.
      appdata.settings['webdav'] = const ['invalid'];
      await DataSync().uploadDataManually();
      await tester.pump();
      expect(find.text('Sync failed'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('explore tab hosts the explore and category pages', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: DesktopExplorePage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Does not throw: the pages must not require a NaviPane ancestor.
      expect(tester.takeException(), isNull);
      expect(find.text('Explore'), findsWidgets);
      expect(find.text('Categories'), findsOneWidget);
      expect(find.byType(ExplorePage), findsOneWidget);
      // Categories is offstage until its chip is picked; IndexedStack keeps
      // both pages alive.
      expect(find.byType(CategoriesPage, skipOffstage: false), findsOneWidget);
      await tester.tap(find.text('Categories'));
      await tester.pump();
      expect(find.byType(CategoriesPage), findsOneWidget);
      await _settle(tester);
    });
  });

  group('Library quick preview', () {
    testWidgets('fresh profile shows all favorites instead of Unselected', (
      tester,
    ) async {
      final previous = appdata.implicitData.remove('favoriteFolder');
      addTearDown(() {
        if (previous != null) {
          appdata.implicitData['favoriteFolder'] = previous;
        }
      });

      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: LibraryPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Unselected'), findsNothing);
      expect(find.text('All Favorites'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('shows chapter count and inline chapter entries', (
      tester,
    ) async {
      final manager = LocalFavoritesManager();
      if (!manager.existsFolder('preview-smoke')) {
        manager.createFolder('preview-smoke');
      }
      final local = LocalComic(
        id: 'preview-1',
        title: 'Preview Comic',
        subtitle: '',
        tags: const ['Fantasy'],
        directory: 'preview-1',
        chapters: const ComicChapters({
          'c1': 'Chapter One',
          'c2': 'Chapter Two',
          'c3': 'Chapter Three',
        }),
        cover: '',
        comicType: ComicType.local,
        downloadedChapters: const [],
        createdAt: DateTime(2024, 1, 1),
      );
      await LocalManager().add(local);
      manager.addComic(
        'preview-smoke',
        FavoriteItem(
          id: 'preview-1',
          name: 'Preview Comic',
          author: '',
          coverPath: '',
          type: ComicType.local,
          tags: const ['Fantasy'],
        ),
      );
      appdata.implicitData['favoriteFolder'] = {
        'name': kLocalAllFolderLabel,
        'isNetwork': false,
      };

      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: LibraryPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final tileSizeBefore = tester.getSize(find.byType(ComicTile).first);
      await tester.tap(find.byType(ComicTile).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      // Opening the preview must not resize the grid tiles underneath.
      expect(tester.getSize(find.byType(ComicTile).first), tileSizeBefore);

      expect(find.text('3 chapters'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Not started'), findsOneWidget);
      // Every chapter is listed below the primary button.
      expect(find.text('Chapter One'), findsOneWidget);
      expect(find.text('Chapter Two'), findsOneWidget);
      expect(find.text('Chapter Three'), findsOneWidget);
      // Tags come before the chapter list so a long list cannot hide them.
      expect(find.text('Tags'), findsOneWidget);
      expect(find.text('Fantasy'), findsWidgets);
      expect(
        tester.getTopLeft(find.text('Tags')).dy,
        lessThan(tester.getTopLeft(find.text('Chapters')).dy),
      );

      // Clicking the same comic again closes the preview pane (after its
      // slide-out animation finishes).
      await tester.tap(find.byType(ComicTile).first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('3 chapters'), findsNothing);
      expect(find.text('Chapters'), findsNothing);

      // Clicking it again opens the preview.
      await tester.tap(find.byType(ComicTile).first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('3 chapters'), findsOneWidget);

      manager.deleteComicWithId('preview-smoke', 'preview-1', ComicType.local);
      LocalManager().deleteComic(local, false);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('maps grouped history progress to the flat chapter list', (
      tester,
    ) async {
      final manager = LocalFavoritesManager();
      if (!manager.existsFolder('grouped-smoke')) {
        manager.createFolder('grouped-smoke');
      }
      const chapters = ComicChapters.grouped({
        'Season 1': {
          'g1c1': 'Chapter One',
          'g1c2': 'Chapter Two',
          'g1c3': 'Chapter Three',
        },
        'Season 2': {'g2c1': 'Chapter Four', 'g2c2': 'Chapter Five'},
      });
      final local = LocalComic(
        id: 'grouped-1',
        title: 'Grouped Comic',
        subtitle: '',
        tags: const [],
        directory: 'grouped-1',
        chapters: chapters,
        cover: '',
        comicType: ComicType.local,
        downloadedChapters: const [],
        createdAt: DateTime(2024, 1, 1),
      );
      await LocalManager().add(local);
      manager.addComic(
        'grouped-smoke',
        FavoriteItem(
          id: 'grouped-1',
          name: 'Grouped Comic',
          author: '',
          coverPath: '',
          type: ComicType.local,
          tags: const [],
        ),
      );
      // Reading Season 2, first chapter: group-relative ep=1, flat ep=4.
      HistoryManager().addHistory(
        History.fromMap({
          'type': 0,
          'time': DateTime.now().millisecondsSinceEpoch,
          'title': 'Grouped Comic',
          'subtitle': '',
          'cover': '',
          'ep': 1,
          'page': 1,
          'id': 'grouped-1',
          'readEpisode': <String>['2-1'],
          'max_page': 10,
          'chapter_group': 2,
        }),
      );
      appdata.implicitData['favoriteFolder'] = {
        'name': kLocalAllFolderLabel,
        'isNetwork': false,
      };

      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: LibraryPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byType(ComicTile).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Continue Chapter 4'), findsOneWidget);
      expect(find.text('4 / 5'), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(InkWell, 'Chapter Four'),
          matching: find.byIcon(Icons.play_arrow),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(InkWell, 'Chapter Five'),
          matching: find.byIcon(Icons.play_arrow),
        ),
        findsNothing,
      );

      HistoryManager().remove('grouped-1', ComicType.local);
      manager.deleteComicWithId('grouped-smoke', 'grouped-1', ComicType.local);
      LocalManager().deleteComic(local, false);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });

    testWidgets('shows the WebDAV archive entry only when configured', (
      tester,
    ) async {
      appdata.settings['backupWebdav'] = [];
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: LibraryPage()),
        ),
      );
      await tester.pump();
      expect(find.text('Comic Archive'), findsNothing);

      appdata.settings['backupWebdav'] = [
        'https://example.com/dav',
        'user',
        'pass',
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: LibraryPage()),
        ),
      );
      await tester.pump();
      expect(find.text('Comic Archive'), findsOneWidget);

      appdata.settings['backupWebdav'] = [];
      await _settle(tester);
    });
  });
}
