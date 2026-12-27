part of 'library_page.dart';

class _LibraryPreview extends StatefulWidget {
  const _LibraryPreview({this.selected, this.onCollapse});

  /// The comic to preview; null falls back to the last read.
  final Comic? selected;

  /// Hides the preview pane (shown as a button in the preview header).
  final VoidCallback? onCollapse;

  @override
  State<_LibraryPreview> createState() => _LibraryPreviewState();
}

class _LibraryPreviewState extends State<_LibraryPreview> {
  /// Details loaded per comic for the session, LRU-bounded so long browsing
  /// sessions do not grow memory without limit. Keyed by sourceKey/id.
  static const _kDetailsCacheLimit = 50;

  static final _detailsCache = <String, ComicDetails>{};

  /// Progress and downloaded state change while reading or downloading;
  /// both managers notify. Kept in one object so rebuilds do not churn
  /// listener subscriptions.
  late final Listenable _progressListenable = Listenable.merge([
    HistoryManager(),
    LocalManager(),
  ]);

  final _scrollController = ScrollController();

  String? _loadedKey;

  ComicDetails? _details;

  bool _loadingDetails = false;

  String? _detailsError;

  int _requestId = 0;

  @override
  void didUpdateWidget(covariant _LibraryPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldComic = oldWidget.selected ?? _lastRead();
    final newComic = widget.selected ?? _lastRead();
    final oldKey = oldComic == null ? null : _keyOf(oldComic);
    final newKey = newComic == null ? null : _keyOf(newComic);
    if (oldKey != newKey) _scrollToTop();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _scrollController.jumpTo(0);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFallback = widget.selected == null;
    final comic = widget.selected ?? _lastRead();
    if (comic == null) {
      return Material(
        color: context.colorScheme.surfaceContainer,
        child: _withCollapseButton(_buildEmpty(context)),
      );
    }
    _ensureDetails(comic);
    return Material(
      color: context.colorScheme.surfaceContainer,
      child: _withCollapseButton(
        ListenableBuilder(
          listenable: _progressListenable,
          builder: (context, _) =>
              _buildPreview(context, comic, isFallback: isFallback),
        ),
      ),
    );
  }

