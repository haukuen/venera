import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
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
    return Column(
      children: [
        Material(
          color: context.colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                OptionChip(
                  text: 'Explore'.tl,
                  isSelected: !_showCategories,
                  onTap: () => setState(() => _showCategories = false),
                ),
                const SizedBox(width: 8),
                OptionChip(
                  text: 'Categories'.tl,
                  isSelected: _showCategories,
                  onTap: () => setState(() => _showCategories = true),
                ),
              ],
            ),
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
    );
  }
}
