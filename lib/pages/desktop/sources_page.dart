import 'package:flutter/material.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_theme.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/utils/translations.dart';

/// Comic-source configuration tab of the desktop shell: installed sources,
/// accounts and per-source settings.
///
/// P0 hosts the existing source management page; the card grid and slide-in
/// panel (design §2.4) land in P1.
class DesktopSourcesPage extends StatelessWidget {
  const DesktopSourcesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final count = ComicSource.all().length;
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.xl,
              AppSpace.lg20,
              AppSpace.xl,
              AppSpace.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    'Comic Source'.tl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.25,
                    ),
                  ),
                ),
                Text(
                  '@c items'.tlParams({'c': count}),
                  style: context.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const Expanded(child: ComicSourcePage(embedded: true)),
        ],
      ),
    );
  }
}
