part of 'favorites_page.dart';

Future<bool> _deleteComic(
  String cid,
  String? fid,
  String sourceKey,
  String? favId,
) async {
  var source = ComicSource.find(sourceKey);
  if (source == null) {
    return false;
  }

  var result = false;

  await showDialog(
    context: App.rootContext,
    builder: (context) {
      bool loading = false;
      return StatefulBuilder(
        builder: (context, setState) {
          return ContentDialog(
            title: "Remove".tl,
            content: Text(
              "Remove comic from favorite?".tl,
            ).paddingHorizontal(16),
            actions: [
              Button.filled(
                isLoading: loading,
                color: context.colorScheme.error,
                onPressed: () async {
                  setState(() {
                    loading = true;
                  });
                  var res = await source.favoriteData!.addOrDelFavorite!(
                    cid,
                    fid ?? '',
                    false,
                    favId,
                  );
                  if (res.success) {
                    // Invalidate network cache so next loads fetch fresh data
                    NetworkCacheManager().clear();
                    if (!context.mounted) return;
                    context.showMessage(message: "Deleted".tl);
                    result = true;
                    context.pop();
                    if (!context.mounted) return;
                    setState(() {
                      loading = false;
                    });
                    if (!context.mounted) return;
                    context.showMessage(message: res.errorMessage!);
                  }
                },
                child: Text("Confirm".tl),
              ),
            ],
          );
        },
      );
    },
  );

  return result;
}

void _openNetworkComicDetails(Comic c, int heroID) {
  App.mainNavigatorKey?.currentContext?.to(
    () => ComicPage(
      id: c.id,
      sourceKey: c.sourceKey,
      cover: c.cover,
      title: c.title,
      heroID: heroID,
    ),
  );
}

void Function(Comic, int)? _networkTapHandler(bool Function(Comic)? intercept) {
  if (intercept == null) return null;
  return (c, heroID) {
    if (intercept(c)) return;
    _openNetworkComicDetails(c, heroID);
  };
}

class NetworkFavoritePage extends StatelessWidget {
  const NetworkFavoritePage(
    this.data, {
    super.key,
    this.embedded = false,
    this.selectedComic,
    this.selectedComicListenable,
    this.onComicTap,
    this.onComicDoubleTap,
  });

  final FavoriteData data;

  final bool embedded;

  final Comic? selectedComic;

  final ValueListenable<Comic?>? selectedComicListenable;

  final bool Function(Comic)? onComicTap;

  final bool Function(Comic)? onComicDoubleTap;

  @override
  Widget build(BuildContext context) {
    return data.multiFolder
        ? _MultiFolderFavoritesPage(
            data,
            embedded: embedded,
            selectedComic: selectedComic,
            selectedComicListenable: selectedComicListenable,
            onComicTap: onComicTap,
            onComicDoubleTap: onComicDoubleTap,
          )
        : _NormalFavoritePage(
            data,
            embedded: embedded,
            selectedComic: selectedComic,
            onComicTap: onComicTap,
            onComicDoubleTap: onComicDoubleTap,
          );
  }
}

class _NormalFavoritePage extends StatefulWidget {
  const _NormalFavoritePage(
    this.data, {
    this.embedded = false,
    this.selectedComic,
    this.onComicTap,
    this.onComicDoubleTap,
  });

  final FavoriteData data;

  final bool embedded;

  final Comic? selectedComic;

  final bool Function(Comic)? onComicTap;

  final bool Function(Comic)? onComicDoubleTap;

  @override
  State<_NormalFavoritePage> createState() => _NormalFavoritePageState();
}

class _NormalFavoritePageState extends State<_NormalFavoritePage> {
  final comicListKey = GlobalKey<ComicListState>();

  void showFolders() {
    context
        .findAncestorStateOfType<_FavoritesPageState>()!
        .showFolderSelector();
  }

