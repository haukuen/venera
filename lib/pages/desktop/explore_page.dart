import 'package:flutter/material.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_theme.dart';
import 'package:venera/pages/categories_page.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/utils/translations.dart';

/// Source-browser tab of the desktop shell: the configured explore pages and
/// the per-source category pages.
///
/// P0 shows the two existing pages behind a small switcher; the per-source
/// left tree (design §2.2) lands in P1.
class DesktopExplorePage extends StatefulWidget {
  const DesktopExplorePage({super.key});

  @override
  State<DesktopExplorePage> createState() => _DesktopExplorePageState();
}

class _DesktopExplorePageState extends State<DesktopExplorePage> {
  bool _showCategories = false;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.xl,
              AppSpace.lg20,
              AppSpace.xl,
              AppSpace.md,
            ),
            child: Row(
              children: [
                Text(
                  'Explore'.tl,
                  style: context.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(width: AppSpace.lg20),
                Container(
                  padding: const EdgeInsets.all(AppSpace.xs),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(AppRadius.full),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SegmentTab(
                        label: 'Explore'.tl,
                        selected: !_showCategories,
                        onTap: () => setState(() => _showCategories = false),
                      ),
                      _SegmentTab(
                        label: 'Categories'.tl,
                        selected: _showCategories,
                        onTap: () => setState(() => _showCategories = true),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            // Keep both alive so switching back does not refetch the lists.
            child: IndexedStack(
              index: _showCategories ? 1 : 0,
              children: const [
                ExplorePage(key: PageStorageKey('desktop_explore')),
                CategoriesPage(key: PageStorageKey('desktop_categories')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentTab extends StatelessWidget {
  const _SegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final radius = BorderRadius.circular(AppRadius.full);
    return AnimatedContainer(
      duration: AppMotion.stateChange,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: selected ? scheme.surfaceContainerLowest : Colors.transparent,
        borderRadius: radius,
        boxShadow: selected
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          hoverColor: scheme.onSurface.withValues(alpha: 0.06),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              label,
              style: context.textTheme.labelLarge?.copyWith(
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
