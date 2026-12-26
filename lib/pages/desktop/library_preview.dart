part of 'library_page.dart';

class _LibraryPreview extends StatefulWidget {
  const _LibraryPreview({this.selected});

  /// The comic to preview; null falls back to the last read.
  final Comic? selected;

  @override
  State<_LibraryPreview> createState() => _LibraryPreviewState();
}

class _LibraryPreviewState extends State<_LibraryPreview> {
  /// Details loaded per comic for the session, so re-selecting does not
  /// refetch. Keyed by sourceKey/id.
  static final _detailsCache = <String, ComicDetails>{};

  /// Progress and downloaded state change while reading or downloading;
  /// both managers notify. Kept in one object so rebuilds do not churn
  /// listener subscriptions.
  late final Listenable _progressListenable = Listenable.merge([
    HistoryManager(),
    LocalManager(),
  ]);

  String? _loadedKey;

  ComicDetails? _details;

  int _requestId = 0;

  @override
  Widget build(BuildContext context) {
    final comic = widget.selected ?? _lastRead();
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
        listenable: _progressListenable,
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
    final requestId = ++_requestId;
    if (_details != null || comic.sourceKey == 'local') return;
    final loader = ComicSource.find(comic.sourceKey)?.loadComicInfo;
    if (loader == null) return;
    loader(comic.id)
        .then((res) {
          if (!res.error) _detailsCache[key] = res.data;
          if (!mounted || requestId != _requestId) return;
          setState(() {
            if (!res.error) _details = res.data;
          });
        })
        .catchError((_) {});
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

    final button = _buildPrimaryButton(context, comic, history, chapters);
    final chapterTitles = chapters?.titles.toList() ?? const <String>[];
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
        if (chapterTitles.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Row(
                children: [
                  Text(
                    'Chapters'.tl,
                    style: context.textTheme.labelMedium?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${chapterTitles.length}',
                    style: context.textTheme.labelSmall?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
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
      final ep = _flatEpOf(history, chapters).clamp(1, total);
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
                'Chapter @ep'.tlParams({'ep': ep}),
                style: context.textTheme.bodySmall,
              ),
              const Spacer(),
              Text(
                '$ep / $total',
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
  ) {
    final currentEp = history == null ? null : _flatEpOf(history, chapters);
    final hasProgress =
        history != null && ((currentEp ?? history.ep) > 1 || history.page > 1);
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () => _openReader(context, comic),
        icon: Icon(hasProgress ? Icons.menu_book : Icons.play_arrow),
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
        ? colorScheme.outline
        : colorScheme.onSurface;
    return InkWell(
      onTap: () => _openChapter(comic, flatIndex),
      child: SizedBox(
        height: 34,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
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
