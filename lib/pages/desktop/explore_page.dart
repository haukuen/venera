import 'package:flutter/material.dart';
import 'package:venera/pages/comic_source_page.dart';

/// Source browser tab of the desktop shell: explore pages and categories
/// grouped by comic source.
///
/// P0 hosts the existing [ComicSourcePage] content; the per-source left tree
/// (design §2.2) lands in P1.
class DesktopExplorePage extends StatelessWidget {
  const DesktopExplorePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const ComicSourcePage();
  }
}
