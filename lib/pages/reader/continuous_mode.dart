part of 'package:venera/pages/reader/reader.dart';

class _MergedChapter {
  _MergedChapter({
    required this.chapter,
    required this.eid,
    required this.images,
    required this.fromCache,
  });

  final int chapter;

  final String eid;

  List<String> images;

  bool fromCache;
}

class _ContinuousMode extends StatefulWidget {
  const _ContinuousMode({super.key});

  @override
  State<_ContinuousMode> createState() => _ContinuousModeState();
}

class _ContinuousModeState extends State<_ContinuousMode>
    implements _ImageViewController {
  late _ReaderState reader;

  var itemScrollController = ItemScrollController();
  var itemPositionsListener = ItemPositionsListener.create();
  var photoViewController = PhotoViewController();
  ScrollController? _scrollController;

  ScrollController get scrollController => _scrollController!;

  var isCTRLPressed = false;
  static var _isMouseScrolling = false;
  var fingers = 0;
  bool disableScroll = false;

  late List<bool> cached;

  int get preCacheCount => appdata.settings["preloadImageCount"];

  /// Whether the user was scrolling the page.
  /// The gesture detector has a delay to detect tap event.
  /// To handle the tap event, we need to know if the user was scrolling before the delay.
  bool delayedIsScrolling = false;

  var imageStates = <State<ComicImage>>{};

  void delayedSetIsScrolling(bool value) {
    Future.delayed(
      const Duration(milliseconds: 300),
      () => delayedIsScrolling = value,
    );
  }

  bool prepareToPrevChapter = false;
  bool prepareToNextChapter = false;
  bool jumpToNextChapter = false;
  bool jumpToPrevChapter = false;

  bool isZoomedIn = false;
  bool isLongPressing = false;

  bool get _mergeEnabled => reader.mergeNextChapterEnabled;

  List<_MergedChapter>? _segments;

  final Set<int> _preDownloadedImageIndices = {};

  final Set<int> _reloadingChapters = {};

  int _visibleImageIndex = 0;

  bool _loadingNextChapter = false;

  String? _nextChapterError;

  int? _pendingScrollChapter;

  bool _pendingScrollToLastPage = false;

  int get _mergedTotalImages {
    final segments = _segments;
    if (segments == null) return 0;
    var total = 0;
    for (final segment in segments) {
      total += segment.images.length;
    }
    return total;
  }

  (_MergedChapter, int, int)? _segmentAtImageIndex(int imageIndex) {
    final segments = _segments;
    if (segments == null || imageIndex < 0) return null;
    var remaining = imageIndex;
    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      if (remaining < segment.images.length) {
        return (segment, remaining, i);
      }
      remaining -= segment.images.length;
    }
    return null;
  }

  int _mergedItemIndexForPage(int chapter, int page) {
    final segments = _segments;
    if (segments == null) return page;
    var offset = 0;
    for (final segment in segments) {
      if (segment.chapter == chapter) {
        final pageIndex = segment.images.isEmpty
            ? 0
            : (page - 1).clamp(0, segment.images.length - 1);
        return 1 + offset + pageIndex;
      }
      offset += segment.images.length;
    }
    return page;
  }

  @override
  void initState() {
    reader = context.reader;
    reader._imageViewController = this;
    itemPositionsListener.itemPositions.addListener(onPositionChanged);
    cached = List.filled(reader.maxPage + 2, false);
    if (_mergeEnabled) {
      final images = reader.images ?? <String>[];
      final segment = _MergedChapter(
        chapter: reader.chapter,
        eid: reader.eid,
        images: images,
        fromCache: reader.currentChapterPagesFromCache,
      );
      _segments = [segment];
      reader.images = images;
      _visibleImageIndex = (reader.page - 1).clamp(
        0,
        images.isEmpty ? 0 : images.length - 1,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _cacheMergedImages(_visibleImageIndex);
        _maybeLoadNextChapter();
      });
    }
    Future.delayed(const Duration(milliseconds: 100), () {
      if (!mounted) return;
      if (_mergeEnabled) {
        _cacheMergedImages(_visibleImageIndex);
      } else {
        cacheImages(reader.page);
      }
    });
    super.initState();
  }

  @override
  void dispose() {
    itemPositionsListener.itemPositions.removeListener(onPositionChanged);
    super.dispose();
  }

  void onPositionChanged() {
    final positions = itemPositionsListener.itemPositions.value;
    if (positions.isEmpty) {
      return;
    }
    if (_mergeEnabled) {
      _onMergedPositionChanged(positions);
      return;
    }
    var page = positions.first.index;
    page = page.clamp(1, reader.maxPage);
    if (page != reader.page) {
      reader.setPage(page);
      context.readerScaffold.update();
    }
    cacheImages(page);
  }

  void _onMergedPositionChanged(Iterable<ItemPosition> positions) {
    final total = _mergedTotalImages;
    ItemPosition? position;
    for (final p in positions) {
      if (p.index >= 1 && p.index <= total) {
        position = p;
        break;
      }
    }
    position ??= positions.first;
    final rawIndex = position.index;
    final imageIndex = total > 0 ? (rawIndex - 1).clamp(0, total - 1) : 0;
    final loc = _segmentAtImageIndex(imageIndex);
    if (loc != null) {
      final segment = loc.$1;
      final pageIndex = loc.$2;
      final localPage = pageIndex + 1;
      final chapterChanged = reader.chapter != segment.chapter;
      final imagesChanged = !identical(reader.images, segment.images);
      if (chapterChanged || imagesChanged) {
        reader.chapter = segment.chapter;
        reader.images = segment.images;
      }
      if (localPage != reader.page) {
        reader.page = localPage;
        context.readerScaffold.update();
      } else if (chapterChanged || imagesChanged) {
        reader.updateHistory();
        context.readerScaffold.update();
      }
    }
    _visibleImageIndex = imageIndex;
    _cacheMergedImages(imageIndex);
    _maybeLoadNextChapter();
  }

  void _cacheMergedImages(int imageIndex) {
    final total = _mergedTotalImages;
    if (total == 0) return;
    for (int i = imageIndex + 1; i <= imageIndex + preCacheCount; i++) {
      if (i < 0 || i >= total) continue;
      if (!_preDownloadedImageIndices.add(i)) continue;
      final loc = _segmentAtImageIndex(i);
      if (loc == null) continue;
      _preDownloadImageKey(loc.$1.images[loc.$2], loc.$1.eid, context);
    }
  }

  void _maybeLoadNextChapter({bool force = false}) {
    if (!_mergeEnabled || !mounted) return;
    final segments = _segments;
    if (segments == null || segments.isEmpty) return;
    if (_loadingNextChapter || _nextChapterError != null) return;
    final lastChapter = segments.last.chapter;
    if (lastChapter >= reader.maxChapter ||
        reader.isLastChapterOfGroupAt(lastChapter)) {
      return;
    }
    final total = _mergedTotalImages;
    final threshold = math.max(2, preCacheCount);
    if (force || total == 0 || _visibleImageIndex >= total - 1 - threshold) {
      unawaited(_loadNextChapter());
    }
  }

  Future<void> _loadNextChapter() async {
    if (!_mergeEnabled || _loadingNextChapter) return;
    final segments = _segments;
    if (segments == null || segments.isEmpty) return;
    final lastChapter = segments.last.chapter;
    if (lastChapter >= reader.maxChapter ||
        reader.isLastChapterOfGroupAt(lastChapter)) {
      return;
    }
    final target = lastChapter + 1;
    final session = reader.chapterSession;
    setState(() {
      _loadingNextChapter = true;
      _nextChapterError = null;
    });
    final result = await _loadChapterPages(reader, target);
    if (!mounted || reader.chapterSession != session) return;
    if (result.error != null || result.images == null) {
      _pendingScrollChapter = null;
      setState(() {
        _loadingNextChapter = false;
        _nextChapterError = result.error ?? "Failed to load chapter";
      });
      return;
    }
    if (_segments == null ||
        _segments!.isEmpty ||
        _segments!.last.chapter != lastChapter) {
      _pendingScrollChapter = null;
      setState(() {
        _loadingNextChapter = false;
      });
      return;
    }
    final pendingChapter = _pendingScrollChapter;
    final pendingToLastPage = _pendingScrollToLastPage;
    _pendingScrollChapter = null;
    setState(() {
      _segments!.add(
        _MergedChapter(
          chapter: target,
          eid: _chapterEid(reader, target),
          images: List<String>.of(result.images!),
          fromCache: result.fromCache,
        ),
      );
      _loadingNextChapter = false;
    });
    if (pendingChapter != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToMergedChapter(pendingChapter, toLastPage: pendingToLastPage);
      });
    }
  }

  void _retryLoadNextChapter() {
    if (_nextChapterError == null) return;
    setState(() {
      _nextChapterError = null;
    });
    unawaited(_loadNextChapter());
  }

  Future<void> _onSegmentLoadFailed(_MergedChapter segment) async {
    if (!mounted || !segment.fromCache) return;
    if (!_reloadingChapters.add(segment.chapter)) return;
    try {
      segment.fromCache = false;
      await _deleteChapterPagesCache(reader, segment.chapter);
      final result = await _loadChapterPages(reader, segment.chapter);
      if (!mounted || result.error != null || result.images == null) {
        return;
      }
      final index =
          _segments?.indexWhere((s) => s.chapter == segment.chapter) ?? -1;
      if (index < 0) return;
      setState(() {
        segment.images = List<String>.of(result.images!);
        segment.fromCache = result.fromCache;
        _preDownloadedImageIndices.clear();
      });
      if (reader.chapter == segment.chapter) {
        reader.images = segment.images;
        reader.updateHistory();
        context.readerScaffold.update();
      }
    } finally {
      _reloadingChapters.remove(segment.chapter);
    }
  }

  Widget _buildMergedFooter() {
    final segments = _segments;
    if (segments == null || segments.isEmpty) return const SizedBox();
    final lastChapter = segments.last.chapter;
    final hasNext =
        lastChapter < reader.maxChapter &&
        !reader.isLastChapterOfGroupAt(lastChapter);
    if (!hasNext) return const SizedBox();
    if (_nextChapterError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_nextChapterError!),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _retryLoadNextChapter,
              child: Text("Retry".tl),
            ),
          ],
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }

  Widget _buildComicImage(
    ImageProvider image, {
    double? width,
    double? height,
  }) {
    return ColoredBox(
      color: context.colorScheme.surface,
      child: ComicImage(
        filterQuality: FilterQuality.medium,
        image: image,
        width: width,
        height: height,
        fit: BoxFit.contain,
        onInit: (state) => imageStates.add(state),
        onDispose: (state) => imageStates.remove(state),
      ),
    );
  }

  double? _futurePosition;

  void smoothTo(double offset) {
    if (HardwareKeyboard.instance.isShiftPressed) {
      return;
    }
    var currentLocation = scrollController.position.pixels;
    var old = _futurePosition;
    _futurePosition ??= currentLocation;
    double k = (_futurePosition! - currentLocation).abs() / 1600 + 1;
    final customSpeed = appdata.settings.getReaderSetting(
      context.reader.cid,
      context.reader.type.sourceKey,
      "readerScrollSpeed",
    );
    if (customSpeed is num) {
      k *= customSpeed;
    }
    _futurePosition = _futurePosition! + offset * k;
    var beforeOffset = (_futurePosition! - currentLocation).abs();
    _futurePosition = _futurePosition!.clamp(
      scrollController.position.minScrollExtent,
      scrollController.position.maxScrollExtent,
    );
    var afterOffset = (_futurePosition! - currentLocation).abs();
    if (_futurePosition == old) return;
    var target = _futurePosition!;
    var duration = const Duration(milliseconds: 160);
    if (afterOffset < beforeOffset) {
      duration = duration * (afterOffset / beforeOffset);
      if (duration < Duration(milliseconds: 10)) {
        duration = Duration(milliseconds: 10);
      }
    }
    scrollController
        .animateTo(_futurePosition!, duration: duration, curve: Curves.linear)
        .then((_) {
          var current = scrollController.position.pixels;
          if (current == target && current == _futurePosition) {
            _futurePosition = null;
          }
        });
  }

  void onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      if (!_isMouseScrolling) {
        setState(() {
          _isMouseScrolling = true;
        });
      }
      if (isCTRLPressed) {
        return;
      }
      smoothTo(event.scrollDelta.dy);
    }
  }

  void cacheImages(int current) {
    for (int i = current + 1; i <= current + preCacheCount; i++) {
      if (i <= reader.maxPage && !cached[i]) {
        _preDownloadImage(i, context);
        cached[i] = true;
      }
    }
  }

  void onScroll() {
    if (prepareToPrevChapter) {
      jumpToNextChapter = false;
      jumpToPrevChapter =
          scrollController.offset <
          scrollController.position.minScrollExtent - _kChangeChapterOffset;
    } else if (prepareToNextChapter) {
      jumpToNextChapter =
          scrollController.offset >
          scrollController.position.maxScrollExtent + _kChangeChapterOffset;
      jumpToPrevChapter = false;
    }
  }

  bool onScaleUpdate([double? scale]) {
    if (prepareToNextChapter || prepareToPrevChapter) {
      setState(() {
        prepareToPrevChapter = false;
        prepareToNextChapter = false;
      });
      context.readerScaffold.setFloatingButton(0);
    }
    var isZoomedIn = (scale ?? photoViewController.scale) != 1.0;
    if (isZoomedIn != this.isZoomedIn) {
      setState(() {
        this.isZoomedIn = isZoomedIn;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    Widget widget = ScrollablePositionedList.builder(
      initialScrollIndex: reader.page,
      itemScrollController: itemScrollController,
      itemPositionsListener: itemPositionsListener,
      scrollControllerCallback: (scrollController) {
        if (_scrollController != null) {
          _scrollController!.removeListener(onScroll);
        }
        _scrollController = scrollController;
        _scrollController!.addListener(onScroll);
      },
      itemCount: _mergeEnabled ? _mergedTotalImages + 2 : reader.maxPage + 2,
      addSemanticIndexes: false,
      scrollDirection: reader.mode == ReaderMode.continuousTopToBottom
          ? Axis.vertical
          : Axis.horizontal,
      reverse: reader.mode == ReaderMode.continuousRightToLeft,
      physics: isCTRLPressed || _isMouseScrolling || disableScroll
          ? const NeverScrollableScrollPhysics()
          : isZoomedIn
          ? const ClampingScrollPhysics()
          : const BouncingScrollPhysics(),
      itemBuilder: (context, index) {
        if (_mergeEnabled) {
          if (index == 0) return const SizedBox();
          if (index == _mergedTotalImages + 1) return _buildMergedFooter();
          final loc = _segmentAtImageIndex(index - 1);
          if (loc == null) return const SizedBox();
          final segment = loc.$1;
          final pageIndex = loc.$2;
          double? width, height;
          if (reader.mode == ReaderMode.continuousLeftToRight ||
              reader.mode == ReaderMode.continuousRightToLeft) {
            height = double.infinity;
          } else {
            width = double.infinity;
          }
          final image = _createImageProviderFromKey(
            segment.images[pageIndex],
            context,
            pageIndex + 1,
            eid: segment.eid,
            pageForProcessing: pageIndex + 1,
            onLoadFailed: () => _onSegmentLoadFailed(segment),
          );
          return _buildComicImage(image, width: width, height: height);
        }
        if (index == 0 || index == reader.maxPage + 1) {
          return const SizedBox();
        }
        double? width, height;
        if (reader.mode == ReaderMode.continuousLeftToRight ||
            reader.mode == ReaderMode.continuousRightToLeft) {
          height = double.infinity;
        } else {
          width = double.infinity;
        }
        ImageProvider image = _createImageProvider(index, context);
        return _buildComicImage(image, width: width, height: height);
      },
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        scrollbars: false,
        dragDevices: _kTouchLikeDeviceTypes,
      ),
    );

    widget = Stack(
      children: [
        Positioned.fill(child: buildBackground(context)),
        Positioned.fill(child: widget),
      ],
    );

    widget = Listener(
      onPointerDown: (event) {
        fingers++;
        if (fingers > 1 && !disableScroll) {
          setState(() {
            disableScroll = true;
          });
        }
        _futurePosition = null;
        _pendingScrollChapter = null;
        if (_isMouseScrolling) {
          setState(() {
            _isMouseScrolling = false;
          });
        }
      },
      onPointerUp: (event) {
        fingers--;
        if (fingers <= 1 && disableScroll) {
          setState(() {
            disableScroll = false;
          });
        }
        if (fingers == 0) {
          if (jumpToPrevChapter) {
            context.readerScaffold.setFloatingButton(0);
            reader.toPrevChapter(toLastPage: true);
          } else if (jumpToNextChapter) {
            context.readerScaffold.setFloatingButton(0);
            reader.toNextChapter();
          }
        }
      },
      onPointerCancel: (event) {
        fingers--;
        if (fingers <= 1 && disableScroll) {
          setState(() {
            disableScroll = false;
          });
        }
      },
      onPointerPanZoomUpdate: (event) {
        if (event.scale == 1.0) {
          smoothTo(0 - event.panDelta.dy);
        }
      },
      onPointerMove: (event) {
        Offset value = event.delta;
        if (photoViewController.scale == 1 || fingers != 1) {
          return;
        }
        Offset offset;
        var sp = scrollController.position;
        if (sp.pixels <= sp.minScrollExtent ||
            sp.pixels >= sp.maxScrollExtent) {
          offset = Offset(value.dx, value.dy);
        } else {
          if (reader.mode == ReaderMode.continuousTopToBottom) {
            offset = Offset(value.dx, 0);
          } else {
            offset = Offset(0, value.dy);
          }
        }
        if (isLongPressing) {
          offset += value;
        }
        photoViewController.updateMultiple(
          position: photoViewController.position + offset,
        );
      },
      onPointerSignal: onPointerSignal,
      child: widget,
    );

    widget = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification) {
          delayedSetIsScrolling(true);
        } else if (notification is ScrollEndNotification) {
          delayedSetIsScrolling(false);
        }

        var scale = photoViewController.scale ?? 1.0;

        if (notification is ScrollUpdateNotification &&
            (scale - 1).abs() < 0.05) {
          if (!scrollController.hasClients) return false;
          final position = scrollController.position;
          final atMin = position.pixels <= position.minScrollExtent;
          final atMax = position.pixels >= position.maxScrollExtent;
          final firstChapter = _mergeEnabled
              ? (_segments?.first.chapter ?? reader.chapter)
              : reader.chapter;
          if (atMin && !reader.isFirstChapterOfGroupAt(firstChapter)) {
            if (!prepareToPrevChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              context.readerScaffold.setFloatingButton(-1);
              setState(() {
                prepareToPrevChapter = true;
              });
            }
          } else if (!_mergeEnabled && atMax && !reader.isLastChapterOfGroup) {
            if (!prepareToNextChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              context.readerScaffold.setFloatingButton(1);
              setState(() {
                prepareToNextChapter = true;
              });
            }
          } else {
            context.readerScaffold.setFloatingButton(0);
            if (prepareToPrevChapter || prepareToNextChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              setState(() {
                prepareToPrevChapter = false;
                prepareToNextChapter = false;
              });
            }
            if (_mergeEnabled && atMax) {
              _maybeLoadNextChapter(force: true);
            }
          }
        }

        return true;
      },
      child: widget,
    );
    var width = reader.size.width;
    var height = reader.size.height;
    if (appdata.settings['limitImageWidth'] &&
        width / height > 0.7 &&
        reader.mode == ReaderMode.continuousTopToBottom) {
      width = height * 0.7;
    }

    return PhotoView.customChild(
      backgroundDecoration: BoxDecoration(color: context.colorScheme.surface),
      childSize: Size(width, height),
      minScale: 1.0,
      maxScale: 2.5,
      strictScale: true,
      controller: photoViewController,
      onScaleUpdate: onScaleUpdate,
      child: SizedBox(width: width, height: height, child: widget),
    );
  }

  Widget buildBackground(BuildContext context) {
    return Column(
      children: [
        SizedBox(height: context.padding.top + 16),
        if (prepareToPrevChapter)
          _SwipeChangeChapterProgress(
            controller: scrollController,
            isPrev: true,
          ),
        const Spacer(),
        if (prepareToNextChapter)
          _SwipeChangeChapterProgress(
            controller: scrollController,
            isPrev: false,
          ),
        SizedBox(height: 36),
      ],
    );
  }

  int _targetItemIndex(int page) {
    if (!_mergeEnabled) return page;
    return _mergedItemIndexForPage(reader.chapter, page);
  }

  @override
  Future<void> animateToPage(int page) {
    return itemScrollController.scrollTo(
      index: _targetItemIndex(page),
      duration: const Duration(milliseconds: 200),
      curve: Curves.ease,
    );
  }

  int _mergedImageOffsetBeforeSegment(int segmentIndex) {
    var offset = 0;
    for (var i = 0; i < segmentIndex; i++) {
      offset += _segments![i].images.length;
    }
    return offset;
  }

  void _scrollToMergedIndex(int itemIndex) {
    _futurePosition = null;
    if (reader.enablePageAnimation(reader.cid, reader.type)) {
      itemScrollController.scrollTo(
        index: itemIndex,
        duration: const Duration(milliseconds: 200),
        curve: Curves.ease,
      );
    } else {
      itemScrollController.jumpTo(index: itemIndex);
    }
  }

  bool _scrollToMergedChapter(int chapter, {required bool toLastPage}) {
    final segments = _segments;
    if (segments == null) return false;
    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      if (segment.chapter != chapter || segment.images.isEmpty) {
        continue;
      }
      final pageIndex = toLastPage ? segment.images.length - 1 : 0;
      final itemIndex = 1 + _mergedImageOffsetBeforeSegment(i) + pageIndex;
      _scrollToMergedIndex(itemIndex);
      return true;
    }
    return false;
  }

  @override
  bool toAdjacentChapter({required bool next, bool toLastPage = false}) {
    if (!_mergeEnabled || !mounted) return false;
    final segments = _segments;
    if (segments == null || segments.isEmpty) return false;
    final currentIndex = segments.indexWhere(
      (segment) => segment.chapter == reader.chapter,
    );
    if (currentIndex < 0) return false;

    if (!next) {
      for (var i = currentIndex - 1; i >= 0; i--) {
        final segment = segments[i];
        if (segment.images.isEmpty) continue;
        _pendingScrollChapter = null;
        final pageIndex = toLastPage ? segment.images.length - 1 : 0;
        _scrollToMergedIndex(
          1 + _mergedImageOffsetBeforeSegment(i) + pageIndex,
        );
        return true;
      }
      return false;
    }

    for (var i = currentIndex + 1; i < segments.length; i++) {
      final segment = segments[i];
      if (segment.images.isEmpty) continue;
      _scrollToMergedIndex(1 + _mergedImageOffsetBeforeSegment(i));
      return true;
    }

    final lastChapter = segments.last.chapter;
    if (lastChapter >= reader.maxChapter ||
        reader.isLastChapterOfGroupAt(lastChapter)) {
      return false;
    }
    _pendingScrollChapter = lastChapter + 1;
    _pendingScrollToLastPage = false;
    if (_nextChapterError != null) {
      _retryLoadNextChapter();
    } else if (!_loadingNextChapter) {
      unawaited(_loadNextChapter());
    }
    return true;
  }

  @override
  void handleDoubleTap(Offset location) {
    if (appdata.settings['quickCollectImage'] == 'DoubleTap') {
      context.readerScaffold.addImageFavorite();
      return;
    }
    double target;
    if (photoViewController.scale !=
        photoViewController.getInitialScale?.call()) {
      target = photoViewController.getInitialScale!.call()!;
    } else {
      target = photoViewController.getInitialScale!.call()! * 1.75;
    }
    var size = MediaQuery.of(context).size;
    photoViewController.animateScale?.call(
      target,
      Offset(size.width / 2 - location.dx, size.height / 2 - location.dy),
    );
    onScaleUpdate(target);
  }

  @override
  void handleLongPressDown(Offset location) {
    if (!appdata.settings['enableLongPressToZoom'] || delayedIsScrolling) {
      return;
    }
    double target = photoViewController.getInitialScale!.call()! * 1.75;
    var size = reader.size;
    Offset zoomPosition;
    if (appdata.settings['longPressZoomPosition'] != 'center') {
      zoomPosition = Offset(
        size.width / 2 - location.dx,
        size.height / 2 - location.dy,
      );
    } else {
      zoomPosition = Offset(0, 0);
    }
    photoViewController.animateScale?.call(target, zoomPosition);
    onScaleUpdate(target);
    isLongPressing = true;
  }

  @override
  void handleLongPressUp(Offset location) {
    if (!appdata.settings['enableLongPressToZoom']) {
      return;
    }
    double target = photoViewController.getInitialScale!.call()!;
    photoViewController.animateScale?.call(target);
    onScaleUpdate(target);
    isLongPressing = false;
  }

  @override
  void toPage(int page) {
    itemScrollController.jumpTo(index: _targetItemIndex(page));
    _futurePosition = null;
  }

  @override
  void handleKeyEvent(KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.controlLeft ||
        event.logicalKey == LogicalKeyboardKey.controlRight) {
      setState(() {
        if (event is KeyDownEvent) {
          isCTRLPressed = true;
        } else if (event is KeyUpEvent) {
          isCTRLPressed = false;
        }
      });
    }
    if (event is KeyUpEvent) {
      return;
    }
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.space) {
      smoothTo(context.height * 0.8);
      return;
    }
    bool? forward;
    if (reader.mode == ReaderMode.continuousLeftToRight &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousRightToLeft &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousTopToBottom &&
        event.logicalKey == LogicalKeyboardKey.arrowDown) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousTopToBottom &&
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      forward = false;
    } else if (reader.mode == ReaderMode.continuousLeftToRight &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = false;
    } else if (reader.mode == ReaderMode.continuousRightToLeft &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = false;
    }
    if (forward == true) {
      scrollController.animateTo(
        scrollController.offset + context.height * 0.25,
        duration: const Duration(milliseconds: 200),
        curve: Curves.ease,
      );
    } else if (forward == false) {
      scrollController.animateTo(
        scrollController.offset - context.height * 0.25,
        duration: const Duration(milliseconds: 200),
        curve: Curves.ease,
      );
    }
  }

  @override
  bool handleOnTap(Offset location) {
    if (delayedIsScrolling) {
      return true;
    }
    return false;
  }

  _ComicImageState? _imageStateAtOffset(Offset offset) {
    for (var imageState in imageStates) {
      final state = imageState as _ComicImageState;
      if (state.containsPoint(offset)) {
        return state;
      }
    }
    return null;
  }

  @override
  Future<Uint8List?> getImageByOffset(Offset offset) async {
    final state = _imageStateAtOffset(offset);
    if (state == null) return null;
    final provider = state.widget.image as ReaderImageProvider;
    final imageKey = provider.imageKey;
    if (imageKey.startsWith("file://")) {
      return await File(imageKey.substring(7)).readAsBytes();
    } else {
      return (await CacheManager().findCache(
        "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${provider.eid}",
      ))!.readAsBytes();
    }
  }

  @override
  String? getImageKeyByOffset(Offset offset) {
    return (_imageStateAtOffset(offset)?.widget.image as ReaderImageProvider?)
        ?.imageKey;
  }
}

