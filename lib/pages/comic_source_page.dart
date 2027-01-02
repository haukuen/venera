import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/pages/webview.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/foundation/app_theme.dart';

part 'comic_source/edit_file_page.dart';
part 'comic_source/login_page.dart';

class ComicSourcePage extends StatelessWidget {
  const ComicSourcePage({super.key, this.embedded = false});

  /// Hosted in the desktop shell, which draws the page title itself.
  final bool embedded;

  /// Returns the primary update URL plus CDN fallbacks.
  ///
  /// jsDelivr can serve a stale file from its edge cache even after the list
  /// has been refreshed. Try the other jsDelivr mirror and the raw GitHub
  /// source before giving up.
  static List<String> _sourceUpdateUrls(ComicSource source) {
    final urls = <String>[];

    void add(String? url) {
      if (url != null && url.isURL && !urls.contains(url)) {
        urls.add(url);
      }
    }

    final primary = ComicSourceManager().updateUrlFor(source.key) ?? source.url;
    add(primary);
    final uri = Uri.tryParse(primary);
    if (uri != null &&
        (uri.host == 'cdn.jsdelivr.net' || uri.host == 'fastly.jsdelivr.net')) {
      final altHost = uri.host == 'cdn.jsdelivr.net'
          ? 'fastly.jsdelivr.net'
          : 'cdn.jsdelivr.net';
      add(Uri(scheme: uri.scheme, host: altHost, path: uri.path).toString());
      final path = uri.path;
      if (path.startsWith('/gh/')) {
        final parts = path.substring(4).split('/');
        if (parts.length >= 3) {
          final at = parts[1].lastIndexOf('@');
          if (at > 0) {
            final user = parts[0];
            final repo = parts[1].substring(0, at);
            final ref = parts[1].substring(at + 1);
            final rest = parts.sublist(2).join('/');
            add('https://raw.githubusercontent.com/$user/$repo/$ref/$rest');
          }
        }
      }
    }
    add(source.url);
    return urls;
  }

  static bool _isUpdating = false;

  static Future<void> update(
    ComicSource source, [
    bool showLoading = true,
  ]) async {
    if (_isUpdating) {
      if (showLoading) {
        App.rootContext.showMessage(message: "Updating".tl);
        return;
      }
      throw Exception("Update already in progress");
    }
    // 优先使用从当前漫画源列表解析出的下载地址，
    // 这样在源列表 URL 迁移后仍能正确更新。
    // 回退到源 js 文件中写死的 url 以保持向后兼容。
    var downloadUrl =
        ComicSourceManager().updateUrlFor(source.key) ?? source.url;
    if (!downloadUrl.isURL) {
      if (showLoading) {
        App.rootContext.showMessage(message: "Invalid url config");
        return;
      } else {
        throw Exception("Invalid url config");
      }
    }
    bool cancel = false;
    LoadingDialogController? controller;
    if (showLoading) {
      controller = showLoadingDialog(
        App.rootContext,
        onCancel: () => cancel = true,
        barrierDismissible: false,
      );
    }
    _isUpdating = true;
    final pendingVersion = ComicSourceManager().availableUpdates[source.key];
    final pendingUrl = ComicSourceManager().updateUrlFor(source.key);
    var removed = false;

    Future<void> restoreSource() async {
      // Restore the old source from disk and keep its pending update badge.
      final reloaded = await ComicSourceManager().reload();
      if (!reloaded) {
        Log.error(
          "ComicSourcePage",
          "Failed to restore comic source ${source.key} after a failed update",
        );
      }
      if (pendingUrl != null) {
        ComicSourceManager().setUpdateUrl(source.key, pendingUrl);
      }
      if (pendingVersion != null) {
        ComicSourceManager().updateAvailableUpdates({
          source.key: pendingVersion,
        });
      }
      removed = false;
    }

    try {
      final urls = _sourceUpdateUrls(source);
      final errors = <String>[];
      for (final url in urls) {
        if (cancel) break;
        try {
          final res = await AppDio().get<String>(
            url,
            options: Options(
              responseType: ResponseType.plain,
              headers: {"cache-time": "no"},
            ),
          );
          if (cancel) break;
          if (!removed) {
            ComicSourceManager().remove(source.key);
            removed = true;
          }
          final updated = await ComicSourceParser().parse(
            res.data!,
            source.filePath,
            runInit: false,
          );
          if (cancel) break;
          if (!isUpdateEffectiveVersion(
            updated.version,
            source.version,
            pendingVersion,
          )) {
            errors.add(
              'Source update cache is stale (downloaded @v, current @c), '
                      'please try again later'
                  .tlParams({'v': updated.version, 'c': source.version}),
            );
            continue;
          }
          controller?.close();
          await io.File(source.filePath).writeAsStringAtomic(res.data!);
          final reloaded = await ComicSourceManager().reload();
          removed = false;
          if (pendingVersion != null &&
              pendingVersion != updated.version &&
              compareSemVer(pendingVersion, updated.version)) {
            ComicSourceManager().updateAvailableUpdates({
              source.key: pendingVersion,
            });
            if (pendingUrl != null) {
              ComicSourceManager().setUpdateUrl(source.key, pendingUrl);
            }
          } else {
            ComicSourceManager().removeAvailableUpdate(source.key);
          }
          if (!reloaded) {
            Log.error(
              "ComicSourcePage",
              "Some comic sources failed to load after updating ${source.key}",
            );
          }
          if (showLoading) {
            App.forceRebuild();
          }
          return;
        } catch (e) {
          if (cancel) break;
          errors.add(e.toString());
        }
      }
      if (cancel) {
        if (removed) {
          await restoreSource();
        }
        return;
      }
      throw Exception(
        errors.isEmpty ? 'Update failed'.tl : errors.toSet().join('\n'),
      );
    } catch (e) {
      if (removed) {
        await restoreSource();
      }
      if (showLoading) {
        if (!App.rootContext.mounted) return;
        App.rootContext.showMessage(message: e.toString());
      } else {
        rethrow;
      }
    } finally {
      _isUpdating = false;
      controller?.close();
    }
  }

