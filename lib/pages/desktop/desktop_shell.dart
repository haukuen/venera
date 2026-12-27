import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/app_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/aggregated_search_page.dart';
import 'package:venera/pages/desktop/downloads_page.dart';
import 'package:venera/pages/desktop/explore_page.dart';
import 'package:venera/pages/desktop/library_page.dart';
import 'package:venera/pages/desktop/sources_page.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/pages/search_result_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';
import 'package:window_manager/window_manager.dart';

/// The desktop app shell: a slim title bar with pill tabs, a persistent
/// search box, sync status and the settings gear, above one nested navigator
/// per tab that hosts the tab's page and every page pushed from it.
///
/// Replaces [NaviPane] where [isSupported]; every other platform keeps the
/// adaptive [NaviPane] (bottom bar / side rail).
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key, this.initialTab = 0});

  final int initialTab;

  /// Index of the tab to select on launch, resolved from the legacy
  /// `initialPage` setting: Home/Favorites map to the library, Explore and
  /// Categories to the source browser.
  static int tabFromInitialPage(Object? value) {
    final legacy = int.tryParse(value?.toString() ?? '') ?? 0;
    return switch (legacy) {
      2 || 3 => 1,
      _ => 0,
    };
  }

  /// Whether this platform should use the shell at all. Only Windows is
  /// enabled: macOS's traffic lights live inside the stock window frame the
  /// shell has to hide, and Linux wraps it in a VirtualWindowFrame — neither
  /// can be verified here, so they keep the adaptive NaviPane for now.
  static bool get isSupported => App.isWindows;

  @override
  State<DesktopShell> createState() => DesktopShellState();
}

class _DesktopTab {
  const _DesktopTab(this.label);

  final String label;
}

class DesktopShellState extends State<DesktopShell> {
  static const _kTitleBarHeight = 56.0;

  static const _tabCount = 4;

  /// Below this width the persistent search box collapses into an icon that
  /// opens the search landing page.
  static const _kCompactSearchWidth = 760.0;

  /// One navigator per tab so each tab keeps its own pushed page stack.
  final _tabNavigators = List.generate(
    _tabCount,
    (_) => GlobalKey<NavigatorState>(),
  );

  /// Top search route per tab, used to replace instead of stacking searches.
  final _searchRoutes = List<Route<dynamic>?>.filled(_tabCount, null);

  /// Tabs whose navigator has been created. Building all four navigators up
  /// front would mount every tab page on launch.
  final _visitedTabs = <int>{};

  late int _currentTab;

  /// Comic-source updates available; shown as a badge on the sources tab.
  int _sourceUpdates = 0;

  final searchController = TextEditingController();
  final searchFocusNode = FocusNode();

  WindowFrameController? _frame;

  /// Navigator of the active tab. Pages push through [App.mainNavigatorKey],
  /// which follows the active tab.
  GlobalKey<NavigatorState> get navigatorKey =>
      _tabNavigators[currentTab.clamp(0, _tabCount - 1)];

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab.clamp(0, _tabCount - 1);
    _visitedTabs.add(_currentTab);
    App.mainNavigatorKey = navigatorKey;
    _countSourceUpdates();
    ComicSourceManager().addListener(_onSourcesChanged);
    // The shell draws its own title bar (brand, tabs, search, window
    // buttons) in one strip. Hide the stock frame so the two do not stack;
    // must wait a frame for the InheritedWidget to be reachable. Without a
    // frame (the test VM, which has no WindowFrame) the bar still renders,
    // just without the window buttons.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _frame = WindowFrame.maybeOf(context);
        _frame?.setWindowFrame(false);
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void dispose() {
    ComicSourceManager().removeListener(_onSourcesChanged);
    // Put the stock frame back in case something else hosts the main view.
    _frame?.setWindowFrame(true);
    if (App.mainNavigatorKey == navigatorKey) {
      App.mainNavigatorKey = null;
    }
    searchController.dispose();
    searchFocusNode.dispose();
    super.dispose();
  }