  @override
  Widget build(BuildContext context) {
    final showFoldersButton =
        !widget.embedded && context.width <= _kTwoPanelChangeWidth;
    return ComicList(
      key: comicListKey,
      selectedComic: widget.selectedComic,
      onComicTap: _networkTapHandler(widget.onComicTap),
      onComicDoubleTap: _networkTapHandler(widget.onComicDoubleTap),
      leadingSliver: SliverAppbar(
        style: context.width < changePoint
            ? AppbarStyle.shadow
            : AppbarStyle.blur,
        leading: showFoldersButton
            ? Tooltip(
                message: "Folders".tl,
                child: IconButton(
                  icon: const Icon(Icons.menu),
                  color: context.colorScheme.primary,
                  onPressed: showFolders,
                ),
              )
            : null,
        title: widget.embedded
            ? const SizedBox.shrink()
            : GestureDetector(
                onTap: showFoldersButton ? showFolders : null,
                child: Text(widget.data.title),
              ),
        actions: [
          Tooltip(
            message: "Refresh".tl,
            child: IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () {
                // Force refresh bypassing cache
                NetworkCacheManager().clear();
                comicListKey.currentState!.refresh();
              },
            ),
          ),
          MenuButton(
            entries: [
              MenuEntry(
                icon: Icons.sync,
                text: "Convert to local".tl,
                onClick: () {
                  importNetworkFolder(widget.data.key, 9999999, null, null);
                },
              ),
            ],
          ),
        ],
      ),
      errorLeading: Appbar(
        leading: showFoldersButton
            ? Tooltip(
                message: "Folders".tl,
                child: IconButton(
                  icon: const Icon(Icons.menu),
                  color: context.colorScheme.primary,
                  onPressed: context
                      .findAncestorStateOfType<_FavoritesPageState>()!
                      .showFolderSelector,
                ),
              )
            : null,
        title: GestureDetector(
          onTap: showFoldersButton ? showFolders : null,
          child: Text(widget.data.title),
        ),
      ),
      loadPage: widget.data.loadComic == null
          ? null
          : (i) => widget.data.loadComic!(i),
      loadNext: widget.data.loadNext == null
          ? null
          : (next) => widget.data.loadNext!(next),
      menuBuilder: (comic) {
        return [
          MenuEntry(
            icon: Icons.delete_outline,
            text: "Remove".tl,
            onClick: () async {
              var res = await _deleteComic(
                comic.id,
                null,
                comic.sourceKey,
                comic.favoriteId,
              );
              if (res) {
                comicListKey.currentState!.remove(comic);
              }
            },
          ),
        ];
      },
      enablePageStorage: true,
    );
  }
}

class _MultiFolderFavoritesPage extends StatefulWidget {
  const _MultiFolderFavoritesPage(
    this.data, {
    this.embedded = false,
    this.selectedComic,
    this.selectedComicListenable,
    this.onComicTap,
    this.onComicDoubleTap,
  });

  final FavoriteData data;

  final bool embedded;

  final Comic? selectedComic;

  final ValueListenable<Comic?>? selectedComicListenable;

  final bool Function(Comic)? onComicTap;

  final bool Function(Comic)? onComicDoubleTap;

  @override
  State<_MultiFolderFavoritesPage> createState() =>
      _MultiFolderFavoritesPageState();
}

class _MultiFolderFavoritesPageState extends State<_MultiFolderFavoritesPage> {
  bool _loading = true;

  String? _errorMessage;

  Map<String, String>? folders;

  void showFolders() {
    context
        .findAncestorStateOfType<_FavoritesPageState>()!
        .showFolderSelector();
  }

  void loadPage() async {
    var res = await widget.data.loadFolders!();
    _loading = false;
    if (res.error) {
      setState(() {
        _errorMessage = res.errorMessage;
      });
    } else {
      setState(() {
        folders = res.data;
      });
    }
  }