  static Future<int>? _activeUpdateCheck;

  static Future<int> checkComicSourceUpdate() {
    return _activeUpdateCheck ??= _checkComicSourceUpdate().whenComplete(() {
      _activeUpdateCheck = null;
    });
  }

  static Future<int> _checkComicSourceUpdate() async {
    final manager = ComicSourceManager();
    if (ComicSource.all().isEmpty) {
      manager.setAvailableUpdates({});
      manager.replaceUpdateUrls({});
      return 0;
    }
    var listUrl = appdata.settings['comicSourceListUrl'] as String;
    var dio = AppDio();
    late Response<String> res;
    try {
      res = await dio.get<String>(
        listUrl,
        options: Options(headers: {"cache-time": "no"}),
      );
    } catch (e, s) {
      Log.error("ComicSourcePage", "Failed to check updates: $e\n$s");
      return -1;
    }
    if (res.statusCode != 200) {
      Log.warning(
        "ComicSourcePage",
        "Failed to check updates: HTTP ${res.statusCode}",
      );
      return -1;
    }
    List list;
    try {
      list = jsonDecode(res.data!) as List;
    } catch (e, s) {
      Log.error("ComicSourcePage", "Invalid comic source list: $e\n$s");
      return -2;
    }
    var versions = <String, String>{};
    var updateUrls = <String, String>{};
    for (var source in list) {
      // 防御性解析：单条畸形条目不应让整个检查流程失败，
      // 尤其是用户指向陌生新仓库时数据可能不可信。
      try {
        if (source is! Map) {
          continue;
        }
        var key = source['key'] as String?;
        var version = source['version'] as String?;
        if (key == null || version == null) {
          continue;
        }
        versions[key] = version;
        // 与"添加源"走相同的逻辑解析该条目的下载地址，并缓存供 [update] 使用。
        var downloadUrl = _resolveSourceDownloadUrl(
          url: source['url'] as String?,
          fileName: source['fileName'] as String?,
          listUrl: listUrl,
        );
        if (downloadUrl != null) {
          updateUrls[key] = downloadUrl;
        }
      } catch (e) {
        Log.warning("ComicSourcePage", "跳过畸形源条目: $e");
      }
    }
    var shouldUpdate = <String>[];
    for (var source in ComicSource.all()) {
      var version = versions[source.key];
      if (version == null) {
        continue;
      }
      if (!isValidSemVer(version)) {
        Log.warning(
          "ComicSourcePage",
          "Ignore invalid version '$version' for source ${source.key}",
        );
        continue;
      }
      if (compareSemVer(version, source.version)) {
        shouldUpdate.add(source.key);
      }
    }
    manager.setAvailableUpdates({
      for (var key in shouldUpdate) key: versions[key]!,
    });
    manager.replaceUpdateUrls(updateUrls);
    return shouldUpdate.length;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _Body(embedded: embedded),
    );
  }
}

