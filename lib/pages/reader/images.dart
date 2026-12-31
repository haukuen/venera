part of 'reader.dart';

class _ChapterPagesResult {
  const _ChapterPagesResult.success(this.images, {required this.fromCache})
    : error = null;

  const _ChapterPagesResult.failure(this.error)
    : images = null,
      fromCache = false;

  final List<String>? images;

  final String? error;

  final bool fromCache;
}

String _chapterEid(_ReaderState reader, int chapter) =>
    reader.widget.chapters?.ids.elementAtOrNull(chapter - 1) ?? '0';

String _comicPagesCacheKey(_ReaderState reader, int chapter) =>
    "loadComicPages@${reader.type.sourceKey}@${reader.cid}@${_chapterEid(reader, chapter)}";

Future<void> _saveChapterPagesCache(String key, List<String> images) async {
  try {
    var data = utf8.encode(jsonEncode(images));
    await CacheManager().writeCache(key, data);
  } catch (e) {
    Log.warning("Reader", "Failed to save pages cache: $e");
  }
}

Future<void> _deleteChapterPagesCache(_ReaderState reader, int chapter) {
  return CacheManager().delete(_comicPagesCacheKey(reader, chapter));
}

/// Loads the image list for [chapter] from local storage, the pages cache or
/// the comic source. Used by both the single-chapter loader and the merged
/// continuous mode which preloads the next chapter.
Future<_ChapterPagesResult> _loadChapterPages(
  _ReaderState reader,
  int chapter,
) async {
  try {
    if (reader.type == ComicType.local ||
        LocalManager().isDownloaded(
          reader.cid,
          reader.type,
          chapter,
          reader.widget.chapters,
        )) {
      var images = await LocalManager().getImages(
        reader.cid,
        reader.type,
        chapter,
      );
      return _ChapterPagesResult.success(images, fromCache: false);
    }

    var cacheKey = _comicPagesCacheKey(reader, chapter);
    var cacheFile = await CacheManager().findCache(cacheKey);
    if (cacheFile != null) {
      try {
        var cacheData = await cacheFile.readAsBytes();
        var cacheList = (jsonDecode(utf8.decode(cacheData)) as List)
            .cast<String>();
        return _ChapterPagesResult.success(cacheList, fromCache: true);
      } catch (_) {
        // Cache corrupted, fall through to network request
      }
    }

    var cp = reader.widget.chapters?.ids.elementAtOrNull(chapter - 1);
    var res = await reader.type.comicSource!.loadComicPages!(
      reader.widget.cid,
      cp,
    );
    if (res.error) {
      return _ChapterPagesResult.failure(res.errorMessage);
    }
    unawaited(_saveChapterPagesCache(cacheKey, res.data));
    return _ChapterPagesResult.success(res.data, fromCache: false);
  } catch (e) {
    return _ChapterPagesResult.failure(e.toString());
  }
}

class _ReaderImages extends StatefulWidget {
  const _ReaderImages({super.key});

  @override
  State<_ReaderImages> createState() => _ReaderImagesState();
}

class _ReaderImagesState extends State<_ReaderImages> {
  String? error;

  bool inProgress = false;

  /// Whether the current page list was read from the pages cache. A cached
  /// list may hold expired image URLs, so one failed image justifies a single
  /// reload with a freshly fetched list. A failure on a freshly fetched or
  /// local list is a dead image; reloading would loop forever, so the
  /// per-image error UI handles it instead.
  bool _pagesFromCache = false;

  late _ReaderState reader;

  int _loadGeneration = 0;

  int _seenChapterSession = -1;

  @override
  void initState() {
    reader = context.reader;
    _seenChapterSession = reader.chapterSession;
    reader.isLoading = true;
    super.initState();
  }

  @override
  void didUpdateWidget(covariant _ReaderImages oldWidget) {
    super.didUpdateWidget(oldWidget);
    reader = context.reader;
    if (reader.chapterSession != _seenChapterSession) {
      _seenChapterSession = reader.chapterSession;
      _loadGeneration++;
      inProgress = false;
      error = null;
      _pagesFromCache = false;
    }
  }

  @override
  void dispose() {
    super.dispose();
    ImageDownloader.cancelAllLoadingImages();
  }

  void _onPagesCacheInvalid() {
    if (!mounted || inProgress || !_pagesFromCache) return;
    _pagesFromCache = false;
    // Drop the suspect cache, otherwise the reload would read the same
    // expired URLs again.
    unawaited(_deleteChapterPagesCache(reader, reader.chapter));
    setState(() {
      error = null;
      reader.isLoading = true;
    });
    context.readerScaffold.update();
  }