  void openFolder(String key, String title) {
    context.to(
      () => _FavoriteFolder(
        widget.data,
        key,
        title,
        embedded: widget.embedded,
        selectedComic: widget.selectedComic,
        selectedComicListenable: widget.selectedComicListenable,
        onComicTap: widget.onComicTap,
        onComicDoubleTap: widget.onComicDoubleTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showFoldersButton =
        !widget.embedded && context.width <= _kTwoPanelChangeWidth;
    var sliverAppBar = SliverAppbar(
      style: context.width < changePoint
          ? AppbarStyle.shadow
          : AppbarStyle.blur,
      leading: showFoldersButton
          ? Tooltip(
              message: "Folders".tl,
              child: IconButton(
                icon: const Icon(Icons.menu),
                color: context.colorScheme.primary,
                onPressed: showFolders,
              ),
            )
          : null,
      title: GestureDetector(
        onTap: showFoldersButton ? showFolders : null,
        child: Text(widget.data.title),
      ),
    );

    var appBar = Appbar(
      leading: showFoldersButton
          ? Tooltip(
              message: "Folders".tl,
              child: IconButton(
                icon: const Icon(Icons.menu),
                color: context.colorScheme.primary,
                onPressed: showFolders,
              ),
            )
          : null,
      title: GestureDetector(
        onTap: showFoldersButton ? showFolders : null,
        child: Text(widget.data.title),
      ),
    );

    if (_loading) {
      loadPage();
      return Column(
        children: [
          appBar,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    } else if (_errorMessage != null) {
      return Column(
        children: [
          appBar,
          Expanded(
            child: NetworkError(
              message: _errorMessage!,
              withAppbar: false,
              retry: () {
                setState(() {
                  _loading = true;
                  _errorMessage = null;
                });
              },
            ),
          ),
        ],
      );
    } else {
      var length = folders!.length;
      if (widget.data.allFavoritesId != null) length++;
      final keys = folders!.keys.toList();

      return SmoothCustomScrollView(
        slivers: [
          sliverAppBar,
          SliverGridViewWithFixedItemHeight(
            delegate: SliverChildBuilderDelegate(childCount: length, (
              context,
              i,
            ) {
              if (widget.data.allFavoritesId != null) {
                if (i == 0) {
                  return _FolderTile(
                    name: "All".tl,
                    onTap: () =>
                        openFolder(widget.data.allFavoritesId!, "All".tl),
                  );
                } else {
                  i--;
                  return _FolderTile(
                    name: folders![keys[i]]!,
                    onTap: () => openFolder(keys[i], folders![keys[i]]!),
                    deleteFolder: widget.data.deleteFolder == null
                        ? null
                        : () => widget.data.deleteFolder!(keys[i]),
                    updateState: () => setState(() {
                      _loading = true;
                    }),
                  );
                }
              } else {
                return _FolderTile(
                  name: folders![keys[i]]!,
                  onTap: () => openFolder(keys[i], folders![keys[i]]!),
                  deleteFolder: widget.data.deleteFolder == null
                      ? null
                      : () => widget.data.deleteFolder!(keys[i]),
                  updateState: () => setState(() {
                    _loading = true;
                  }),
                );
              }
            }),
            maxCrossAxisExtent: 450,
            itemHeight: 52,
          ),
          if (widget.data.addFolder != null)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 60,
                width: double.infinity,
                child: Center(
                  child: TextButton(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text("Create a folder".tl),
                        const Icon(Icons.add, size: 18),
                      ],
                    ),
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (context) {
                          return _CreateFolderDialog(
                            widget.data,
                            () => setState(() {
                              _loading = true;
                            }),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
        ],
      );
    }
  }
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({
    required this.name,
    required this.onTap,
    this.deleteFolder,
    this.updateState,
  });

  final String name;

  final Future<Res<bool>> Function()? deleteFolder;

  final void Function()? updateState;

  final void Function() onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Icon(
                Icons.folder,
                size: 28,
                color: Theme.of(context).colorScheme.secondary,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(name, style: context.textTheme.titleSmall),
                ),
              ),
              if (deleteFolder != null)
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => onDeleteFolder(context),
                )
              else
                const Icon(Icons.arrow_right),
            ],
          ),
        ),
      ),
    );
  }

  void onDeleteFolder(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) {
        bool loading = false;
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: "Delete".tl,
              content: Text("Delete folder?".tl).paddingHorizontal(16),
              actions: [
                Button.filled(
                  isLoading: loading,
                  color: context.colorScheme.error,
                  onPressed: () async {
                    setState(() {
                      loading = true;
                    });
                    var res = await deleteFolder!();
                    if (res.success) {
                      if (!context.mounted) return;
                      context.showMessage(message: "Deleted".tl);
                      context.pop();
                      updateState?.call();
                    } else {
                      setState(() {
                        loading = false;
                      });
                      if (!context.mounted) return;
                      context.showMessage(message: res.errorMessage!);
                    }
                  },
                  child: Text("Confirm".tl),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _CreateFolderDialog extends StatefulWidget {
  const _CreateFolderDialog(this.data, this.updateState);

  final FavoriteData data;

  final void Function() updateState;

  @override
  State<_CreateFolderDialog> createState() => _CreateFolderDialogState();
}

class _CreateFolderDialogState extends State<_CreateFolderDialog> {
  var controller = TextEditingController();
  bool loading = false;

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: "Create a folder".tl,
      content: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: TextField(
              controller: controller,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: "name".tl,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
      actions: [
        Button.filled(
          isLoading: loading,
          onPressed: () {
            setState(() {
              loading = true;
            });
            widget.data.addFolder!(controller.text).then((b) {
              if (b.error) {
                if (!context.mounted) return;
                context.showMessage(message: b.errorMessage!);
                setState(() {
                  loading = false;
                });
              } else {
                if (!context.mounted) return;
                context.pop();
                context.showMessage(message: "Created successfully".tl);
                widget.updateState();
              }
            });
          },
          child: Text("Submit".tl),
        ),
      ],
    );
  }
}

class _FavoriteFolder extends StatelessWidget {
  _FavoriteFolder(
    this.data,
    this.folderID,
    this.title, {
    this.embedded = false,
    this.selectedComic,
    this.selectedComicListenable,
    this.onComicTap,
    this.onComicDoubleTap,
  });

  final FavoriteData data;

  final String folderID;

  final String title;

  final bool embedded;

  final Comic? selectedComic;

  final ValueListenable<Comic?>? selectedComicListenable;

  final bool Function(Comic)? onComicTap;

  final bool Function(Comic)? onComicDoubleTap;

  final comicListKey = GlobalKey<ComicListState>();

  @override
  Widget build(BuildContext context) {
    final listenable = selectedComicListenable;
    if (listenable == null) {
      return _buildList(selectedComic);
    }
    return ValueListenableBuilder<Comic?>(
      valueListenable: listenable,
      builder: (context, selected, _) => _buildList(selected),
    );
  }

  Widget _buildList(Comic? selected) {
    return ComicList(
      key: comicListKey,
      enablePageStorage: true,
      selectedComic: selected,
      onComicTap: _networkTapHandler(onComicTap),
      onComicDoubleTap: _networkTapHandler(onComicDoubleTap),
      leadingSliver: SliverAppbar(
        title: Text(title),
        actions: [
          MenuButton(
            entries: [
              MenuEntry(
                icon: Icons.sync,
                text: "Convert to local".tl,
                onClick: () {
                  importNetworkFolder(data.key, 9999999, title, folderID);
                },
              ),
            ],
          ),
        ],
      ),
      errorLeading: Appbar(title: Text(title)),
      loadPage: data.loadComic == null
          ? null
          : (i) => data.loadComic!(i, folderID),
      loadNext: data.loadNext == null
          ? null
          : (next) => data.loadNext!(next, folderID),
      menuBuilder: (comic) {
        return [
          MenuEntry(
            icon: Icons.delete_outline,
            text: "Remove".tl,
            onClick: () async {
              var res = await _deleteComic(
                comic.id,
                null,
                comic.sourceKey,
                comic.favoriteId,
              );
              if (res) {
                comicListKey.currentState!.remove(comic);
              }
            },
          ),
        ];
      },
    );
  }
}