class _Body extends StatefulWidget {
  const _Body({this.embedded = false});

  final bool embedded;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  var url = "";

  void updateUI() {
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    ComicSourceManager().addListener(updateUI);
  }

  @override
  void dispose() {
    super.dispose();
    ComicSourceManager().removeListener(updateUI);
  }

  @override
  Widget build(BuildContext context) {
    return SmoothCustomScrollView(
      slivers: [
        if (!widget.embedded)
          SliverAppbar(
            title: Text('Comic Source'.tl),
            style: AppbarStyle.shadow,
          )
        else
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
        buildCard(context),
        for (var source in ComicSource.all())
          _SliverComicSource(
            key: ValueKey(source.key),
            source: source,
            edit: edit,
            update: update,
            delete: delete,
          ),
        SliverPadding(padding: EdgeInsets.only(bottom: context.padding.bottom)),
      ],
    );
  }

  void delete(ComicSource source) {
    showConfirmDialog(
      context: App.rootContext,
      title: "Delete".tl,
      content: "Delete comic source '@n' ?".tlParams({"n": source.name}),
      btnColor: context.colorScheme.error,
      onConfirm: () async {
        var file = File(source.filePath);
        try {
          if (await file.exists()) {
            await file.delete();
          }
        } catch (e, s) {
          Log.error(
            "ComicSourcePage",
            "Failed to delete source file ${source.filePath}\n$e\n$s",
          );
          if (App.rootContext.mounted) {
            App.rootContext.showMessage(message: "Delete failed".tl);
          }
          return;
        }
        ComicSourceManager().remove(source.key);
        _validatePages();
        App.forceRebuild();
      },
    );
  }

