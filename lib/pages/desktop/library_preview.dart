part of 'library_page.dart';

class _LibraryPreview extends StatefulWidget {
  const _LibraryPreview();

  @override
  State<_LibraryPreview> createState() => _LibraryPreviewState();
}

class _LibraryPreviewState extends State<_LibraryPreview> {
  /// Details loaded per comic for the session, so re-selecting does not
  /// refetch. Keyed by sourceKey/id.
  static final _detailsCache = <String, ComicDetails>{};

  String? _loadedKey;

  ComicDetails? _details;

  bool _loading = false;

  int _requestId = 0;

  @override
  Widget build(BuildContext context) {
    final state = LibraryScope.of(context);
    final comic = state.selected ?? _lastRead();
    if (comic == null) {
      return Material(
        color: context.colorScheme.surfaceContainer,
        child: _buildEmpty(context),
      );
    }
    _ensureDetails(comic);
    return Material(
      color: context.colorScheme.surfaceContainer,
      child: ListenableBuilder(
        // Progress and downloaded state change while reading or downloading;
        // both managers notify.
        listenable: Listenable.merge([HistoryManager(), LocalManager()]),
        builder: (context, _) => _buildPreview(context, comic),
      ),
    );
  }

  String _keyOf(Comic comic) => '${comic.sourceKey}/${comic.id}';

