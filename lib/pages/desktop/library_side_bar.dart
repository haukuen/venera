part of 'library_page.dart';

/// Folders shown before the "show more" toggle.
const _kVisibleFolderLimit = 4;

class _LibrarySideBar extends StatefulWidget {
  const _LibrarySideBar();

  @override
  State<_LibrarySideBar> createState() => _LibrarySideBarState();
}

class _LibrarySideBarState extends State<_LibrarySideBar> {
  @override
  void initState() {
    super.initState();
    LocalFavoritesManager().addListener(_refresh);
    HistoryManager().addListener(_refresh);
    LocalManager().addListener(_refresh);
    ReadLaterManager().addListener(_refresh);
    ImageFavoriteManager().addListener(_refresh);
    appdata.settings.addListener(_refresh);
  }

  @override
  void dispose() {
    LocalFavoritesManager().removeListener(_refresh);
    HistoryManager().removeListener(_refresh);
    LocalManager().removeListener(_refresh);
    ReadLaterManager().removeListener(_refresh);
    ImageFavoriteManager().removeListener(_refresh);
    appdata.settings.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final state = LibraryScope.of(context);
    return ListView(
      padding: const EdgeInsets.only(top: 14, bottom: 20),
      children: [
        _SectionTitle('Quick Views'.tl),
        _ViewEntry(
          icon: Icons.collections_bookmark_outlined,
          label: 'All Favorites'.tl,
          count: state.allFavoritesCount,
          selected: state.view == LibraryView.allFavorites,
          onTap: state.showAllFavorites,
        ),
        _ViewEntry(
          icon: Icons.history,
          label: 'History'.tl,
          count: state.historyCount,
          selected: state.view == LibraryView.history,
          onTap: () => state.showView(LibraryView.history),
        ),
        _ViewEntry(
          icon: Icons.folder_outlined,
          label: 'Local'.tl,
          count: state.localCount,
          selected: state.view == LibraryView.local,
          onTap: () => state.showView(LibraryView.local),
        ),
        if (BackupConfig.fromSettings().isValid)
          _ViewEntry(
            icon: Icons.archive_outlined,
            label: 'Comic Archive'.tl,
            selected: false,
            onTap: () => context.to(() => const ComicArchivePage()),
          ),
        if (state.imageFavoritesCount > 0)
          _ViewEntry(
            icon: Icons.image_outlined,
            label: 'Image Favorites'.tl,
            count: state.imageFavoritesCount,
            selected: state.view == LibraryView.imageFavorites,
            onTap: () => state.showView(LibraryView.imageFavorites),
          ),
        const _Divider(),
        _buildFolderSection(context, state),
        if (_networkFolders().isNotEmpty) ...[
          const _Divider(),
          _SectionTitle('Network'.tl),
          for (final key in _networkFolders())
            _ViewEntry(
              icon: Icons.cloud_outlined,
              label: getFavoriteDataOrNull(key)?.title ?? key,
              selected:
                  state.view == LibraryView.networkFolder &&
                  state.folder == key,
              onTap: () => state.showNetworkFolder(key),
            ),
        ],
      ],
    );
  }

  List<String> _networkFolders() {
    final withFavoriteData = ComicSource.all()
        .where((e) => e.favoriteData != null)
        .map((e) => e.favoriteData!.key)
        .toSet();
    final settings = appdata.settings['favorites'] as List;
    return settings
        .whereType<String>()
        .where((key) => withFavoriteData.contains(key))
        .toList();
  }