  void edit(ComicSource source) async {
    if (App.isDesktop) {
      try {
        await Process.run("code", [source.filePath], runInShell: true);
        if (!App.rootContext.mounted) return;
        await showDialog(
          context: App.rootContext,
          builder: (context) => AlertDialog(
            title: const Text("Reload Configs"),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("cancel"),
              ),
              TextButton(
                onPressed: () async {
                  final ok = await ComicSourceManager().reload();
                  if (!ok && App.rootContext.mounted) {
                    App.rootContext.showMessage(message: "Reload failed".tl);
                  }
                  App.forceRebuild();
                },
                child: const Text("continue"),
              ),
            ],
          ),
        );
        return;
      } catch (e) {
        //
      }
    }
    if (!mounted) return;
    context.to(
      () => ComicSourceEditFilePage(source.filePath, () async {
        final ok = await ComicSourceManager().reload();
        if (!ok && App.rootContext.mounted) {
          App.rootContext.showMessage(message: "Reload failed".tl);
        }
        if (mounted) {
          setState(() {});
        }
      }),
    );
  }

  void update(ComicSource source, [bool showLoading = true]) {
    ComicSourcePage.update(source, showLoading);
  }

  Widget buildCard(BuildContext context) {
    return SliverToBoxAdapter(
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text("Add comic source".tl),
              leading: const Icon(Icons.dashboard_customize),
            ),
            TextField(
              decoration: InputDecoration(
                hintText: "URL",
                border: const UnderlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                suffix: IconButton(
                  onPressed: () => handleAddSource(url),
                  icon: const Icon(Icons.check),
                ),
              ),
              onChanged: (value) {
                url = value;
              },
              onSubmitted: handleAddSource,
            ).paddingHorizontal(16).paddingBottom(8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: Icon(Icons.article_outlined),
                  label: Text("Comic Source list".tl),
                  onPressed: () {
                    showPopUpWidget(
                      App.rootContext,
                      _ComicSourceList(handleAddSource),
                    );
                  },
                ),
                FilledButton.tonalIcon(
                  icon: Icon(Icons.file_open_outlined),
                  label: Text("Use a config file".tl),
                  onPressed: _selectFile,
                ),
                FilledButton.tonalIcon(
                  icon: Icon(Icons.help_outline),
                  label: Text("Help".tl),
                  onPressed: help,
                ),
                _CheckUpdatesButton(),
              ],
            ).paddingHorizontal(12).paddingVertical(8),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _selectFile() async {
    final file = await selectFile(ext: ["js"]);
    if (file == null) return;
    try {
      var fileName = file.name;
      var bytes = await file.readAsBytes();
      var content = utf8.decode(bytes);
      await addSource(content, fileName);
    } catch (e, s) {
      if (!App.rootContext.mounted) return;
      App.rootContext.showMessage(message: e.toString());
      Log.error("Add comic source", "$e\n$s");
    }
  }

  void help() {
    launchUrlString(
      "https://github.com/haukuen/venera/blob/main/doc/comic_source.md",
    );
  }

  Future<void> handleAddSource(String url) async {
    if (url.isEmpty) {
      return;
    }
    var segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    var fileName = segments.isEmpty ? "" : segments.last;
    if (fileName.isEmpty) {
      if (!mounted) return;
      context.showMessage(message: "Invalid url config");
      return;
    }
    bool cancel = false;
    var controller = showLoadingDialog(
      App.rootContext,
      onCancel: () => cancel = true,
      barrierDismissible: false,
    );
    try {
      var res = await AppDio().get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {"cache-time": "no"},
        ),
      );
      if (cancel) return;
      controller.close();
      await addSource(res.data!, fileName);
    } catch (e, s) {
      if (cancel) return;
      if (!mounted) return;
      context.showMessage(message: e.toString());
      Log.error("Add comic source", "$e\n$s");
    }
  }

  Future<void> addSource(String js, String fileName) async {
    var comicSource = await ComicSourceParser().createAndParse(js, fileName);
    ComicSourceManager().add(comicSource);
    _addAllPagesWithComicSource(comicSource);
    appdata.saveData();
    App.forceRebuild();
  }
}

class _ComicSourceList extends StatefulWidget {
  const _ComicSourceList(this.onAdd);

  final Future<void> Function(String) onAdd;

  @override
  State<_ComicSourceList> createState() => _ComicSourceListState();
}

class _ComicSourceListState extends State<_ComicSourceList> {
  List<Map<String, dynamic>>? json;
  bool changed = false;
  var controller = TextEditingController();

