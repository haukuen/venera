import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_theme.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/download.dart';
import 'package:venera/utils/io.dart' show bytesToReadableString;
import 'package:venera/utils/translations.dart';

/// Downloads tab of the desktop shell: the download queue on top and the
/// downloaded archive below.
///
/// P0 wraps the existing [DownloadingPage] body; the archive list and the
/// two-section layout (design §2.3) land in P1.
class DesktopDownloadsPage extends StatelessWidget {
  const DesktopDownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LocalManager(),
      builder: (context, _) {
        final tasks = LocalManager().downloadingTasks;
        final totalSpeed = tasks.fold<int>(
          0,
          (sum, task) =>
              sum + ((task.isPaused || task.isError) ? 0 : task.speed),
        );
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
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Downloads'.tl,
                            style: context.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.25,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              '@c items'.tlParams({'c': tasks.length}),
                              if (totalSpeed > 0)
                                '${bytesToReadableString(totalSpeed)}/s',
                            ].join(' · '),
                            style: context.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: tasks.isEmpty
                    ? EmptyState(
                        message: 'No downloads'.tl,
                        icon: Icons.download_done_outlined,
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.xl,
                          0,
                          AppSpace.xl,
                          AppSpace.xl,
                        ),
                        itemCount: tasks.length,
                        itemBuilder: (context, i) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.md),
                          child: _DownloadRow(task: tasks[i]),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DownloadRow extends StatefulWidget {
  const _DownloadRow({required this.task});

  final DownloadTask task;

  @override
  State<_DownloadRow> createState() => _DownloadRowState();
}

class _DownloadRowState extends State<_DownloadRow> {
  @override
  void initState() {
    super.initState();
    widget.task.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _DownloadRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.task, widget.task)) {
      oldWidget.task.removeListener(_onChanged);
      widget.task.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.task.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final scheme = context.colorScheme;
    final speed = task.isPaused || task.isError ? 0 : task.speed;
    final statusText = task.isError
        ? 'Error'.tl
        : task.isPaused
        ? 'Paused'.tl
        : '${bytesToReadableString(speed)}/s';
    final statusColor = task.isError
        ? scheme.error
        : task.isPaused
        ? scheme.onSurfaceVariant
        : scheme.primary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.control),
            child: SizedBox(
              width: 56,
              height: 80,
              child: task.cover == null
                  ? ColoredBox(
                      color: scheme.surfaceContainerHigh,
                      child: Icon(
                        Icons.menu_book_outlined,
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : Image(
                      image: CachedImageProvider(task.cover!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => ColoredBox(
                        color: scheme.surfaceContainerHigh,
                        child: Icon(
                          Icons.menu_book_outlined,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        task.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (task.isPaused)
                      IconButton(
                        tooltip: 'Resume'.tl,
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        icon: const Icon(Icons.play_arrow),
                        onPressed: task.resume,
                      )
                    else
                      IconButton(
                        tooltip: 'Pause'.tl,
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        icon: const Icon(Icons.pause),
                        onPressed: task.pause,
                      ),
                    IconButton(
                      tooltip: 'Cancel'.tl,
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      icon: const Icon(Icons.close),
                      onPressed: task.cancel,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        task.message,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${(task.progress.clamp(0.0, 1.0) * 100).round()}%',
                      style: context.textTheme.labelSmall?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.full),
                  child: LinearProgressIndicator(
                    value: task.progress.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: task.isError ? scheme.error : null,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  statusText,
                  style: context.textTheme.labelSmall?.copyWith(
                    color: statusColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