  Widget _buildFolderSection(BuildContext context, LibraryState state) {
    final manager = LocalFavoritesManager();
    final allFolders = manager.folderNames;
    final filter = state.folderFilter.trim().toLowerCase();
    final folders = filter.isEmpty
        ? allFolders
        : allFolders.where((f) => f.toLowerCase().contains(filter)).toList();
    final expanded = state.folderTreeExpanded || filter.isNotEmpty;
    final visible = expanded ? folders : folders.take(_kVisibleFolderLimit);
    final hiddenCount = folders.length - _kVisibleFolderLimit;
    final updatesFolder = state.updatesFolder;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(
          'Favorites'.tl,
          trailing: Text(
            '${manager.totalComics}',
            style: context.textTheme.labelMedium?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (allFolders.length > _kVisibleFolderLimit)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: TextField(
              onChanged: state.setFolderFilter,
              style: context.textTheme.bodySmall,
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                hintText: 'Filter folders'.tl,
                prefixIcon: const Icon(Icons.filter_list, size: 16),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
                isDense: true,
                filled: true,
                fillColor: context.colorScheme.surfaceContainer,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(
                    color: context.colorScheme.outlineVariant.withValues(
                      alpha: 0.5,
                    ),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(
                    color: context.colorScheme.outlineVariant.withValues(
                      alpha: 0.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        for (final name in visible)
          _ViewEntry(
            icon: name == updatesFolder
                ? Icons.push_pin_outlined
                : Icons.folder_outlined,
            label: name,
            badge: name == updatesFolder && state.updatesCount > 0
                ? state.updatesCount
                : null,
            count: manager.folderComics(name),
            selected:
                state.view == LibraryView.localFolder && state.folder == name,
            onTap: () => state.showLocalFolder(name),
          ),
        if (!expanded && hiddenCount > 0)
          _ViewEntry(
            icon: Icons.expand_more,
            label: 'Show @c more'.tlParams({'c': hiddenCount}),
            selected: false,
            onTap: () => state.setFolderTreeExpanded(true),
          )
        else if (expanded && state.folderTreeExpanded && filter.isEmpty)
          _ViewEntry(
            icon: Icons.expand_less,
            label: 'Show less'.tl,
            selected: false,
            onTap: () => state.setFolderTreeExpanded(false),
          ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 4),
      child: Row(
        children: [
          Text(
            text,
            style: context.textTheme.labelMedium?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(width: 6),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Divider(height: 1, color: context.colorScheme.outlineVariant),
    );
  }
}

/// A row in the view tree. Selected rows get the M3 rail indicator shape.
class _ViewEntry extends StatefulWidget {
  const _ViewEntry({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.badge,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  /// Emphasised count (e.g. new chapters); drawn as an error-coloured pill.
  final int? badge;

  @override
  State<_ViewEntry> createState() => _ViewEntryState();
}

class _ViewEntryState extends State<_ViewEntry> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final rowRadius = BorderRadius.circular(AppRadius.control);
    final selected = widget.selected;
    return Semantics(
      button: true,
      selected: selected,
      label: widget.count == null
          ? widget.label
          : '${widget.label}, ${widget.count}',
      child: Tooltip(
        message: widget.label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          child: AnimatedScale(
            scale: _pressed ? 0.985 : 1.0,
            duration: AppMotion.stateChange,
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: AppMotion.stateChange,
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                color: selected
                    ? colorScheme.primary.withValues(alpha: 0.10)
                    : Colors.transparent,
                borderRadius: rowRadius,
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: rowRadius,
                  hoverColor: colorScheme.surfaceContainerHigh,
                  splashColor: colorScheme.primary.withValues(alpha: 0.10),
                  highlightColor: colorScheme.onSurface.withValues(alpha: 0.07),
                  onHighlightChanged: (value) {
                    if (_pressed != value) setState(() => _pressed = value);
                  },
                  onTap: widget.onTap,
                  child: SizedBox(
                    height: 38,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          Icon(
                            widget.icon,
                            size: 18,
                            color: selected
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ExcludeSemantics(
                              child: Text(
                                widget.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textTheme.bodyMedium?.copyWith(
                                  fontWeight: selected ? FontWeight.w600 : null,
                                  color: selected ? colorScheme.primary : null,
                                ),
                              ),
                            ),
                          ),
                          if (widget.badge != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.error,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.full,
                                ),
                              ),
                              child: Text(
                                widget.badge.toString(),
                                style: context.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onError,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          if (widget.count != null)
                            ExcludeSemantics(
                              child: Text(
                                widget.count.toString(),
                                style: context.textTheme.labelMedium?.copyWith(
                                  color: selected
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