  void load() async {
    if (json != null) {
      setState(() {
        json = null;
      });
    }
    if (controller.text.isEmpty) {
      setState(() {
        json = [];
      });
      return;
    }
    var dio = AppDio();
    try {
      var res = await dio.get<String>(
        controller.text,
        options: Options(headers: {"cache-time": "no"}),
      );
      if (res.statusCode != 200) {
        throw "error";
      }
      var decoded = jsonDecode(res.data!);
      if (decoded is! List) {
        throw const FormatException("Invalid comic source list");
      }
      var entries = <Map<String, dynamic>>[];
      var invalid = 0;
      for (var item in decoded) {
        if (item is! Map) {
          invalid++;
          continue;
        }
        var key = item['key'];
        var name = item['name'];
        var version = item['version'];
        if (key is! String || name is! String || version is! String) {
          invalid++;
          continue;
        }
        entries.add({
          'key': key,
          'name': name,
          'version': version,
          if (item['url'] is String) 'url': item['url'],
          if (item['fileName'] is String) 'fileName': item['fileName'],
          if (item['description'] is String) 'description': item['description'],
        });
      }
      if (invalid > 0) {
        Log.warning(
          "ComicSourcePage",
          "Skipped $invalid invalid comic source list entries",
        );
      }
      if (mounted) {
        setState(() {
          json = entries;
        });
      }
    } catch (e) {
      if (!mounted) return;
      context.showMessage(message: "Network error".tl);
      if (mounted) {
        setState(() {
          json = [];
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    controller.text = appdata.settings['comicSourceListUrl'];
    load();
  }

  @override
  void dispose() {
    super.dispose();
    if (changed) {
      appdata.settings['comicSourceListUrl'] = controller.text;
      appdata.saveData();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopUpWidgetScaffold(title: "Comic Source".tl, body: buildBody());
  }

  Widget buildBody() {
    var currentKey = ComicSource.all().map((e) => e.key).toList();

    return ListView.builder(
      itemCount: (json?.length ?? 1) + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Container(
            margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
                width: 0.6,
              ),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  leading: Icon(Icons.source_outlined),
                  title: Text("Repo URL".tl),
                ),
                TextField(
                  controller: controller,
                  decoration: InputDecoration(
                    hintText: "URL",
                    border: const UnderlineInputBorder(),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onChanged: (value) {
                    changed = true;
                  },
                ).paddingHorizontal(16).paddingBottom(8),
                Text(
                  "The URL should point to a 'index.json' file".tl,
                ).paddingLeft(16),
                Text(
                  "Do not report any issues related to sources to App repo.".tl,
                ).paddingLeft(16),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () {
                        launchUrlString(
                          "https://github.com/haukuen/venera/blob/main/doc/comic_source.md",
                        );
                      },
                      child: Text("Help".tl),
                    ),
                    FilledButton.tonal(
                      onPressed: load,
                      child: Text("Refresh".tl),
                    ),
                    const SizedBox(width: 16),
                  ],
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        }

        if (index == 1 && json == null) {
          return Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
            ).fixWidth(24).fixHeight(24),
          );
        }

        index--;

        var entry = json![index];
        var key = entry["key"] as String;
        var action = currentKey.contains(key)
            ? const Icon(Icons.check, size: 20).paddingRight(8)
            : Button.filled(
                child: Text("Add".tl),
                onPressed: () async {
                  var listUrl = controller.text;
                  var url = _resolveSourceDownloadUrl(
                    url: entry["url"] as String?,
                    fileName: entry["fileName"] as String?,
                    listUrl: listUrl,
                  );
                  if (url == null) {
                    if (!mounted) return;
                    context.showMessage(message: "Invalid url config");
                    return;
                  }
                  await widget.onAdd(url);
                  if (mounted) {
                    setState(() {});
                  }
                },
              ).fixHeight(32);

        var description = entry["version"] as String;
        if (entry["description"] != null) {
          description = "$description\n${entry['description']}";
        }

        return ListTile(
          title: Text(entry["name"] as String),
          subtitle: Text(description),
          trailing: action,
        );
      },
    );
  }
}

void _validatePages() {
  List explorePages = appdata.settings['explore_pages'];
  List categoryPages = appdata.settings['categories'];
  List networkFavorites = appdata.settings['favorites'];

  var totalExplorePages = ComicSource.all()
      .map((e) => e.explorePages.map((e) => e.title))
      .expand((element) => element)
      .toList();
  var totalCategoryPages = ComicSource.all()
      .map((e) => e.categoryData?.key)
      .where((element) => element != null)
      .map((e) => e!)
      .toList();
  var totalNetworkFavorites = ComicSource.all()
      .map((e) => e.favoriteData?.key)
      .where((element) => element != null)
      .map((e) => e!)
      .toList();

  for (var page in List.from(explorePages)) {
    if (!totalExplorePages.contains(page)) {
      explorePages.remove(page);
    }
  }
  for (var page in List.from(categoryPages)) {
    if (!totalCategoryPages.contains(page)) {
      categoryPages.remove(page);
    }
  }
  for (var page in List.from(networkFavorites)) {
    if (!totalNetworkFavorites.contains(page)) {
      networkFavorites.remove(page);
    }
  }

  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();

  appdata.saveData();
}