  void _onSourcesChanged() {
    if (mounted) {
      setState(_countSourceUpdates);
    }
  }

  void _countSourceUpdates() {
    var c = 0;
    for (var entry in ComicSourceManager().availableUpdates.entries) {
      var source = ComicSource.find(entry.key);
      if (source != null && compareSemVer(entry.value, source.version)) {
        c++;
      }
    }
    _sourceUpdates = c;
  }

  int get currentTab => _currentTab;

  void setTab(int index) {
    index = index.clamp(0, _tabCount - 1);
    if (index == _currentTab) {
      // Re-tapping the active tab returns that tab to its root page.
      navigatorKey.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      _currentTab = index;
      _visitedTabs.add(index);
    });
    App.mainNavigatorKey = navigatorKey;
    appdata.implicitData['desktopTab'] = index;
    appdata.writeImplicitData();
  }

  bool _isEditingText() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _handleSearchShortcut() {
    // Leave Ctrl+F to text fields that are already being edited.
    if (FocusManager.instance.primaryFocus != searchFocusNode &&
        _isEditingText()) {
      return;
    }
    focusSearch();
  }

  void focusSearch() {
    if (!mounted) return;
    if (MediaQuery.sizeOf(context).width < _kCompactSearchWidth) {
      openSearchPage();
      return;
    }
    searchFocusNode.requestFocus();
    searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: searchController.text.length,
    );
  }

  KeyEventResult _onSearchKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (searchController.text.isNotEmpty) {
        searchController.clear();
      } else {
        searchFocusNode.unfocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onSearchSubmitted(String text) {
    // Ignore Enter while an IME composition is still uncommitted.
    if (searchController.value.composing.isValid) return;
    _submitSearch(text);
  }

  void _submitSearch(String text) {
    final keyword = text.trim();
    searchFocusNode.unfocus();
    _pushSearchRoute(
      keyword.isEmpty ? const SearchPage() : _searchPageFor(keyword),
    );
  }

  /// Resolves the top search box straight to the right search page for the
  /// configured default target, mirroring [SearchPage]'s source selection.
  Widget _searchPageFor(String keyword) {
    final all = ComicSource.all()
        .where((e) => e.searchPageData != null)
        .map((e) => e.key)
        .toSet();
    final configured = appdata.settings['searchSources'];
    final sources = configured is List
        ? configured.whereType<String>().where(all.contains).toList()
        : all.toList();
    if (sources.isEmpty) return const SearchPage();
    final target = appdata.settings['defaultSearchTarget'];
    if (target == '_aggregated_') {
      return AggregatedSearchPage(keyword: keyword);
    }
    final sourceKey = target is String && sources.contains(target)
        ? target
        : sources.first;
    return SearchResultPage(
      text: keyword,
      sourceKey: sourceKey,
      options: const [],
    );
  }

  /// Pushes a search route on the active tab, replacing the previous search
  /// route if it is still the top page instead of stacking duplicates.
  void _pushSearchRoute(Widget page) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    final tab = _currentTab;
    final existing = _searchRoutes[tab];
    final route = AppPageRoute(builder: (context) => page);
    _searchRoutes[tab] = route;
    final future = existing != null && existing.isCurrent
        ? nav.pushReplacement(route)
        : nav.push(route);
    future.whenComplete(() {
      if (identical(_searchRoutes[tab], route)) {
        _searchRoutes[tab] = null;
      }
    });
  }

  /// Opens the search landing page (sources, options, history) without
  /// running a query.
  void openSearchPage() {
    _submitSearch('');
  }

  void openSettings() {
    showPopUpWidget(
      App.rootContext,
      const SettingsPage(),
      width: 960,
      maxHeightFactor: 0.85,
    );
  }

  void toggleFullScreen() {
    windowManager.isFullScreen().then((value) {
      windowManager.setFullScreen(!value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tabs = const [
      _DesktopTab('Library'),
      _DesktopTab('Explore'),
      _DesktopTab('Downloads'),
      _DesktopTab('Comic Source'),
    ];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _handleSearchShortcut,
        const SingleActivator(LogicalKeyboardKey.comma, control: true):
            openSettings,
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            setTab(0),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            setTab(1),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            setTab(2),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            setTab(3),
        const SingleActivator(LogicalKeyboardKey.f11): toggleFullScreen,
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            // The sync chip reflects DataSync's live state.
            ListenableBuilder(
              listenable: DataSync(),
              builder: (context, _) => _buildTitleBar(context, tabs),
            ),
            Expanded(
              // IndexedStack keeps every visited tab laid out and only paints
              // the selected one, so switching tabs does not trigger a full
              // layout/paint of the incoming page on the click frame.
              child: IndexedStack(
                index: _currentTab,
                sizing: StackFit.expand,
                children: [
                  for (var i = 0; i < _tabCount; i++)
                    if (_visitedTabs.contains(i))
                      TickerMode(
                        enabled: i == _currentTab,
                        child: ExcludeFocus(
                          excluding: i != _currentTab,
                          child: RepaintBoundary(
                            child: HeroControllerScope(
                              controller:
                                  MaterialApp.createMaterialHeroController(),
                              child: Navigator(
                                key: _tabNavigators[i],
                                onGenerateRoute: (settings) => AppPageRoute(
                                  preventRebuild: false,
                                  builder: (context) => _buildTabPage(i),
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabPage(int index) {
    return switch (index) {
      0 => const LibraryPage(),
      1 => const DesktopExplorePage(),
      2 => const DesktopDownloadsPage(),
      _ => const DesktopSourcesPage(),
    };
  }

  Widget _buildTitleBar(BuildContext context, List<_DesktopTab> tabs) {
    final colorScheme = context.colorScheme;
    final topPadding = MediaQuery.paddingOf(context).top;
    return Material(
      color: colorScheme.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final showBrandText = width >= 960;
          final compactSearch = width < _kCompactSearchWidth;
          final fullSync = width >= 1100;
          final searchWidth = width >= 1100 ? 280.0 : 200.0;
          return Container(
            height: _kTitleBarHeight + topPadding,
            padding: EdgeInsets.only(top: topPadding),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: Stack(
              children: [
                // The whole strip drags the window; interactive controls in
                // the Row above take precedence when hit.
                const Positioned.fill(
                  child: DragToMoveArea(child: SizedBox.expand()),
                ),
                Row(
                  children: [
                    _buildBrand(context, showText: showBrandText),
                    Expanded(child: _buildTabs(context, tabs)),
                    if (compactSearch) ...[
                      _buildTopBarButton(
                        context,
                        icon: Icons.search,
                        tooltip: 'Search'.tl,
                        onTap: openSearchPage,
                      ),
                      const SizedBox(width: 4),
                      _buildSyncChip(context, compact: true),
                    ] else ...[
                      _buildSearchBox(context, searchWidth),
                      const SizedBox(width: 8),
                      _buildSyncChip(context, compact: !fullSync),
                    ],
                    const SizedBox(width: 4),
                    _buildTopBarButton(
                      context,
                      icon: Icons.settings_outlined,
                      tooltip: '${'Settings'.tl} (Ctrl+,)',
                      onTap: openSettings,
                    ),
                    const SizedBox(width: 4),
                    // Same buttons the stock frame drew. Absent in the test
                    // VM, where no WindowFrame exists to take the close flow.
                    if (_frame != null)
                      WindowButtons(onClose: _frame!.requestClose),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBrand(BuildContext context, {required bool showText}) {
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: Image.asset('assets/app_icon.png', width: 26, height: 26),
            ),
            if (showText) ...[
              const SizedBox(width: 8),
              Text(
                'Venera',
                style: context.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTabs(BuildContext context, List<_DesktopTab> tabs) {
    final colorScheme = context.colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Container(
          padding: const EdgeInsets.all(AppSpace.xs),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < tabs.length; i++)
                _PillTab(
                  label: tabs[i].label.tl,
                  shortcut: 'Ctrl+${i + 1}',
                  selected: i == _currentTab,
                  badge: i == 3 && _sourceUpdates > 0 ? _sourceUpdates : null,
                  onTap: () => setTab(i),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBarButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final colorScheme = context.colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.control),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.control),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBox(BuildContext context, double width) {
    final colorScheme = context.colorScheme;
    final borderRadius = BorderRadius.circular(AppRadius.full);
    return SizedBox(
      width: width,
      height: 36,
      child: Focus(
        onKeyEvent: _onSearchKeyEvent,
        child: TextField(
          controller: searchController,
          focusNode: searchFocusNode,
          onSubmitted: _onSearchSubmitted,
          onTapOutside: (_) => searchFocusNode.unfocus(),
          textAlignVertical: TextAlignVertical.center,
          style: context.textTheme.bodyMedium,
          decoration: InputDecoration(
            hintText: '${'Search'.tl}...',
            prefixIcon: Tooltip(
              message: 'Search'.tl,
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                icon: const Icon(Icons.search, size: 18),
                onPressed: () => _submitSearch(searchController.text),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 36,
              minHeight: 36,
            ),
            suffixIcon: ListenableBuilder(
              listenable: searchController,
              builder: (context, _) {
                if (searchController.text.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Tooltip(
                  message: 'Clear'.tl,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 36,
                    ),
                    iconSize: 16,
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      searchController.clear();
                      searchFocusNode.requestFocus();
                    },
                  ),
                );
              },
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 0,
              minHeight: 36,
            ),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            border: OutlineInputBorder(
              borderRadius: borderRadius,
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: borderRadius,
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: borderRadius,
              borderSide: BorderSide(color: colorScheme.primary, width: 2),
            ),
            filled: true,
            fillColor: colorScheme.surfaceContainer,
          ),
        ),
      ),
    );
  }

  Widget _buildSyncChip(BuildContext context, {required bool compact}) {
    final status = DataSync().statusSnapshot;
    if (!status.shouldShow) return const SizedBox.shrink();
    return _SyncChip(status: status, compact: compact);
  }
}

class _PillTab extends StatefulWidget {
  const _PillTab({
    required this.label,
    required this.selected,
    required this.onTap,
    this.shortcut,
    this.badge,
  });

  final String label;
  final String? shortcut;
  final bool selected;
  final VoidCallback onTap;
  final int? badge;

  @override
  State<_PillTab> createState() => _PillTabState();
}

class _PillTabState extends State<_PillTab> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final pillRadius = BorderRadius.circular(AppRadius.full);
    final selected = widget.selected;
    return Semantics(
      button: true,
      selected: selected,
      child: Tooltip(
        message: widget.shortcut == null
            ? widget.label
            : '${widget.label} (${widget.shortcut})',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          child: AnimatedScale(
            scale: _pressed ? 0.96 : 1.0,
            duration: AppMotion.stateChange,
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: AppMotion.stateChange,
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                color: selected
                    ? colorScheme.surfaceContainerLowest
                    : Colors.transparent,
                borderRadius: pillRadius,
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.10),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: pillRadius,
                  hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
                  focusColor: colorScheme.primary.withValues(alpha: 0.14),
                  splashColor: colorScheme.primary.withValues(alpha: 0.12),
                  highlightColor: colorScheme.onSurface.withValues(alpha: 0.08),
                  onHighlightChanged: (value) {
                    if (_pressed != value) setState(() => _pressed = value);
                  },
                  onTap: widget.onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.label,
                          style: context.textTheme.labelLarge?.copyWith(
                            color: selected
                                ? colorScheme.onSurface
                                : colorScheme.onSurfaceVariant,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                        if (widget.badge != null) ...[
                          const SizedBox(width: 6),
                          _Badge(count: widget.badge!),
                        ],
                      ],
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

class _Badge extends StatelessWidget {
  const _Badge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: colorScheme.error,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(
        count.toString(),
        style: context.textTheme.labelSmall?.copyWith(
          color: colorScheme.onError,
        ),
      ),
    );
  }
}

class _SyncChip extends StatelessWidget {
  const _SyncChip({required this.status, this.compact = false});

  final DataSyncStatusSnapshot status;

  final bool compact;

  String get _label {
    if (status.lastError != null) return 'Sync failed'.tl;
    if (status.isSyncing) return 'Syncing'.tl;
    if (status.lastSyncTime == 0) return 'Not synced'.tl;
    return 'Synced'.tl;
  }

  Future<void> _runManualSync(
    BuildContext context,
    Future<Res<bool>> Function() action,
  ) async {
    final res = await action();
    if (!context.mounted) return;
    context.showMessage(
      message: res.error ? (res.errorMessage ?? 'Sync failed'.tl) : 'Synced'.tl,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final error = status.lastError != null;
    final syncing = status.isSyncing;
    final Color background;
    final Color foreground;
    if (error) {
      background = colorScheme.errorContainer;
      foreground = colorScheme.onErrorContainer;
    } else if (syncing) {
      background = colorScheme.secondaryContainer;
      foreground = colorScheme.onSecondaryContainer;
    } else {
      background = colorScheme.secondaryContainer.withValues(alpha: 0.55);
      foreground = colorScheme.onSecondaryContainer;
    }
    final timeText = status.lastSyncTime == 0
        ? 'Not synced'.tl
        : status.formattedLastSyncTime;
    return Tooltip(
      message: '${status.title.tl}: $timeText',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.full),
        onTap: () {
          final box = context.findRenderObject() as RenderBox;
          showMenuX(
            App.rootContext,
            box.localToGlobal(Offset(0, box.size.height + 4)),
            [
              if (syncing)
                MenuEntry(
                  icon: Icons.hourglass_top_outlined,
                  text: 'Syncing'.tl,
                  onClick: () {},
                )
              else ...[
                MenuEntry(
                  icon: Icons.cloud_upload_outlined,
                  text: 'Upload'.tl,
                  onClick: () =>
                      _runManualSync(context, DataSync().uploadDataManually),
                ),
                MenuEntry(
                  icon: Icons.cloud_download_outlined,
                  text: 'Download'.tl,
                  onClick: () =>
                      _runManualSync(context, DataSync().downloadDataManually),
                ),
              ],
              if (status.lastError != null)
                MenuEntry(
                  icon: Icons.error_outline,
                  text: 'Error'.tl,
                  onClick: () => showDialogMessage(
                    App.rootContext,
                    'Sync failed'.tl,
                    status.lastError!,
                  ),
                ),
            ],
          );
        },
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (syncing)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: foreground,
                  ),
                )
              else
                Icon(
                  error ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
                  size: 16,
                  color: foreground,
                ),
              if (!compact) ...[
                const SizedBox(width: 6),
                Text(
                  _label,
                  style: context.textTheme.labelMedium?.copyWith(
                    color: foreground,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Hosts the desktop shell on its own route. Kept separate so [MainPage]
/// can pick between this and [NaviPane] by platform.
class DesktopShellHost extends StatelessWidget {
  const DesktopShellHost({super.key});

  @override
  Widget build(BuildContext context) {
    final initialTab = DesktopShell.tabFromInitialPage(
      appdata.implicitData['desktopTab'] ?? appdata.settings['initialPage'],
    );
    return DesktopShell(initialTab: initialTab);
  }
}