ImageProvider _createImageProviderFromKey(
  String imageKey,
  BuildContext context,
  int page, {
  String? eid,
  int? pageForProcessing,
  void Function()? onLoadFailed,
}) {
  var reader = context.reader;
  void Function()? failureCallback = onLoadFailed;
  if (failureCallback == null) {
    // Find the _ReaderImagesState ancestor to get the callback
    _ReaderImagesState? imagesState;
    context.visitAncestorElements((element) {
      if (element.findAncestorStateOfType<_ReaderImagesState>() != null) {
        imagesState = element.findAncestorStateOfType<_ReaderImagesState>();
        return false;
      }
      return true;
    });
    failureCallback = imagesState?._onPagesCacheInvalid;
  }
  return ReaderImageProvider(
    imageKey,
    reader.type.comicSource?.key,
    reader.cid,
    eid ?? reader.eid,
    pageForProcessing ?? reader.page,
    enableResize: reader.mode.isContinuous,
    onLoadFailed: failureCallback,
  );
}

ImageProvider _createImageProvider(int page, BuildContext context) {
  var reader = context.reader;
  var imageKey = reader.images![page - 1];
  return _createImageProviderFromKey(imageKey, context, page);
}

/// [_precacheImage] is used to precache the image for the given page.
/// The image is cached using the flutter's [precacheImage] method.
/// The image will be downloaded and decoded into memory.
void _precacheImage(int page, BuildContext context) {
  final images = context.reader.images;
  if (images == null || page <= 0 || page > images.length) {
    return;
  }
  precacheImage(_createImageProvider(page, context), context);
}

/// [_preDownloadImage] is used to download the image for the given page.
/// The image is downloaded using the [CacheManager] and saved to the local storage.
void _preDownloadImage(int page, BuildContext context) {
  final images = context.reader.images;
  if (images == null || page <= 0 || page > images.length) {
    return;
  }
  _preDownloadImageKey(images[page - 1], context.reader.eid, context);
}

void _preDownloadImageKey(String imageKey, String eid, BuildContext context) {
  if (imageKey.startsWith("file://")) {
    return;
  }
  var reader = context.reader;
  ImageDownloader.loadComicImage(
    imageKey,
    reader.type.comicSource?.key,
    reader.cid,
    eid,
  );
}