/// 解析漫画源列表条目的下载地址。
///
/// - 若 [url] 是合法的绝对 URL，直接使用。
/// - 否则，当提供 [fileName] 时，与 [listUrl] 拼接：
///   - 当 [listUrl] 含路径分隔符时，用 [fileName] 替换其最后一段路径
///     （如 `https://x/repo/index.json` + `a.js` -> `https://x/repo/a.js`）。
///   - 否则把 [fileName] 作为新的一段追加到 [listUrl] 之后。
/// - 无法生成合法 URL 时返回 null。
///
/// "从列表添加源"和"检查更新"共用此逻辑，确保两条路径解析出相同的下载地址。
String? _resolveSourceDownloadUrl({
  String? url,
  String? fileName,
  required String listUrl,
}) {
  if (url != null && url.isURL) {
    return url;
  }
  if (fileName == null) {
    return null;
  }
  String? resolved;
  // 去掉 scheme 后判断 listUrl 在主机名之外是否还有路径。
  var withoutScheme = listUrl
      .replaceFirst("https://", "")
      .replaceFirst("http://", "");
  if (withoutScheme.contains("/")) {
    resolved = listUrl.substring(0, listUrl.lastIndexOf("/") + 1) + fileName;
  } else {
    resolved = '$listUrl/$fileName';
  }
  return resolved.isURL ? resolved : null;
}

void _addAllPagesWithComicSource(ComicSource source) {
  var explorePages = appdata.settings['explore_pages'];
  var categoryPages = appdata.settings['categories'];
  var networkFavorites = appdata.settings['favorites'];
  var searchPages = appdata.settings['searchSources'];

  if (source.explorePages.isNotEmpty) {
    for (var page in source.explorePages) {
      if (!explorePages.contains(page.title)) {
        explorePages.add(page.title);
      }
    }
  }
  if (source.categoryData != null &&
      !categoryPages.contains(source.categoryData!.key)) {
    categoryPages.add(source.categoryData!.key);
  }
  if (source.favoriteData != null &&
      !networkFavorites.contains(source.favoriteData!.key)) {
    networkFavorites.add(source.favoriteData!.key);
  }
  if (source.searchPageData != null && !searchPages.contains(source.key)) {
    searchPages.add(source.key);
  }

  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();
  appdata.settings['searchSources'] = searchPages.toSet().toList();

  appdata.saveData();
}

class _CheckUpdatesButton extends StatefulWidget {
  const _CheckUpdatesButton();

  @override
  State<_CheckUpdatesButton> createState() => _CheckUpdatesButtonState();
}

class _CheckUpdatesButtonState extends State<_CheckUpdatesButton> {
  bool isLoading = false;

