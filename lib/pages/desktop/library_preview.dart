part of 'library_page.dart';

class _LibraryPreview extends StatelessWidget {
  const _LibraryPreview();

  @override
  Widget build(BuildContext context) {
    final state = LibraryScope.of(context);
    final comic = state.selected ?? _lastRead();
    return Material(
      color: context.colorScheme.surfaceContainer,
      child: comic == null
          ? _buildEmpty(context)
          : ListenableBuilder(
              // Progress and downloaded state change while reading or
              // downloading; both managers notify.
              listenable: Listenable.merge([HistoryManager(), LocalManager()]),
              builder: (context, _) => _buildPreview(context, comic),
            ),
    );
  }

  Comic? _lastRead() {
    final recent = HistoryManager().getRecent();
    return recent.isEmpty ? null : recent.first;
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
    final tags = _tagsOf(comic);

    final button = _buildPrimaryButton(context, comic, history, isLocal);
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
                      if (comic.subtitle?.isNotEmpty == true) ...[
                        const SizedBox(height: 4),
                        Text(
                          comic.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      _buildSourceLine(context, source, isLocal, downloaded),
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
            child: _buildProgress(context, history),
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
        if (comic.description.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Text(
                comic.description,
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

  List<String> _tagsOf(Comic comic) {
    // ComicDetails.tags is a Map, shadowing the interface's List getter, so
    // each shape is matched explicitly rather than through `comic.tags`.
    return switch (comic) {
      FavoriteItem(:final tags) => tags,
      ComicDetails(:final tags) => tags.values.expand((e) => e).toList(),
      _ => comic.tags ?? const [],
    };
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
  ) {
    final colorScheme = context.colorScheme;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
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
      ],
    );
  }

  Widget _buildProgress(BuildContext context, History? history) {
    final colorScheme = context.colorScheme;
    if (history == null) {
      return Text(
        'Not started'.tl,
        style: context.textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }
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
    bool isLocal,
  ) {
    final hasProgress = history != null && (history.ep > 1 || history.page > 1);
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () => _read(context, comic),
        icon: Icon(hasProgress ? Icons.menu_book : Icons.play_arrow),
        label: Text(
          hasProgress
              ? 'Continue Chapter @ep'.tlParams({'ep': history.ep})
              : 'Start'.tl,
        ),
      ),
    );
  }

  void _read(BuildContext context, Comic comic) {
    if (comic is LocalComic) {
      comic.read();
      return;
    }
    App.mainNavigatorKey?.currentContext?.to(
      () => ReaderWithLoading(id: comic.id, sourceKey: comic.sourceKey),
    );
  }

  void _searchTag(BuildContext context, String tag, ComicSource? source) {
    final keyword = tag.contains(':') ? tag.split(':')[1] : tag;
    App.mainNavigatorKey?.currentContext?.to(
      () => SearchPage(initialText: keyword),
    );
  }
}