  /// Handle jumping to last page when _jumpToLastPageOnLoad is true
  void _handleJumpToLastPage() {
    if (reader._jumpToLastPageOnLoad) {
      reader._page = reader.maxPage;
      reader._jumpToLastPageOnLoad = false;
    }
  }

  void load() async {
    if (inProgress) return;
    inProgress = true;
    final generation = ++_loadGeneration;
    final chapter = reader.chapter;
    final result = await _loadChapterPages(reader, chapter);
    if (!mounted ||
        generation != _loadGeneration ||
        chapter != reader.chapter) {
      return;
    }
    if (result.error != null) {
      setState(() {
        error = result.error;
        reader.isLoading = false;
        inProgress = false;
      });
    } else {
      setState(() {
        reader.images = result.images;
        reader.currentChapterPagesFromCache = result.fromCache;
        _pagesFromCache = result.fromCache;
        reader.isLoading = false;
        inProgress = false;
        _handleJumpToLastPage();
        Future.microtask(() {
          reader.updateHistory();
        });
      });
    }
    if (!mounted) return;
    context.readerScaffold.update();
  }

  @override
  Widget build(BuildContext context) {
    if (reader.isLoading) {
      load();
      return const Center(child: CircularProgressIndicator());
    } else if (error != null) {
      return GestureDetector(
        onTap: () {
          context.readerScaffold.openOrClose();
        },
        child: SizedBox.expand(
          child: NetworkError(
            message: error!,
            retry: () {
              setState(() {
                reader.isLoading = true;
                error = null;
              });
            },
          ),
        ),
      );
    } else {
      if (reader.mode.isGallery) {
        var showComments =
            appdata.settings.getReaderSetting(
              reader.cid,
              reader.type.sourceKey,
              'showChapterComments',
            ) ==
            true;
        var showCommentsAtEnd =
            appdata.settings.getReaderSetting(
              reader.cid,
              reader.type.sourceKey,
              'showChapterCommentsAtEnd',
            ) ==
            true;
        return _GalleryMode(
          key: Key(
            '${reader.mode.key}_${reader.imagesPerPage}_${showComments}_$showCommentsAtEnd',
          ),
        );
      } else {
        return _ContinuousMode(key: Key(reader.mode.key));
      }
    }
  }
}

class _SwipeChangeChapterProgress extends StatefulWidget {
  const _SwipeChangeChapterProgress({this.controller, required this.isPrev});

  final ScrollController? controller;

  final bool isPrev;

  @override
  State<_SwipeChangeChapterProgress> createState() =>
      _SwipeChangeChapterProgressState();
}

class _SwipeChangeChapterProgressState
    extends State<_SwipeChangeChapterProgress> {
  double value = 0;

  late final isPrev = widget.isPrev;

  ScrollController? controller;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      controller = widget.controller;
      controller!.addListener(onScroll);
    }
  }

  @override
  void didUpdateWidget(covariant _SwipeChangeChapterProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      controller?.removeListener(onScroll);
      controller = widget.controller;
      controller?.addListener(onScroll);
      if (value != 0) {
        setState(() {
          value = 0;
        });
      }
    }
  }

  @override
  void dispose() {
    super.dispose();
    controller?.removeListener(onScroll);
  }

  void onScroll() {
    var position = controller!.position.pixels;
    var offset = isPrev
        ? controller!.position.minScrollExtent - position
        : position - controller!.position.maxScrollExtent;
    var newValue = offset / _kChangeChapterOffset;
    newValue = newValue.clamp(0.0, 1.0);
    if (newValue != value) {
      setState(() {
        value = newValue;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.isPrev
        ? "Swipe down for previous chapter".tl
        : "Swipe up for next chapter".tl;

    return CustomPaint(
      painter: _ProgressPainter(
        value: value,
        backgroundColor: context.colorScheme.surfaceContainerLow,
        color: context.colorScheme.surfaceContainerHighest,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            widget.isPrev ? Icons.arrow_downward : Icons.arrow_upward,
            color: context.colorScheme.onSurface,
            size: 16,
          ),
          const SizedBox(width: 4),
          Text(msg),
        ],
      ).paddingVertical(6).paddingHorizontal(16),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  final double value;

  final Color backgroundColor;

  final Color color;

  const _ProgressPainter({
    required this.value,
    required this.backgroundColor,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        0,
        size.width,
        size.height,
        Radius.circular(AppRadius.xl),
      ),
      paint,
    );

    paint.color = color;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        0,
        size.width * value,
        size.height,
        Radius.circular(AppRadius.xl),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ProgressPainter ||
        oldDelegate.value != value ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.color != color;
  }
}