  Future<void> check() async {
    if (isLoading) return;
    setState(() {
      isLoading = true;
    });
    try {
      var count = await ComicSourcePage.checkComicSourceUpdate();
      if (!mounted) return;
      if (count == -1) {
        context.showMessage(message: "Network error".tl);
      } else if (count == -2) {
        context.showMessage(message: "Error".tl);
      } else if (count == 0) {
        context.showMessage(message: "No updates".tl);
      } else {
        await showUpdateDialog();
      }
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  Future<void> showUpdateDialog() async {
    final entries = ComicSourceManager().availableUpdates.entries
        .where((e) => ComicSource.find(e.key) != null)
        .toList();
    if (entries.isEmpty) return;
    var text = entries
        .map((e) => "${ComicSource.find(e.key)!.name}: ${e.value}")
        .join("\n");
    bool doUpdate = false;
    await showDialog(
      context: App.rootContext,
      builder: (context) {
        return ContentDialog(
          title: "Updates".tl,
          content: Text(text).paddingHorizontal(16),
          actions: [
            FilledButton(
              onPressed: () {
                doUpdate = true;
                context.pop();
              },
              child: Text("Update".tl),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    if (doUpdate) {
      var cancel = false;
      var loadingController = showLoadingDialog(
        context,
        message: "Updating".tl,
        withProgress: true,
        barrierDismissible: false,
        onCancel: () => cancel = true,
      );
      int current = 0;
      final shouldUpdate = entries.map((e) => e.key).toList();
      final total = shouldUpdate.length;
      final failures = <String>[];
      var updated = 0;
      try {
        for (final key in shouldUpdate) {
          if (cancel) break;
          final source = ComicSource.find(key);
          if (source == null) {
            failures.add('Comic source not found: @s'.tlParams({'s': key}));
          } else {
            try {
              await ComicSourcePage.update(source, false);
              updated++;
            } catch (e) {
              failures.add('${source.name}: $e');
            }
          }
          current++;
          loadingController.setProgress(total == 0 ? null : current / total);
        }
      } finally {
        if (mounted) {
          loadingController.close();
        }
      }
      if (updated > 0) {
        App.forceRebuild();
      }
      if (failures.isNotEmpty && mounted) {
        showDialogMessage(context, 'Update failed'.tl, failures.join('\n'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      icon: isLoading
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(Icons.update),
      label: Text("Check updates".tl),
      onPressed: isLoading ? null : check,
    );
  }
}

class _CallbackSetting extends StatefulWidget {
  const _CallbackSetting({required this.setting, required this.sourceKey});

  final MapEntry<String, Map<String, dynamic>> setting;

  final String sourceKey;

  @override
  State<_CallbackSetting> createState() => _CallbackSettingState();
}

class _CallbackSettingState extends State<_CallbackSetting> {
  String get key => widget.setting.key;

  String get buttonText => widget.setting.value['buttonText'] ?? "Click";

  String get title => widget.setting.value['title'] ?? key;

  bool isLoading = false;

  Future<void> onClick() async {
    var func = widget.setting.value['callback'];
    var result = func([]);
    if (result is Future) {
      setState(() {
        isLoading = true;
      });
      try {
        await result;
      } finally {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title.ts(widget.sourceKey)),
      trailing: Button.normal(
        onPressed: onClick,
        isLoading: isLoading,
        child: Text(buttonText.ts(widget.sourceKey)),
      ).fixHeight(32),
    );
  }
}

class _SliverComicSource extends StatefulWidget {
  const _SliverComicSource({
    super.key,
    required this.source,
    required this.edit,
    required this.update,
    required this.delete,
  });

  final ComicSource source;

  final void Function(ComicSource source) edit;
  final void Function(ComicSource source) update;
  final void Function(ComicSource source) delete;

  @override
  State<_SliverComicSource> createState() => _SliverComicSourceState();
}

class _SliverComicSourceState extends State<_SliverComicSource> {
  ComicSource get source => widget.source;
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    var newVersion = ComicSourceManager().availableUpdates[source.key];
    bool hasUpdate =
        newVersion != null && compareSemVer(newVersion, source.version);

    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(padding: const EdgeInsets.only(top: 16)),
        SliverToBoxAdapter(
          child: ListTile(
            onTap: () => setState(() => _isExpanded = !_isExpanded),
            title: Row(
              children: [
                Icon(
                  _isExpanded ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                ),
                const SizedBox(width: 4),
                Text(source.name, style: context.textTheme.titleMedium),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: context.colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Text(
                    source.version,
                    style: context.textTheme.labelMedium,
                  ),
                ),
                if (hasUpdate)
                  Tooltip(
                    message: newVersion,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: context.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Text(
                        "New Version".tl,
                        style: context.textTheme.labelMedium,
                      ),
                    ),
                  ).paddingLeft(4),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: "Edit".tl,
                  child: IconButton(
                    onPressed: () => widget.edit(source),
                    icon: const Icon(Icons.edit_note),
                  ),
                ),
                Tooltip(
                  message: "Update".tl,
                  child: IconButton(
                    onPressed: () => widget.update(source),
                    icon: const Icon(Icons.update),
                  ),
                ),
                Tooltip(
                  message: "Delete".tl,
                  child: IconButton(
                    onPressed: () => widget.delete(source),
                    icon: const Icon(Icons.delete),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: context.colorScheme.outlineVariant,
                  width: 0.6,
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: Column(
              children: [
                if (_isExpanded) ...[
                  ...buildSourceSettings(),
                  ..._buildAccount(),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Iterable<Widget> buildSourceSettings() sync* {
    // Try to get dynamic settings first (for getters), fall back to cached settings
    var settingsMap = source.getSettingsDynamic() ?? source.settings;

    if (settingsMap == null) {
      return;
    } else if (source.data['settings'] == null) {
      source.data['settings'] = {};
    }
    for (var item in settingsMap.entries) {
      var key = item.key;
      String type = item.value['type'];
      try {
        if (type == "select") {
          var current = source.data['settings'][key];
          if (current == null) {
            var d = item.value['default'];
            for (var option in item.value['options']) {
              if (option['value'] == d) {
                current = option['text'] ?? option['value'];
                break;
              }
            }
          } else {
            current =
                item.value['options'].firstWhere(
                  (e) => e['value'] == current,
                )['text'] ??
                current;
          }
          yield ListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: Select(
              current: (current as String).ts(source.key),
              values: (item.value['options'] as List)
                  .map<String>(
                    (e) => ((e['text'] ?? e['value']) as String).ts(source.key),
                  )
                  .toList(),
              onTap: (i) {
                source.data['settings'][key] =
                    item.value['options'][i]['value'];
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "switch") {
          var current = source.data['settings'][key] ?? item.value['default'];
          yield ListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: Switch(
              value: current,
              onChanged: (v) {
                source.data['settings'][key] = v;
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "input") {
          var current =
              source.data['settings'][key] ?? item.value['default'] ?? '';
          yield ListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            subtitle: Text(
              current,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () {
                showInputDialog(
                  context: context,
                  title: (item.value['title'] as String).ts(source.key),
                  initialValue: current,
                  inputValidator: item.value['validator'] == null
                      ? null
                      : RegExp(item.value['validator']),
                  onConfirm: (value) {
                    source.data['settings'][key] = value;
                    source.saveData();
                    setState(() {});
                    return null;
                  },
                );
              },
            ),
          );
        } else if (type == "callback") {
          yield _CallbackSetting(setting: item, sourceKey: source.key);
        }
      } catch (e, s) {
        Log.error("ComicSourcePage", "Failed to build a setting\n$e\n$s");
      }
    }
  }

  final _reLogin = <String, bool>{};

  Iterable<Widget> _buildAccount() sync* {
    if (source.account == null) return;
    final bool logged = source.isLogged;
    if (!logged) {
      yield ListTile(
        title: Text("Log in".tl),
        trailing: const Icon(Icons.arrow_right),
        onTap: () async {
          await context.to(
            () => ComicSourceLoginPage(config: source.account!, source: source),
          );
          source.saveData();
          setState(() {});
        },
      );
    }
    if (logged) {
      for (var item in source.account!.infoItems) {
        if (item.builder != null) {
          yield item.builder!(context);
        } else {
          yield ListTile(
            title: Text(item.title.tl),
            subtitle: item.data == null ? null : Text(item.data!()),
            onTap: item.onTap,
          );
        }
      }
      if (source.data["account"] is List) {
        bool loading = _reLogin[source.key] == true;
        yield ListTile(
          title: Text("Re-login".tl),
          subtitle: Text("Click if login expired".tl),
          onTap: () async {
            if (source.data["account"] == null) {
              context.showMessage(message: "No data".tl);
              return;
            }
            setState(() {
              _reLogin[source.key] = true;
            });
            final List account = source.data["account"];
            var res = await source.account!.login!(account[0], account[1]);
            if (!mounted) return;
            if (res.error) {
              context.showMessage(message: res.errorMessage!);
            } else {
              context.showMessage(message: "Success".tl);
            }
            setState(() {
              _reLogin[source.key] = false;
            });
          },
          trailing: loading
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh),
        );
      }
      yield ListTile(
        title: Text("Log out".tl),
        onTap: () {
          source.data["account"] = null;
          source.account?.logout();
          source.saveData();
          ComicSourceManager().notifyStateChange();
          setState(() {});
        },
        trailing: const Icon(Icons.logout),
      );
    }
  }
}
