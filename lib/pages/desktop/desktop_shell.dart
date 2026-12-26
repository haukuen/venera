import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/app_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/desktop/downloads_page.dart';
import 'package:venera/pages/desktop/explore_page.dart';
import 'package:venera/pages/desktop/library_page.dart';
import 'package:venera/pages/desktop/sources_page.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';
import 'package:window_manager/window_manager.dart';

/// The desktop app shell: a slim title bar with pill tabs, a persistent
/// search box, sync status and the settings gear, above a nested navigator
/// that hosts the four main pages and every page pushed from them.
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
  const _DesktopTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

class DesktopShellState extends State<DesktopShell> {
  static const _kTitleBarHeight = 48.0;

  final navigatorKey = GlobalKey<NavigatorState>();

  late int _currentTab;

  /// Comic-source updates available; shown as a badge on the sources tab.
  int _sourceUpdates = 0;

  final searchController = TextEditingController();
  final searchFocusNode = FocusNode();

  WindowFrameController? _frame;

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab;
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
    // The nested navigator is shared by every tab, so a pushed page would
    // otherwise stay on top of the newly selected tab until popped.
    navigatorKey.currentState?.popUntil((route) => route.isFirst);
    if (index == _currentTab) return;
    setState(() => _currentTab = index);
    appdata.implicitData['desktopTab'] = index;
    appdata.writeImplicitData();
  }

  void focusSearch() {
    searchFocusNode.requestFocus();
  }

  void _submitSearch(String text) {
    final keyword = text.trim();
    searchFocusNode.unfocus();
    navigatorKey.currentState?.push(
      AppPageRoute(
        builder: (context) => keyword.isEmpty
            ? const SearchPage()
            : SearchPage(initialText: keyword),
      ),
    );
  }

  /// Opens the search landing page (sources, options, history) without
  /// running a query.
  void openSearchPage() {
    _submitSearch('');
  }

  void openSettings() {
    showPopUpWidget(
      App.rootContext,
      const SettingsPage(initialPage: 3),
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
    final tabs = [
      _DesktopTab('Library'.tl, Icons.menu_book_outlined),
      _DesktopTab('Explore'.tl, Icons.travel_explore_outlined),
      _DesktopTab('Downloads'.tl, Icons.download_outlined),
      _DesktopTab('Comic Source'.tl, Icons.extension_outlined),
    ];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            focusSearch,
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
              child: HeroControllerScope(
                controller: MaterialApp.createMaterialHeroController(),
                child: Navigator(
                  key: navigatorKey,
                  onGenerateRoute: (settings) => AppPageRoute(
                    preventRebuild: false,
                    builder: (context) => _DesktopMainView(shell: this),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTitleBar(BuildContext context, List<_DesktopTab> tabs) {
    final colorScheme = context.colorScheme;
    return Material(
      color: colorScheme.surface,
      child: SizedBox(
        height: _kTitleBarHeight + MediaQuery.of(context).padding.top,
        child: Padding(
          padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
          child: Row(
            children: [
              // Brand + drag area. The window controls sit to the right of
              // this bar and need empty draggable space to be reachable.
              DragToMoveArea(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(width: 12),
                    Image.asset('assets/app_icon.png', width: 22, height: 22),
                    const SizedBox(width: 8),
                    Text(
                      'Venera',
                      style: context.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                ),
              ),
              _buildTabs(context, tabs),
              const Spacer(),
              _buildSearchBox(context),
              const SizedBox(width: 12),
              _buildSyncChip(context),
              const SizedBox(width: 4),
              Tooltip(
                message: 'Settings'.tl,
                child: IconButton(
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: openSettings,
                ),
              ),
              const SizedBox(width: 8),
              // Same buttons the stock frame drew. Absent in the test VM,
              // where no WindowFrame exists to take the close flow from.
              if (_frame != null) WindowButtons(onClose: _frame!.requestClose),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabs(BuildContext context, List<_DesktopTab> tabs) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < tabs.length; i++) ...[
          // Downloads sit visually apart from the two browsing tabs.
          if (i == 2) const SizedBox(width: 24),
          _PillTab(
            label: tabs[i].label,
            icon: tabs[i].icon,
            selected: i == _currentTab,
            badge: i == 3 && _sourceUpdates > 0 ? _sourceUpdates : null,
            onTap: () => setTab(i),
          ),
        ],
      ],
    );
  }

  Widget _buildSearchBox(BuildContext context) {
    final colorScheme = context.colorScheme;
    return SizedBox(
      width: 280,
      height: 34,
      child: TextField(
        controller: searchController,
        focusNode: searchFocusNode,
        onSubmitted: _submitSearch,
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: '${'Search'.tl}...',
          prefixIcon: Tooltip(
            message: 'Search'.tl,
            child: IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 34),
              icon: const Icon(Icons.search, size: 18),
              onPressed: () => _submitSearch(searchController.text),
            ),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 36,
            minHeight: 34,
          ),
          suffixIcon: Tooltip(
            message: 'Ctrl+K',
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(
                Icons.keyboard_command_key,
                size: 14,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 28,
            minHeight: 34,
          ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.full),
            borderSide: BorderSide.none,
          ),
          filled: true,
          fillColor: colorScheme.surfaceContainerHighest,
        ),
      ),
    );
  }

  Widget _buildSyncChip(BuildContext context) {
    final status = DataSync().statusSnapshot;
    if (!status.shouldShow) return const SizedBox.shrink();
    return _SyncChip(status: status);
  }
}

class _PillTab extends StatelessWidget {
  const _PillTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: selected ? colorScheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.full),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.full),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: context.textTheme.labelLarge?.copyWith(
                    color: selected ? colorScheme.onSecondaryContainer : null,
                    fontWeight: selected ? FontWeight.w600 : null,
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 6),
                  _Badge(count: badge!),
                ],
              ],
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
  const _SyncChip({required this.status});

  final DataSyncStatusSnapshot status;

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    final colorScheme = context.colorScheme;
    final error = status.lastError != null;
    final syncing = status.isSyncing;
    return Tooltip(
      message: '${status.title.tl}: ${status.formattedLastSyncTime}',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.full),
        onTap: () {
          final box = context.findRenderObject() as RenderBox;
          showMenuX(App.rootContext, box.localToGlobal(Offset.zero), [
            MenuEntry(
              icon: Icons.cloud_upload_outlined,
              text: 'Upload'.tl,
              onClick: () => DataSync().uploadDataManually(),
            ),
            MenuEntry(
              icon: Icons.cloud_download_outlined,
              text: 'Download'.tl,
              onClick: () => DataSync().downloadDataManually(),
            ),
            if (status.lastError != null)
              MenuEntry(
                icon: Icons.error_outline,
                text: 'Error'.tl,
                onClick: () => showDialogMessage(
                  App.rootContext,
                  'Error'.tl,
                  status.lastError!,
                ),
              ),
          ]);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: syncing || error
                ? colorScheme.errorContainer
                : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (syncing)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  error ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
                  size: 16,
                ),
              const SizedBox(width: 6),
              Text(
                error
                    ? 'Error'.tl
                    : syncing
                    ? 'Syncing'.tl
                    : 'Synced'.tl,
                style: context.textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopMainView extends StatefulWidget {
  const _DesktopMainView({required this.shell});

  final DesktopShellState shell;

  @override
  State<_DesktopMainView> createState() => _DesktopMainViewState();
}

class _DesktopMainViewState extends State<_DesktopMainView> {
  /// Tab pages are built lazily and kept mounted after their first visit, so
  /// switching tabs only changes which one is visible instead of tearing down
  /// and reloading the page (grid data, scroll offsets, selection).
  final List<Widget?> _pages = List<Widget?>.filled(4, null);

  Widget _pageFor(int index) {
    return _pages[index] ??= switch (index) {
      0 => const LibraryPage(),
      1 => const DesktopExplorePage(),
      2 => const DesktopDownloadsPage(),
      _ => const DesktopSourcesPage(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final currentTab = shell.currentTab.clamp(0, _pages.length - 1);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (shell.navigatorKey.currentState?.canPop() ?? false) {
          shell.navigatorKey.currentState?.pop();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < _pages.length; i++)
            Offstage(
              offstage: i != currentTab,
              child: TickerMode(
                enabled: i == currentTab,
                child: i == currentTab
                    ? _pageFor(i)
                    : _pages[i] ?? const SizedBox.shrink(),
              ),
            ),
        ],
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
