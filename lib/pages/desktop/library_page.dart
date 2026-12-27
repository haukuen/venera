import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
class LibraryState extends State<LibraryPage>
    with SingleTickerProviderStateMixin {
  static const _kSideBarWidth = 224.0;

  LibraryView view = LibraryView.allFavorites;

  late final AnimationController _previewController = AnimationController(
    vsync: this,
    duration: AppMotion.enter,
    reverseDuration: AppMotion.exit,
  );

  /// The comic kept in the dock while the closing animation runs.
  Comic? _dockedComic;

  /// Folder name for [LibraryView.localFolder] / [LibraryView.networkFolder].
  String? folder;

  /// The comic shown in the preview pane; null means the preview is closed.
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
    _selected.addListener(_onSelectedChanged);
    _previewController.addStatusListener(_onPreviewStatusChanged);
  }

  @override
  void dispose() {
    _selected.removeListener(_onSelectedChanged);
    _previewController.removeStatusListener(_onPreviewStatusChanged);
    _previewController.dispose();
    _selected.dispose();
    super.dispose();
  }

  void _onSelectedChanged() {
    final comic = _selected.value;
    if (comic != null) {
      _dockedComic = comic;
      if (!_previewController.isCompleted) _previewController.forward();
    } else if (!_previewController.isDismissed) {
      _previewController.reverse();
    }
  }

  void _onPreviewStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        _selected.value == null &&
        _dockedComic != null) {
      setState(() => _dockedComic = null);
    }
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
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape &&
              _selected.value != null) {
            _selected.value = null;
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ColoredBox(
          color: context.colorScheme.surface,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.xl,
                  AppSpace.lg20,
                  AppSpace.xl,
                  AppSpace.xl,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: _kSideBarWidth,
                      child: _panel(context, _LibrarySideBar()),
                    ),
                    const SizedBox(width: AppSpace.lg20),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, middleConstraints) {
                          final middleWidth = middleConstraints.maxWidth;
                          // Split the workspace into equal tracks with the
                          // same tile-extent formula the comic grid uses: the
                          // preview dock takes the last 2 tracks, so cards
                          // keep exactly the same width in both states.
                          final tileScale =
                              (appdata.settings['comicTileScale'] as num?)
                                  ?.toDouble() ??
                              1.0;
                          final maxExtent =
                              SliverGridDelegateWithComics
                                  .desktopMaxCrossAxisExtent *
                              tileScale;
                          final trackCount = math.max(
                            1,
                            (middleWidth / maxExtent).ceil(),
                          );
                          final trackWidth = middleWidth / trackCount;
                          final canShowPreview =
                              width >= changePointThreePane && trackCount >= 5;
                          return ValueListenableBuilder<Comic?>(
                            valueListenable: _selected,
                            builder: (context, selected, _) {
                              final displayComic = selected ?? _dockedComic;
                              final showDock =
                                  displayComic != null && canShowPreview;
                              final gridWidth = showDock
                                  ? trackWidth * (trackCount - 2)
                                  : middleWidth;
                              final dockWidth = middleWidth - gridWidth;
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(
                                    width: gridWidth,
                                    child: Column(
                                      children: [
                                        _LibraryHeader(
                                          state: this,
                                          hasSelection: showDock,
                                        ),
                                        Expanded(
                                          child: _buildMiddle(
                                            context,
                                            selected,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (canShowPreview)
                                    SizedBox(
                                      width: dockWidth,
                                      child: showDock
                                          ? AnimatedBuilder(
                                              animation: _previewController,
                                              child: Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 12,
                                                ),
                                                child: _panel(
                                                  context,
                                                  _LibraryPreview(
                                                    selected: displayComic,
                                                  ),
                                                  radius: AppRadius.panel,
                                                ),
                                              ),
                                              builder: (context, child) {
                                                final t = Curves.easeOutCubic
                                                    .transform(
                                                      _previewController.value,
                                                    );
                                                return Opacity(
                                                  opacity: t,
                                                  child: Transform.translate(
                                                    offset: Offset(
                                                      24 * (1 - t),
                                                      0,
                                                    ),
                                                    child: child,
                                                  ),
                                                );
                                              },
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _panel(
    BuildContext context,
    Widget child, {
    double radius = AppRadius.card,
  }) {
    final scheme = context.colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.25),
          ),
        ),
        child: child,
      ),
    );
  }

  Widget _buildMiddle(BuildContext context, Comic? selected) {
    // The embedded favorites page keeps its own state per folder so scroll
    // positions survive switching between folders.
    final token = favoritesFolderToken;
    final Widget page;
    if (token != null) {
      page = FavoritesPage(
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
    } else {
      page = KeyedSubtree(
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
          LibraryView.imageFavorites => const ImageFavoritesPage(
            embedded: true,
          ),
          _ => const SizedBox.shrink(),
        },
      );
    }
    // Fade between views so switching folders/quick views feels smooth
    // instead of snapping while the new list is built.
    return AnimatedSwitcher(
      duration: AppMotion.enter,
      reverseDuration: AppMotion.exit,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      layoutBuilder: (currentChild, previousChildren) => Stack(
        fit: StackFit.expand,
        children: [...previousChildren, if (currentChild != null) currentChild],
      ),
      child: KeyedSubtree(
        key: ValueKey(
          'library_middle_${view.name}_${token ?? ''}_${isNetworkView ? 1 : 0}',
        ),
        child: page,
      ),
    );
  }

  /// Single click in the grid: open the comic in the right preview pane, or
  /// close the preview if the same comic is clicked again.
  bool _previewComic(Comic comic) {
    final current = _selected.value;
    if (current != null &&
        current.id == comic.id &&
        current.sourceKey == comic.sourceKey) {
      _selected.value = null;
    } else {
      select(comic);
    }
    return true;
  }

  /// Double click: also preview, then let the page run its default open.
  bool _previewAndOpenComic(Comic comic) {
    select(comic);
    return false;
  }
}

/// The desktop page header above the embedded list: a large title and a
/// count, replacing the mobile-sized AppBar title inside each embedded page.
class _LibraryHeader extends StatelessWidget {
  const _LibraryHeader({required this.state, this.hasSelection = false});

  final LibraryState state;

  /// Whether a comic is selected (the preview pane is open).
  final bool hasSelection;

  String get _title => switch (state.view) {
    LibraryView.allFavorites => 'All Favorites'.tl,
    LibraryView.localFolder || LibraryView.networkFolder =>
      state.view == LibraryView.networkFolder
          ? (getFavoriteDataOrNull(state.folder ?? '')?.title ??
                state.folder ??
                '')
          : state.folder ?? '',
    LibraryView.history => 'History'.tl,
    LibraryView.local => 'Local'.tl,
    LibraryView.imageFavorites => 'Image Favorites'.tl,
    LibraryView.readLater => 'Read Later'.tl,
    LibraryView.updates => 'Updates'.tl,
  };

  int? get _count => switch (state.view) {
    LibraryView.allFavorites => state.allFavoritesCount,
    LibraryView.localFolder =>
      state.folder == null
          ? null
          : LocalFavoritesManager().folderComics(state.folder!),
    LibraryView.history => state.historyCount,
    LibraryView.local => state.localCount,
    LibraryView.imageFavorites => state.imageFavoritesCount,
    LibraryView.readLater => state.readLaterCount,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final count = _count;
    var countText = count == null ? null : '@c items'.tlParams({'c': count});
    if (state.view == LibraryView.allFavorites && state.updatesCount > 0) {
      final updates = '@c updates'.tlParams({'c': state.updatesCount});
      countText = countText == null ? updates : '$countText · $updates';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.xs,
        AppSpace.xs,
        AppSpace.xs,
        AppSpace.lg,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              _title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.25,
              ),
            ),
          ),
          if (countText != null) ...[
            const SizedBox(width: AppSpace.md),
            Text(
              countText,
              style: context.textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (!hasSelection) ...[
            const SizedBox(width: AppSpace.sm),
            Tooltip(
              message: 'Click to preview · Double-click to open'.tl,
              child: Icon(
                Icons.info_outline,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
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
