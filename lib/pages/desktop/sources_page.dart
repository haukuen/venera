import 'package:flutter/material.dart';
import 'package:venera/pages/comic_source_page.dart';

/// Comic-source configuration tab of the desktop shell: installed sources,
/// accounts and per-source settings.
///
/// P0 hosts the existing source management page; the card grid and slide-in
/// panel (design §2.4) land in P1.
class DesktopSourcesPage extends StatelessWidget {
  const DesktopSourcesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const ComicSourcePage();
  }
}