  /// Fetches the comic's details (chapters, description, author) for network
  /// comics. A local or downloaded comic already has its chapters locally.
  void _ensureDetails(Comic comic) {
    final key = _keyOf(comic);
    if (_loadedKey == key) return;
    _loadedKey = key;
    _details = _detailsCache[key];
    _loading = false;
    final requestId = ++_requestId;
    if (_details != null || comic.sourceKey == 'local') return;
    final loader = ComicSource.find(comic.sourceKey)?.loadComicInfo;
    if (loader == null) return;
    _loading = true;
    loader(comic.id)
        .then((res) {
          if (!res.error) _detailsCache[key] = res.data;
          if (!mounted || requestId != _requestId) return;
          setState(() {
            _loading = false;
            if (!res.error) _details = res.data;
          });
        })
        .catchError((_) {
          if (!mounted || requestId != _requestId) return;
          setState(() => _loading = false);
        });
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
          ],
        ),
      ),
    );
  }

  Widget _buildPreview(BuildContext context, Comic comic) {
    final type = ComicType.fromKey(comic.sourceKey);
    final history = HistoryManager().find(comic.id, type);
    final isLocal = comic is LocalComic || comic.sourceKey == 'local';
    final downloaded = LocalManager().isDownloaded(comic.id, type);
    final source = ComicSource.find(comic.sourceKey);
    final chapters = _chaptersOf(comic);
    final tags = _tagsOf(comic);
    final author = _authorOf(comic);
    final description = _descriptionOf(comic);

    final button = _buildPrimaryButton(
      context,
      comic,
      history,
      chapters,
      isLocal,
    );
    return SmoothCustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildCover(context, comic),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _buildProgress(context, history, chapters),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: button,
          ),
        ),
        if (tags.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Text(
                'Tags'.tl,
                style: context.textTheme.labelMedium?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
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
                        labelStyle: context.textTheme.labelSmall,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _searchTag(context, tag, source),
                      ),
                    ),
                ],
              ),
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
      height: 132,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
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
          Chip(
            avatar: const Icon(Icons.download_done, size: 14),
            label: Text('Local'.tl),
            labelStyle: context.textTheme.labelSmall,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
          )
        else if (source != null)
          Chip(
            label: Text(source.name),
            labelStyle: context.textTheme.labelSmall,
            visualDensity: VisualDensity.compact,
            backgroundColor: colorScheme.surfaceContainerHighest,
          ),
        if (total > 0)
          Text(
            '@c chapters'.tlParams({'c': total}),
            style: context.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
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
      return Text(
        'Not started'.tl,
        style: context.textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }
    final total = chapters?.length ?? 0;
    if (total > 0) {
      // Progress over the whole comic: the chapter we are in plus how far
      // through that chapter we are.
      final ep = history.ep.clamp(1, total);
      final pageFraction = history.maxPage != null && history.maxPage! > 0
          ? (history.page / history.maxPage!).clamp(0.0, 1.0)
          : 0.0;
      final ratio = ((ep - 1 + pageFraction) / total).clamp(0.0, 1.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Chapter @ep'.tlParams({'ep': history.ep}),
                style: context.textTheme.bodySmall,
              ),
              const Spacer(),
              Text(
                '${history.ep} / $total',
                style: context.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: ratio),
          if (history.maxPage != null && history.maxPage! > 0) ...[
            const SizedBox(height: 6),
            Text(
              '${'Page @page'.tlParams({'page': history.page})} / ${history.maxPage}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      );
    }
    // No chapter list available: fall back to progress within the chapter.
    final page = history.page;
    final maxPage = history.maxPage;
    final ratio = maxPage == null || maxPage == 0 ? null : page / maxPage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Chapter @ep'.tlParams({'ep': history.ep}),
              style: context.textTheme.bodySmall,
            ),
            const Spacer(),
            if (maxPage != null)
              Text(
                '$page / $maxPage',
                style: context.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (ratio != null)
          LinearProgressIndicator(value: ratio.clamp(0.0, 1.0))
        else
          LinearProgressIndicator(value: 1, color: colorScheme.outline),
        const SizedBox(height: 6),
        Text(
          history.description,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildPrimaryButton(
    BuildContext context,
    Comic comic,
    History? history,
    ComicChapters? chapters,
    bool isLocal,
  ) {
    if (_loading && chapters == null) {
      // Wait for the chapter list before deciding between "Start" and
      // "Select Chapter", so a multi-chapter comic does not jump straight
      // into chapter 1.
      return const SizedBox(
        height: 40,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final hasProgress = history != null && (history.ep > 1 || history.page > 1);
    final multiChapter = (chapters?.length ?? 0) > 1;
    if (!hasProgress && multiChapter) {
      // A multi-chapter comic without progress: let the user pick a chapter
      // instead of silently jumping into the first one.
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () => _showChapterPicker(context, comic, chapters!),
          icon: const Icon(Icons.list),
          label: Text('Select Chapter'.tl),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () => _openReader(context, comic),
        icon: Icon(hasProgress ? Icons.menu_book : Icons.play_arrow),
        label: Text(
          hasProgress
              ? 'Continue Chapter @ep'.tlParams({'ep': history.ep})
              : 'Start'.tl,
        ),
      ),
    );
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

  void _showChapterPicker(
    BuildContext context,
    Comic comic,
    ComicChapters chapters,
  ) {
    final history = HistoryManager().find(
      comic.id,
      ComicType.fromKey(comic.sourceKey),
    );
    showPopUpWidget(
      context,
      _ChapterPicker(comic: comic, chapters: chapters, history: history),
      width: 520,
      maxHeightFactor: 0.8,
    );
  }

  void _searchTag(BuildContext context, String tag, ComicSource? source) {
    final keyword = tag.contains(':') ? tag.split(':')[1] : tag;
    App.mainNavigatorKey?.currentContext?.to(
      () => SearchPage(initialText: keyword),
    );
  }
}

/// Popup listing a comic's chapters so one can be picked before reading.
class _ChapterPicker extends StatelessWidget {
  const _ChapterPicker({
    required this.comic,
    required this.chapters,
    required this.history,
  });

  final Comic comic;

  final ComicChapters chapters;

  final History? history;

  @override
  Widget build(BuildContext context) {
    final titles = chapters.titles.toList();
    return PopUpWidgetScaffold(
      title: 'Chapters'.tl,
      body: ListView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: titles.length,
        itemBuilder: (context, i) {
          final flatIndex = i + 1;
          final isCurrent = history?.ep == flatIndex;
          final isRead = _isRead(flatIndex);
          return ListTile(
            dense: true,
            selected: isCurrent,
            title: Text(
              titles[i],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: isRead && !isCurrent
                  ? TextStyle(color: context.colorScheme.outline)
                  : null,
            ),
            trailing: isCurrent
                ? Icon(Icons.play_arrow, color: context.colorScheme.primary)
                : null,
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              _openChapter(flatIndex);
            },
          );
        },
      ),
    );
  }

  bool _isRead(int flatIndex) {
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

  void _openChapter(int flatIndex) {
    if (comic is LocalComic) {
      (comic as LocalComic).read(chapter: flatIndex);
      return;
    }
    if (comic.sourceKey == 'local') {
      final local = LocalManager().find(comic.id, ComicType.local);
      if (local != null) {
        local.read(chapter: flatIndex);
        return;
      }
    }
    App.rootContext.to(
      () => ReaderWithLoading(
        id: comic.id,
        sourceKey: comic.sourceKey,
        initialEp: flatIndex,
        initialPage: 1,
      ),
    );
  }
}
