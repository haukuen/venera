import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reorderable_grid_view/widgets/reorderable_builder.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';
import 'package:venera/network/cache.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/opencc.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/foundation/app_theme.dart';

part 'favorite_actions.dart';
part 'side_bar.dart';
part 'local_favorites_page.dart';
part 'network_favorites_page.dart';

const _kLeftBarWidth = 256.0;

const _kTwoPanelChangeWidth = changePointTwoPane;

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({
    this.embedded = false,
    this.folder,
    this.isNetwork = false,
    this.onFolderChanged,
    this.onComicTap,
    this.onComicDoubleTap,
    this.selectedComic,
    this.selectedComicListenable,
    super.key,
  });

  /// Hosted inside another shell (the desktop library) that supplies its own
  /// folder navigation. The built-in left bar is not drawn and the body fills
  /// the whole width.
  final bool embedded;

  /// Embedded mode: the folder to show. The host owns the selected folder and
  /// persistence; this page never reads or writes `implicitData` when embedded.
  final String? folder;

  final bool isNetwork;

  /// Embedded mode: called when this page wants to change folder (rename or
  /// delete a local folder). The host updates its state and rebuilds.
  final void Function(bool isNetwork, String? folder)? onFolderChanged;

  /// Intercepts a tap on a comic tile in the normal (non-multi-select) mode.
  /// Return `true` to consume it; `false`/`null` falls through to the default
  /// open behaviour driven by the `onClickFavorite` setting.
  final bool Function(Comic comic)? onComicTap;

  /// Double-tap on a comic tile. When `onComicTap` is set this is the
  /// "open" gesture; falls through to the default when it returns false.
  final bool Function(Comic comic)? onComicDoubleTap;

  /// The tile drawn with the selection outline (quick-preview target).
  final Comic? selectedComic;

  /// Embedded mode: live selection for routes that can outlive the host's
  /// rebuild (e.g. a network sub-folder pushed on the tab navigator).
  final ValueListenable<Comic?>? selectedComicListenable;

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  String? folder;

  bool isNetwork = false;

  FolderList? folderList;

  void setFolder(bool isNetwork, String? folder) {
    if (widget.embedded) {
      if (widget.onFolderChanged != null) {
        widget.onFolderChanged!(isNetwork, folder);
      } else {
        setState(() {
          this.isNetwork = isNetwork;
          this.folder = folder;
        });
      }
      return;
    }
    setState(() {
      this.isNetwork = isNetwork;
      this.folder = folder;
    });
    folderList?.update();
    appdata.implicitData['favoriteFolder'] = {
      'name': folder,
      'isNetwork': isNetwork,
    };
    appdata.writeImplicitData();
  }

  @override
  void initState() {
    if (widget.embedded) {
      folder = widget.folder;
      isNetwork = widget.isNetwork;
    } else {
      var data = appdata.implicitData['favoriteFolder'];
      if (data != null) {
        folder = data['name'];
        isNetwork = data['isNetwork'] ?? false;
      }
    }
    if (folder != null &&
        !isNetwork &&
        folder != _localAllFolderLabel &&
        !LocalFavoritesManager().existsFolder(folder!)) {
      folder = widget.embedded ? _localAllFolderLabel : null;
    }
    super.initState();
  }

  @override
  void didUpdateWidget(covariant FavoritesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.embedded &&
        (widget.folder != oldWidget.folder ||
            widget.isNetwork != oldWidget.isNetwork)) {
      folder = widget.folder;
      isNetwork = widget.isNetwork;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return IconTheme(
        data: IconThemeData(color: Theme.of(context).colorScheme.secondary),
        child: buildBody(),
      );
    }
    return IconTheme(
      data: IconThemeData(color: Theme.of(context).colorScheme.secondary),
      child: Stack(
        children: [
          AnimatedPositioned(
            left: context.width <= _kTwoPanelChangeWidth ? -_kLeftBarWidth : 0,
            top: 0,
            bottom: 0,
            duration: const Duration(milliseconds: 200),
            child: (const _LeftBar()).fixWidth(_kLeftBarWidth),
          ),
          Positioned(
            top: 0,
            left: context.width <= _kTwoPanelChangeWidth ? 0 : _kLeftBarWidth,
            right: 0,
            bottom: 0,
            child: buildBody(),
          ),
        ],
      ),
    );
  }

  void showFolderSelector() {
    Navigator.of(App.rootContext).push(
      PageRouteBuilder(
        barrierDismissible: true,
        fullscreenDialog: true,
        opaque: false,
        barrierColor: Colors.black.toOpacity(0.36),
        pageBuilder: (context, animation, secondary) {
          return Align(
            alignment: Alignment.centerLeft,
            child: Material(
              child: SizedBox(
                width: min(300, context.width - 16),
                child: _LeftBar(
                  withAppbar: true,
                  favPage: this,
                  onSelected: () {
                    context.pop();
                  },
                ),
              ),
            ),
          );
        },
        transitionsBuilder: (context, animation, secondary, child) {
          var offset = Tween<Offset>(
            begin: const Offset(-1, 0),
            end: const Offset(0, 0),
          );
          return SlideTransition(
            position: offset.animate(
              CurvedAnimation(parent: animation, curve: Curves.fastOutSlowIn),
            ),
            child: child,
          );
        },
      ),
    );
  }

  Widget buildBody() {
    if (folder == null) {
      return CustomScrollView(
        slivers: [
          SliverAppbar(
            leading: Tooltip(
              message: "Folders".tl,
              child: context.width <= _kTwoPanelChangeWidth
                  ? IconButton(
                      icon: const Icon(Icons.menu),
                      color: context.colorScheme.primary,
                      onPressed: showFolderSelector,
                    )
                  : null,
            ),
            title: GestureDetector(
              onTap: context.width < _kTwoPanelChangeWidth
                  ? showFolderSelector
                  : null,
              child: Text("Unselected".tl),
            ),
          ),
        ],
      );
    }
    if (!isNetwork) {
      return _LocalFavoritesPage(
        folder: folder!,
        key: PageStorageKey("local_$folder"),
      );
    } else {
      var favoriteData = getFavoriteDataOrNull(folder!);
      if (favoriteData == null) {
        folder = null;
        return buildBody();
      } else {
        return NetworkFavoritePage(
          favoriteData,
          key: PageStorageKey("network_$folder"),
          embedded: widget.embedded,
          selectedComic: widget.selectedComic,
          selectedComicListenable: widget.selectedComicListenable,
          onComicTap: widget.onComicTap,
          onComicDoubleTap: widget.onComicDoubleTap,
        );
      }
    }
  }
}

abstract interface class FolderList {
  void update();

  void updateFolders();
}
