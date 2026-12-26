import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/read_later.dart';
import 'package:venera/pages/comic_archive_page.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/local_comics_page.dart';
import 'package:venera/pages/local_reader.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/utils/comic_backup.dart';
import 'package:venera/utils/translations.dart';

part 'library_side_bar.dart';
part 'library_preview.dart';

/// Which list the library's middle pane is showing.
enum LibraryView {
  /// Every local favorite, across folders.
  allFavorites,

  /// A single local favorite folder; [LibraryState.folder] names it.
  localFolder,

  /// A network favorite folder; [LibraryState.folder] is its key.
  networkFolder,

  history,
  local,
  readLater,
  imageFavorites,

  /// Comics in the follow-updates folder that have new chapters.
  updates,
}

/// Three-pane library of the desktop shell: a view tree on the left, the
/// comic grid in the middle and a quick preview on the right.
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => LibraryState();
}

/// Shared with the side bar and preview pane through [LibraryScope].
class LibraryState extends State<LibraryPage> {
  static const _kSideBarWidth = 240.0;

  static const _kPreviewWidth = 320.0;

  static const _kMinGridWidth = 480.0;

  LibraryView view = LibraryView.allFavorites;

  /// Folder name for [LibraryView.localFolder] / [LibraryView.networkFolder].
  String? folder;

  /// The comic shown in the preview pane; null falls back to the last read.
  /// A notifier so selecting a tile only rebuilds the grid and the preview,
  /// not the side bar and the rest of the library.
  final ValueNotifier<Comic?> _selected = ValueNotifier(null);

  Comic? get selected => _selected.value;

  bool _folderTreeExpanded = false;

  String _folderFilter = '';

  @override
  void initState() {
    super.initState();
    _restoreView();
  }

  @override
  void dispose() {
    _selected.dispose();
    super.dispose();
  }

  void _restoreView() {
    final data = appdata.implicitData['favoriteFolder'];
    if (data is Map) {
      final isNetwork = data['isNetwork'] == true;
      final name = data['name'];
      if (name is String) {
        if (isNetwork) {
          if (getFavoriteDataOrNull(name) != null) {
            view = LibraryView.networkFolder;
            folder = name;
            return;
          }
        } else if (name == kLocalAllFolderLabel ||
            LocalFavoritesManager().existsFolder(name)) {
          view = name == kLocalAllFolderLabel
              ? LibraryView.allFavorites
              : LibraryView.localFolder;
          folder = name;
          return;
        }
      }
    }
    view = LibraryView.allFavorites;
    folder = kLocalAllFolderLabel;
  }

  void _persistFolder() {
    appdata.implicitData['favoriteFolder'] = {
      'name': view == LibraryView.allFavorites ? kLocalAllFolderLabel : folder,
      'isNetwork': view == LibraryView.networkFolder,
    };
    appdata.writeImplicitData();
  }

  bool get isNetworkView => view == LibraryView.networkFolder;

  /// The folder token the embedded favorites page expects, or null when the
  /// current view is not a favorites list.
  String? get favoritesFolderToken => switch (view) {
    LibraryView.allFavorites => kLocalAllFolderLabel,
    LibraryView.localFolder || LibraryView.networkFolder => folder,
    _ => null,
  };

  void showAllFavorites() => _showFavorites(kLocalAllFolderLabel, false);

  void showLocalFolder(String name) => _showFavorites(name, false);

  void showNetworkFolder(String key) => _showFavorites(key, true);

  void _showFavorites(String name, bool isNetwork) {
    _selected.value = null;
    setState(() {
      view = isNetwork
          ? LibraryView.networkFolder
          : name == kLocalAllFolderLabel
          ? LibraryView.allFavorites
          : LibraryView.localFolder;
      folder = name;
    });
    _persistFolder();
  }

  /// The embedded favorites page changed its own folder (rename/delete).
  void _onEmbeddedFolderChanged(bool isNetwork, String? name) {
    if (name == null || name == kLocalAllFolderLabel) {
      _showFavorites(kLocalAllFolderLabel, false);
    } else {
      _showFavorites(name, isNetwork);
    }
  }

  void showView(LibraryView target) {
    if (view == target && folder == null) return;
    _selected.value = null;
    setState(() {
      view = target;
      folder = null;
    });
  }

