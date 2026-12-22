import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/download.dart';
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
        return SmoothCustomScrollView(
          slivers: [
            SliverAppbar(
              title: Text('Downloads'.tl),
              style: AppbarStyle.shadow,
            ),
            if (tasks.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  message: 'No downloads'.tl,
                  icon: Icons.download_done_outlined,
                ),
              )
            else
              SliverToBoxAdapter(child: _buildQueue(context, tasks)),
          ],
        );
      },
    );
  }

  Widget _buildQueue(BuildContext context, List<DownloadTask> tasks) {
    return Column(
      children: [for (final task in tasks) _DownloadRow(task: task)],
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
    final speed = task.isPaused || task.isError ? 0 : task.speed;
    return ListTile(
      leading: task.cover == null
          ? null
          : Image(image: CachedImageProvider(task.cover!)),
      title: Text(task.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(task.message),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: task.progress),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$speed B/s'),
          if (task.isPaused)
            IconButton(
              icon: const Icon(Icons.play_arrow),
              onPressed: task.resume,
            )
          else
            IconButton(icon: const Icon(Icons.pause), onPressed: task.pause),
          IconButton(icon: const Icon(Icons.close), onPressed: task.cancel),
        ],
      ),
    );
  }
}