  Widget _withCollapseButton(Widget child) {
    if (widget.onCollapse == null) return child;
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          top: 6,
          right: 6,
          child: Material(
            color: Colors.transparent,
            child: Tooltip(
              message: 'Hide preview'.tl,
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                iconSize: 18,
                icon: const Icon(Icons.keyboard_arrow_right),
                onPressed: widget.onCollapse,
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _keyOf(Comic comic) => '${comic.sourceKey}/${comic.id}';

  ComicDetails? _cachedDetails(String key) {
    final cached = _detailsCache.remove(key);
    if (cached != null) _detailsCache[key] = cached;
    return cached;
  }

  void _cacheDetails(String key, ComicDetails details) {
    _detailsCache.remove(key);
    _detailsCache[key] = details;
    while (_detailsCache.length > _kDetailsCacheLimit) {
      _detailsCache.remove(_detailsCache.keys.first);
    }
  }

  /// Fetches the comic's details (chapters, description, author) for network
  /// comics. A local or downloaded comic already has its chapters locally.
  void _ensureDetails(Comic comic) {
    final key = _keyOf(comic);
    if (_loadedKey == key) return;
    _loadedKey = key;
    _details = _cachedDetails(key);
    _detailsError = null;
    _loadingDetails = false;
    final requestId = ++_requestId;
    if (_details != null || comic.sourceKey == 'local') return;
    final loader = ComicSource.find(comic.sourceKey)?.loadComicInfo;
    if (loader == null) return;
    _loadingDetails = true;
    loader(comic.id)
        .then((res) {
          if (!mounted || requestId != _requestId) return;
          setState(() {
            _loadingDetails = false;
            if (res.error) {
              _detailsError = res.errorMessage ?? 'Error'.tl;
            } else {
              _cacheDetails(key, res.data);
              _details = res.data;
            }
          });
        })
        .catchError((Object error) {
          if (!mounted || requestId != _requestId) return;
          setState(() {
            _loadingDetails = false;
            _detailsError = error.toString();
          });
        });
  }

  void _retryDetails() {
    _loadedKey = null;
    _details = null;
    _detailsError = null;
    _loadingDetails = false;
    setState(() {});
  }

  Comic? _lastRead() {
    final recent = HistoryManager().getRecent();
    return recent.isEmpty ? null : recent.first;
  }

  ComicChapters? _chaptersOf(Comic comic) {
    if (comic is LocalComic) return comic.chapters;
    final type = ComicType.fromKey(comic.sourceKey);
    final local = LocalManager().find(comic.id, type);
    if (local?.chapters != null) return local!.chapters;
    return _details?.chapters;
  }

  String? _authorOf(Comic comic) {
    final fromDetails = _details?.findAuthor();
    if (fromDetails != null && fromDetails.isNotEmpty) return fromDetails;
    final subtitle = comic.subtitle;
    if (subtitle != null && subtitle.isNotEmpty) return subtitle;
    return null;
  }

  String _descriptionOf(Comic comic) {
    final fromDetails = _details?.description;
    if (fromDetails != null && fromDetails.isNotEmpty) return fromDetails;
    return comic.description;
  }

  List<String> _tagsOf(Comic comic) {
    // ComicDetails.tags is a Map, shadowing the interface's List getter, so
    // each shape is matched explicitly rather than through `comic.tags`.
    final base = switch (comic) {
      FavoriteItem(:final tags) => tags,
      ComicDetails(:final tags) => tags.values.expand((e) => e).toList(),
      _ => comic.tags ?? const <String>[],
    };
    if (base.isNotEmpty) return base;
    final details = _details;
    if (details != null) {
      return details.tags.values.expand((e) => e).toList();
    }
    return const [];
  }

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_stories_outlined,
              size: 40,
              color: context.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'Select a comic to preview'.tl,
              textAlign: TextAlign.center,
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Click to preview · Double-click to open'.tl,
              textAlign: TextAlign.center,
              style: context.textTheme.labelSmall?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreview(
    BuildContext context,
    Comic comic, {
    required bool isFallback,
  }) {
    final type = ComicType.fromKey(comic.sourceKey);
    final history = HistoryManager().find(comic.id, type);
    final isLocal = comic is LocalComic || comic.sourceKey == 'local';
    final downloaded = LocalManager().isDownloaded(comic.id, type);
    final source = ComicSource.find(comic.sourceKey);
    final chapters = _chaptersOf(comic);
    final tags = _tagsOf(comic);
    final author = _authorOf(comic);
    final description = _descriptionOf(comic);
    final colorScheme = context.colorScheme;

    final button = _buildPrimaryButton(context, comic, history, chapters);
    final chapterTitles = chapters?.titles.toList() ?? const <String>[];
    return SmoothCustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              widget.onCollapse != null ? 40 : 20,
              0,
            ),
            child: Text(
              'Quick preview'.tl,
              style: context.textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              widget.onCollapse != null ? 40 : 20,
              12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildCover(context, comic),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isFallback) ...[
                        Text(
                          'Recently read'.tl,
                          style: context.textTheme.labelSmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        comic.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (author != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      _buildSourceLine(
                        context,
                        source,
                        isLocal,
                        downloaded,
                        chapters,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: _buildProgress(context, history, chapters),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: button,
          ),
        ),
        if (_loadingDetails)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          ),
        if (_detailsError != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 16, color: colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _detailsError!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(onPressed: _retryDetails, child: Text('Retry'.tl)),
                ],
              ),
            ),
          ),
        if (tags.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
              child: Text(
                'Tags'.tl,
                style: context.textTheme.labelMedium?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in tags.take(8))
                    Tooltip(
                      message: tag,
                      child: ActionChip(
                        label: Text(
                          tag,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        labelStyle: context.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                        backgroundColor: colorScheme.surfaceContainer,
                        side: BorderSide.none,
                        shape: const StadiumBorder(),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        onPressed: () => _searchTag(context, tag, source),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        if (chapterTitles.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Row(
                children: [
                  Text(
                    'Chapters'.tl,
                    style: context.textTheme.labelMedium?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                    child: Text(
                      '${chapterTitles.length}',
                      style: context.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: chapterTitles.length,
            itemBuilder: (context, i) => _buildChapterEntry(
              context,
              comic,
              chapters!,
              i + 1,
              chapterTitles[i],
              history,
            ),
          ),
        ],
        if (description.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Text(
                description,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCover(BuildContext context, Comic comic) {
    final image = findComicImageProvider(comic);
    return Container(
      width: 96,
      height: 128,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.control),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: image == null
          ? const SizedBox.shrink()
          : Image(
              image: image,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
    );
  }

  Widget _badgePill(
    BuildContext context,
    String text, {
    IconData? icon,
    bool primary = false,
  }) {
    final scheme = context.colorScheme;
    final background = primary
        ? scheme.secondaryContainer
        : scheme.surfaceContainer;
    final foreground = primary
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: context.textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceLine(
    BuildContext context,
    ComicSource? source,
    bool isLocal,
    bool downloaded,
    ComicChapters? chapters,
  ) {
    final colorScheme = context.colorScheme;
    final total = chapters?.length ?? 0;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (isLocal || downloaded)
          _badgePill(
            context,
            'Local'.tl,
            icon: Icons.download_done,
            primary: true,
          )
        else if (source != null)
          _badgePill(context, source.name, primary: true),
        if (total > 0)
          Text(
            '@c chapters'.tlParams({'c': total}),
            style: context.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
  }

  Widget _progressCard(
    BuildContext context, {
    required Widget header,
    double? ratio,
    Widget? footer,
  }) {
    final scheme = context.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.full),
            child: ratio == null
                ? LinearProgressIndicator(
                    minHeight: 6,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: scheme.outline,
                  )
                : LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
          ),
          if (footer != null) ...[const SizedBox(height: 8), footer],
        ],
      ),
    );
  }

  Widget _progressTitle(
    BuildContext context,
    String title, {
    String? trailing,
  }) {
    final scheme = context.colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.labelMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Text(
            trailing,
            style: context.textTheme.labelSmall?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildProgress(
    BuildContext context,
    History? history,
    ComicChapters? chapters,
  ) {
    final colorScheme = context.colorScheme;
    if (history == null) {
      return _progressCard(
        context,
        header: Row(
          children: [
            Icon(
              Icons.play_circle_outline,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Text(
              'Not started'.tl,
              style: context.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        ratio: 0,
      );
    }
    final total = chapters?.length ?? 0;
    if (total > 0) {
      // Progress over the whole comic: the chapter we are in plus how far
      // through that chapter we are.
      final ep = _flatEpOf(history, chapters).clamp(1, total);
      final pageFraction = history.maxPage != null && history.maxPage! > 0
          ? (history.page / history.maxPage!).clamp(0.0, 1.0)
          : 0.0;
      final ratio = ((ep - 1 + pageFraction) / total).clamp(0.0, 1.0);
      return _progressCard(
        context,
        header: _progressTitle(
          context,
          'Reading progress'.tl,
          trailing: '$ep / $total',
        ),
        ratio: ratio,
        footer: Text(
          'Chapter @ep'.tlParams({'ep': ep}) +
              (history.maxPage != null && history.maxPage! > 0
                  ? ' · ${'Page @page'.tlParams({'page': history.page})} / ${history.maxPage}'
                  : ''),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    // No chapter list available: fall back to progress within the chapter.
    final page = history.page;
    final maxPage = history.maxPage;
    final ratio = maxPage == null || maxPage == 0 ? null : page / maxPage;
    return _progressCard(
      context,
      header: _progressTitle(
        context,
        'Chapter @ep'.tlParams({'ep': history.ep}),
        trailing: maxPage == null ? null : '$page / $maxPage',
      ),
      ratio: ratio,
      footer: Text(
        history.description,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.textTheme.labelSmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildPrimaryButton(
    BuildContext context,
    Comic comic,
    History? history,
    ComicChapters? chapters,
  ) {
    final currentEp = history == null ? null : _flatEpOf(history, chapters);
    final hasProgress =
        history != null && ((currentEp ?? history.ep) > 1 || history.page > 1);
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: context.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: context.colorScheme.onPrimary,
          ),
        ),
        onPressed: () => _openReader(context, comic),
        icon: Icon(hasProgress ? Icons.menu_book : Icons.play_arrow, size: 18),
        label: Text(
          hasProgress
              ? 'Continue Chapter @ep'.tlParams({'ep': currentEp ?? history.ep})
              : 'Start'.tl,
        ),
      ),
    );
  }

  Widget _buildChapterEntry(
    BuildContext context,
    Comic comic,
    ComicChapters chapters,
    int flatIndex,
    String title,
    History? history,
  ) {
    final colorScheme = context.colorScheme;
    final isCurrent =
        history != null && _flatEpOf(history, chapters) == flatIndex;
    final isRead = _isRead(chapters, history, flatIndex);
    final color = isCurrent
        ? colorScheme.primary
        : isRead
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurface;
    return InkWell(
      onTap: () => _openChapter(comic, flatIndex),
      hoverColor: colorScheme.surfaceContainerHigh,
      child: SizedBox(
        height: 40,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 16,
                decoration: BoxDecoration(
                  color: isCurrent ? colorScheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: isCurrent ? FontWeight.w600 : null,
                  ),
                ),
              ),
              if (isCurrent) ...[
                const SizedBox(width: 6),
                Icon(Icons.play_arrow, size: 16, color: colorScheme.primary),
              ] else if (isRead) ...[
                const SizedBox(width: 6),
                Icon(Icons.check, size: 14, color: colorScheme.outline),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Flat 1-based chapter index of the reading position. Grouped history
  /// stores the chapter index within its group; the chapter list and the
  /// reader use a flat index across all groups.
  int _flatEpOf(History history, ComicChapters? chapters) {
    final group = history.group;
    if (group == null || chapters == null || !chapters.isGrouped) {
      return history.ep;
    }
    var offset = 0;
    for (var i = 0; i < group - 1 && i < chapters.groupCount; i++) {
      offset += chapters.getGroupByIndex(i).length;
    }
    return offset + history.ep;
  }

  bool _isRead(ComicChapters chapters, History? history, int flatIndex) {
    final read = history?.readEpisode;
    if (read == null || read.isEmpty) return false;
    if (read.contains(flatIndex.toString())) return true;
    // Grouped chapters record "groupIndex-chapterIndexInGroup".
    if (chapters.isGrouped) {
      var acc = 0;
      for (var g = 0; g < chapters.groupCount; g++) {
        final len = chapters.getGroupByIndex(g).length;
        if (flatIndex <= acc + len) {
          return read.contains('${g + 1}-${flatIndex - acc}');
        }
        acc += len;
      }
    }
    return false;
  }

  void _openReader(BuildContext context, Comic comic, {int? chapter}) {
    if (comic is LocalComic) {
      comic.read(chapter: chapter);
      return;
    }
    if (comic.sourceKey == 'local') {
      final local = LocalManager().find(comic.id, ComicType.local);
      if (local != null) {
        local.read(chapter: chapter);
        return;
      }
    }
    App.rootContext.to(
      () => ReaderWithLoading(
        id: comic.id,
        sourceKey: comic.sourceKey,
        initialEp: chapter,
        initialPage: chapter != null ? 1 : null,
      ),
    );
  }

  void _openChapter(Comic comic, int flatIndex) {
    _openReader(context, comic, chapter: flatIndex);
  }

  void _searchTag(BuildContext context, String tag, ComicSource? source) {
    final keyword = tag.contains(':') ? tag.split(':')[1] : tag;
    App.mainNavigatorKey?.currentContext?.to(
      () => SearchPage(initialText: keyword),
    );
  }
}