  void select(Comic? comic) {
    final current = _selected.value;
    if (identical(comic, current)) return;
    if (comic != null &&
        current != null &&
        comic.id == current.id &&
        comic.sourceKey == current.sourceKey) {
      return;
    }
    _selected.value = comic;
  }

  void setFolderTreeExpanded(bool value) {
    setState(() => _folderTreeExpanded = value);
  }

  bool get folderTreeExpanded => _folderTreeExpanded;

  void setFolderFilter(String value) {
    setState(() => _folderFilter = value);
  }

  String get folderFilter => _folderFilter;

  // ---- Counts shown in the side bar -------------------------------------

  int get allFavoritesCount => LocalFavoritesManager().totalComics;

  int get historyCount => HistoryManager().count();

  int get localCount => LocalManager().count;

  int get readLaterCount => ReadLaterManager().count;

  int get imageFavoritesCount => ImageFavoriteManager().length;

  String? get updatesFolder => appdata.settings['followUpdatesFolder'];

  int get updatesCount {
    final f = updatesFolder;
    if (f == null || !LocalFavoritesManager().existsFolder(f)) return 0;
    return LocalFavoritesManager().countUpdates(f);
  }

  // ---- Layout ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return LibraryScope(
      state: this,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          // Keep the grid usable before showing the preview pane.
          final showPreview =
              width >= changePointThreePane - _kSideBarWidth &&
              width - _kSideBarWidth - _kPreviewWidth >= _kMinGridWidth;
          return Row(
            children: [
              SizedBox(
                width: _kSideBarWidth,
                child: Material(
                  color: context.colorScheme.surfaceContainer,
                  child: _LibrarySideBar(),
                ),
              ),
              VerticalDivider(
                width: 1,
                color: context.colorScheme.outlineVariant,
              ),
              Expanded(
                child: ValueListenableBuilder<Comic?>(
                  valueListenable: _selected,
                  builder: (context, selected, _) =>
                      _buildMiddle(context, selected),
                ),
              ),
              if (showPreview) ...[
                VerticalDivider(
                  width: 1,
                  color: context.colorScheme.outlineVariant,
                ),
                SizedBox(
                  width: _kPreviewWidth,
                  child: ValueListenableBuilder<Comic?>(
                    valueListenable: _selected,
                    builder: (context, selected, _) =>
                        _LibraryPreview(selected: selected),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildMiddle(BuildContext context, Comic? selected) {
    // The embedded favorites page keeps its own state per folder so scroll
    // positions survive switching between folders.
    final token = favoritesFolderToken;
    if (token != null) {
      return FavoritesPage(
        key: PageStorageKey('library_fav_$token'),
        embedded: true,
        folder: token,
        isNetwork: view == LibraryView.networkFolder,
        onFolderChanged: _onEmbeddedFolderChanged,
        selectedComic: selected,
        selectedComicListenable: _selected,
        onComicTap: _previewComic,
        onComicDoubleTap: _previewAndOpenComic,
      );
    }
    return KeyedSubtree(
      key: ValueKey(view),
      child: switch (view) {
        LibraryView.history => HistoryPage(
          embedded: true,
          selectedComic: selected,
          onComicTap: _previewComic,
          onComicDoubleTap: _previewAndOpenComic,
        ),
        LibraryView.local => LocalComicsPage(
          embedded: true,
          selectedComic: selected,
          onComicTap: _previewComic,
          onComicDoubleTap: _previewAndOpenComic,
        ),
        LibraryView.imageFavorites => const ImageFavoritesPage(embedded: true),
        _ => const SizedBox.shrink(),
      },
    );
  }

  /// Single click in the grid: show the comic in the right preview pane and
  /// swallow the tap so nothing opens.
  bool _previewComic(Comic comic) {
    select(comic);
    return true;
  }

  /// Double click: also preview, then let the page run its default open.
  bool _previewAndOpenComic(Comic comic) {
    select(comic);
    return false;
  }
}

/// Lets the side bar and preview pane reach [LibraryState] without threading
/// it through every constructor.
class LibraryScope extends InheritedWidget {
  const LibraryScope({required this.state, required super.child, super.key});

  final LibraryState state;

  static LibraryState of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<LibraryScope>()!.state;
  }

  @override
  bool updateShouldNotify(LibraryScope oldWidget) => state != oldWidget.state;
}
