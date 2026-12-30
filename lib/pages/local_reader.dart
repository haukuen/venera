import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';

import 'reader/reader.dart';

/// 打开本地漫画阅读器的 UI 逻辑。
/// LocalComic 模型不依赖 Reader 页面，跳转由 UI 层完成。
extension LocalComicReader on LocalComic {
  /// Opens the reader.
  ///
  /// [chapter] is a 1-based flat chapter index (the same index the reader and
  /// history use). When null, reading resumes from history, or from the first
  /// downloaded chapter, as before.
  void read({int? chapter}) {
    var history = HistoryManager().find(id, comicType);
    int? firstDownloadedChapter;
    int? firstDownloadedChapterGroup;
    if (downloadedChapters.isNotEmpty && chapters != null) {
      final chapters = this.chapters!;
      if (chapters.isGrouped) {
        for (int i = 0; i < chapters.groupCount; i++) {
          var group = chapters.getGroupByIndex(i);
          var keys = group.keys.toList();
          for (int j = 0; j < keys.length; j++) {
            var chapterId = keys[j];
            if (downloadedChapters.contains(chapterId)) {
              firstDownloadedChapter = j + 1;
              firstDownloadedChapterGroup = i + 1;
              break;
            }
          }
        }
      } else {
        var keys = chapters.allChapters.keys;
        for (int i = 0; i < keys.length; i++) {
          if (downloadedChapters.contains(keys.elementAt(i))) {
            firstDownloadedChapter = i + 1;
            break;
          }
        }
      }
    }
    final hasExplicitChapter = chapter != null;
    App.rootContext.to(
      () => Reader(
        type: comicType,
        cid: id,
        name: title,
        chapters: chapters,
        initialChapter: chapter ?? (history?.ep ?? firstDownloadedChapter),
        initialPage: hasExplicitChapter ? 1 : history?.page,
        initialChapterGroup: hasExplicitChapter
            ? null
            : (history?.group ?? firstDownloadedChapterGroup),
        history: history ?? History.fromModel(model: this, ep: 0, page: 0),
        author: subtitle,
        tags: tags,
      ),
    );
  }
}
