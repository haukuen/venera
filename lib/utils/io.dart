import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:flutter_saf/flutter_saf.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/translations.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart' as s;
import 'package:file_selector/file_selector.dart' as file_selector;
import 'package:venera/utils/file_type.dart';

export 'dart:io';
export 'dart:typed_data';

class IO {
  /// A global flag used to indicate whether the app is selecting files.
  ///
  /// Select file and other similar file operations will launch external programs,
  /// causing the app to lose focus. AppLifecycleState will be set to paused.
  static bool get isSelectingFiles => _isSelectingFiles;

  static bool _isSelectingFiles = false;
}

class FilePath {
  const FilePath._();

  static String join(
    String path1,
    String path2, [
    String? path3,
    String? path4,
    String? path5,
  ]) {
    return p.join(path1, path2, path3, path4, path5);
  }
}

extension FileSystemEntityExt on FileSystemEntity {
  /// Get the base name of the file or directory.
  String get name {
    return p.basename(path);
  }

  /// Delete the file or directory and ignore errors.
  Future<void> deleteIgnoreError({bool recursive = false}) async {
    try {
      await delete(recursive: recursive);
    } catch (e) {
      // ignore
    }
  }

  /// Delete the file or directory if it exists.
  Future<void> deleteIfExists({bool recursive = false}) async {
    if (existsSync()) {
      await delete(recursive: recursive);
    }
  }

  /// Delete the file or directory if it exists.
  void deleteIfExistsSync({bool recursive = false}) {
    if (existsSync()) {
      deleteSync(recursive: recursive);
    }
  }
}

extension FileExtension on File {
  /// Get the file extension, not including the dot.
  String get extension => path.split('.').last;

  /// Write [contents] atomically.
  ///
  /// The data is written and flushed to a unique temporary file in the same
  /// directory, then renamed over [path], so a crash mid-write leaves the
  /// existing file intact. If anything fails, the temporary file is removed.
  Future<void> writeAsStringAtomic(
    String contents, {
    Encoding encoding = utf8,
  }) async {
    final tempFile = File(
      '$path.tmp.$pid.${DateTime.now().microsecondsSinceEpoch}.'
      '${_atomicTempSequence++}.${_atomicTempRandom.nextInt(1 << 32)}',
    );
    try {
      final raf = await tempFile.open(mode: FileMode.writeOnly);
      try {
        await raf.writeFrom(encoding.encode(contents));
        await raf.flush();
      } finally {
        await raf.close();
      }
      await tempFile.rename(path);
    } catch (_) {
      try {
        await tempFile.delete();
      } catch (_) {
        // The temporary file may not exist yet or was already renamed.
      }
      rethrow;
    }
  }

  /// Synchronous version of [writeAsStringAtomic].
  void writeAsStringAtomicSync(String contents, {Encoding encoding = utf8}) {
    final tempFile = File(
      '$path.tmp.$pid.${DateTime.now().microsecondsSinceEpoch}.'
      '${_atomicTempSequence++}.${_atomicTempRandom.nextInt(1 << 32)}',
    );
    try {
      tempFile.writeAsBytesSync(encoding.encode(contents), flush: true);
      tempFile.renameSync(path);
    } catch (_) {
      try {
        tempFile.deleteSync();
      } catch (_) {
        // The temporary file may not exist yet or was already renamed.
      }
      rethrow;
    }
  }

  /// Copy the file to the specified path using memory.
  ///
  /// This method prevents errors caused by files from different file systems.
  Future<void> copyMem(String newPath) async {
    var newFile = File(newPath);
    // Stream is not usable since [AndroidFile] does not support [openRead].
    await newFile.writeAsBytes(await readAsBytes());
  }

  /// Get the base name of the file without the extension.
  String get basenameWithoutExt {
    return p.basenameWithoutExtension(path);
  }
}

int _atomicTempSequence = 0;
final Random _atomicTempRandom = Random();

extension DirectoryExtension on Directory {
  /// Calculate the size of the directory.
  Future<int> get size async {
    if (!existsSync()) return 0;
    int total = 0;
    for (var f in listSync(recursive: true)) {
      if (FileSystemEntity.typeSync(f.path) == FileSystemEntityType.file) {
        total += await File(f.path).length();
      }
    }
    return total;
  }

  /// Change the base name of the directory.
  Directory renameX(String newName) {
    newName = sanitizeFileName(newName);
    return renameSync(path.replaceLast(name, newName));
  }

  File joinFile(String name) {
    return File(FilePath.join(path, name));
  }

  /// Delete the contents of the directory.
  void deleteContentsSync({recursive = true}) {
    if (!existsSync()) return;
    for (var f in listSync()) {
      f.deleteIfExistsSync(recursive: recursive);
    }
  }

  /// Delete the contents of the directory.
  Future<void> deleteContents({recursive = true}) async {
    if (!existsSync()) return;
    for (var f in listSync()) {
      await f.deleteIfExists(recursive: recursive);
    }
  }

  /// Create the directory. If the directory already exists, delete it first.
  void forceCreateSync() {
    if (existsSync()) {
      deleteSync(recursive: true);
    }
    createSync(recursive: true);
  }
}

/// Soft upper bound for the sanitized title portion of a filename, in characters.
const maxSanitizedFileNameLength = 80;

/// Hard upper bound for an exported filename, in UTF-8 bytes.
///
/// APFS (iOS/macOS) caps a single path component at 255 UTF-8 bytes. 230 leaves
/// a small margin for platform / sync layers that prepend metadata.
const maxExportFileNameUtf8Bytes = 230;

const _defaultFallback = 'file';

/// Path-illegal characters shared by [sanitizeFileName] and
/// [sanitizeFileNameWithSuffix].
final _invalidFileNameChars = RegExp(r'[<>:"/\\|?*]');

/// Replace invalid path characters (`<>:"/\|?*`) with spaces.
String replaceInvalidFileNameChars(String value) =>
    value.replaceAll(_invalidFileNameChars, ' ');

/// Sanitize the file name. Remove invalid characters and trim the file name.
String sanitizeFileName(String fileName, {String? dir, int? maxLength}) {
  while (fileName.endsWith('.')) {
    fileName = fileName.substring(0, fileName.length - 1);
  }
  var length = maxLength ?? 255;
  if (dir != null) {
    if (!dir.endsWith('/') && !dir.endsWith('\\')) {
      dir = "$dir/";
    }
    length -= dir.length;
  }
  var trimmedFileName = replaceInvalidFileNameChars(fileName).trim();
  if (trimmedFileName.isEmpty) {
    throw Exception('Invalid File Name: Empty length.');
  }
  if (length <= 0) {
    throw Exception('Invalid File Name: Max length is less than 0.');
  }
  if (trimmedFileName.length > length) {
    trimmedFileName = trimmedFileName.substring(0, length);
  }
  return trimmedFileName;
}

/// Truncate `value` to fit within `maxBytes` UTF-8 bytes, aligned on Unicode
/// code points. Byte-faithful: trailing whitespace is preserved.
///
/// Note: iteration is by code point (rune), not by grapheme cluster, so NFD
/// composed forms (e.g. Japanese `し` + `゙` = `じ`) may split at the boundary,
/// leaving an orphan combining mark. Production input is typically NFC so this
/// is rare in practice; switch to `package:characters` if strict grapheme
/// alignment is needed.
String _truncateUtf8(String value, int maxBytes) {
  if (maxBytes <= 0) return '';
  var usedBytes = 0;
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    final charBytes = utf8.encode(char).length;
    if (usedBytes + charBytes > maxBytes) break;
    buffer.write(char);
    usedBytes += charBytes;
  }
  return buffer.toString();
}

/// Build an export filename of the form `{title}{middle}{extension}`.
///
/// - Invalid path characters in [middle] and [extension] are replaced with
///   spaces; [middle] is additionally trimmed. The chapter title contained in
///   [middle] is user-controlled data and may contain `/`, `:`, `*`, etc.
/// - [extension] is preserved whenever possible: if [middle] + [extension] fits
///   within [maxUtf8Bytes] the extension is appended verbatim (modulo invalid
///   chars). If they together overflow [maxUtf8Bytes] the title is dropped and
///   only [middle] is byte-truncated; [extension] is still appended in full. If
///   [extension] alone overflows [maxUtf8Bytes] (pathological) it is truncated.
/// - The title is capped at [maxSanitizedFileNameLength] characters (soft) and
///   further by the remaining UTF-8 byte budget (hard).
/// - When the title sanitizes to empty, [fallback] is used; if [fallback] also
///   sanitizes to empty the literal `'file'` is used. The function never throws.
String sanitizeFileNameWithSuffix(
  String fileName, {
  String middle = '',
  required String extension,
  int maxUtf8Bytes = maxExportFileNameUtf8Bytes,
  String fallback = _defaultFallback,
}) {
  final cleanMiddle = replaceInvalidFileNameChars(middle).trim();
  final cleanExtension = replaceInvalidFileNameChars(extension);
  final extensionBytes = utf8.encode(cleanExtension).length;

  if (extensionBytes >= maxUtf8Bytes) {
    return _truncateUtf8(cleanExtension, maxUtf8Bytes);
  }

  final middleBytes = utf8.encode(cleanMiddle).length;
  if (middleBytes + extensionBytes >= maxUtf8Bytes) {
    final middleBudget = maxUtf8Bytes - extensionBytes;
    return '${_truncateUtf8(cleanMiddle, middleBudget)}$cleanExtension';
  }

  final titleBudget = maxUtf8Bytes - middleBytes - extensionBytes;

  String trySanitize(String input) {
    try {
      return sanitizeFileName(input, maxLength: maxSanitizedFileNameLength);
    } catch (_) {
      return '';
    }
  }

  var title = _truncateUtf8(trySanitize(fileName), titleBudget).trimRight();
  if (title.isEmpty) {
    title = _truncateUtf8(trySanitize(fallback), titleBudget).trimRight();
  }
  if (title.isEmpty) {
    title = _truncateUtf8(_defaultFallback, titleBudget);
  }
  return '$title$cleanMiddle$cleanExtension';
}

/// Copy the **contents** of the source directory to the destination directory.
Future<void> copyDirectory(Directory source, Directory destination) async {
  if (!destination.existsSync()) {
    destination.createSync();
  }
  List<FileSystemEntity> contents = source.listSync();
  for (FileSystemEntity content in contents) {
    String newPath = FilePath.join(destination.path, content.name);

    if (content is File) {
      var resultFile = File(newPath);
      resultFile.createSync();
      var data = content.readAsBytesSync();
      resultFile.writeAsBytesSync(data);
    } else if (content is Directory) {
      Directory newDirectory = Directory(newPath);
      newDirectory.createSync();
      copyDirectory(content.absolute, newDirectory.absolute);
    }
  }
}

/// Copy the **contents** of the source directory to the destination directory.
/// This function is executed in an isolate to prevent the UI from freezing.
Future<void> copyDirectoryIsolate(
  Directory source,
  Directory destination,
) async {
  await Isolate.run(() => overrideIO(() => copyDirectory(source, destination)));
}

String findValidDirectoryName(String path, String directory) {
  var name = sanitizeFileName(directory);
  var dir = Directory("$path/$name");
  var i = 1;
  while (dir.existsSync() && dir.listSync().isNotEmpty) {
    name = sanitizeFileName("$directory($i)");
    dir = Directory("$path/$name");
    i++;
  }
  return name;
}

class DirectoryPicker {
  /// Pick a directory.
  ///
  /// The directory may not be usable after the instance is GCed.
  DirectoryPicker();

  static final _finalizer = Finalizer<String>((path) {
    if (path.startsWith(App.cachePath)) {
      Directory(path).deleteIgnoreError();
    }
    if (App.isIOS || App.isMacOS) {
      _methodChannel.invokeMethod("stopAccessingSecurityScopedResource");
    }
  });

  static const _methodChannel = MethodChannel("venera/method_channel");

  Future<Directory?> pickDirectory({bool directAccess = false}) async {
    IO._isSelectingFiles = true;
    try {
      String? directory;
      if (App.isWindows || App.isLinux) {
        directory = await file_selector.getDirectoryPath();
      } else if (App.isAndroid) {
        directory = (await AndroidDirectory.pickDirectory())?.path;
        if (directory != null && directAccess) {
          // Native library does not have access to the directory. Copy it to cache.
          var cache = FilePath.join(App.cachePath, "selected_directory");
          if (Directory(cache).existsSync()) {
            Directory(cache).deleteSync(recursive: true);
          }
          Directory(cache).createSync();
          await copyDirectoryIsolate(Directory(directory), Directory(cache));
          directory = cache;
        }
      } else {
        // ios, macos
        directory = await _methodChannel.invokeMethod<String?>(
          "getDirectoryPath",
        );
      }
      if (directory == null) return null;
      _finalizer.attach(this, directory);
      return Directory(directory);
    } finally {
      Future.delayed(const Duration(milliseconds: 100), () {
        IO._isSelectingFiles = false;
      });
    }
  }
}

class IOSDirectoryPicker {
  static const MethodChannel _channel = MethodChannel("venera/method_channel");

  // 调用 iOS 目录选择方法
  static Future<String?> selectDirectory() async {
    IO._isSelectingFiles = true;
    try {
      final String? path = await _channel.invokeMethod('selectDirectory');
      return path;
    } catch (e) {
      // 返回报错信息
      return e.toString();
    } finally {
      Future.delayed(const Duration(milliseconds: 100), () {
        IO._isSelectingFiles = false;
      });
    }
  }
}

Future<FileSelectResult?> selectFile({required List<String> ext}) async {
  IO._isSelectingFiles = true;
  try {
    var extensions = App.isMacOS || App.isIOS ? null : ext;
    file_selector.XTypeGroup typeGroup = file_selector.XTypeGroup(
      label: 'files',
      extensions: extensions,
    );
    FileSelectResult? file;
    if (App.isAndroid) {
      const selectFileChannel = MethodChannel("venera/select_file");
      String mimeType = "*/*";
      if (ext.length == 1) {
        mimeType = FileType.fromExtension(ext[0]).mime;
        if (mimeType == "application/octet-stream") {
          mimeType = "*/*";
        }
      }
      var filePath = await selectFileChannel.invokeMethod(
        "selectFile",
        mimeType,
      );
      if (filePath == null) return null;
      file = FileSelectResult(filePath);
    } else {
      var xFile = await file_selector.openFile(
        acceptedTypeGroups: <file_selector.XTypeGroup>[typeGroup],
      );
      if (xFile == null) return null;
      file = FileSelectResult(xFile.path);
    }
    if (!ext.contains(file.path.split(".").last)) {
      if (!App.rootContext.mounted) return null;
      App.rootContext.showMessage(
        message: "Invalid file type: ${file.path.split(".").last}",
      );
      return null;
    }
    return file;
  } finally {
    Future.delayed(const Duration(milliseconds: 100), () {
      IO._isSelectingFiles = false;
    });
  }
}

Future<String?> selectDirectory() async {
  IO._isSelectingFiles = true;
  try {
    var path = await file_selector.getDirectoryPath();
    return path;
  } finally {
    Future.delayed(const Duration(milliseconds: 100), () {
      IO._isSelectingFiles = false;
    });
  }
}

// selectDirectoryIOS
Future<String?> selectDirectoryIOS() async {
  return IOSDirectoryPicker.selectDirectory();
}

/// Returns `true` if the file was saved, `false` if the user cancelled.
Future<bool> saveFile({
  Uint8List? data,
  required String filename,
  File? file,
}) async {
  if (data == null && file == null) {
    throw Exception("data and file cannot be null at the same time");
  }
  IO._isSelectingFiles = true;
  try {
    if (data != null) {
      var cache = FilePath.join(App.cachePath, filename);
      if (File(cache).existsSync()) {
        File(cache).deleteSync();
      }
      await File(cache).writeAsBytes(data);
      file = File(cache);
    }
    if (App.isMobile) {
      // FIX: iOS export dialog cannot show filename and save.
      final params = SaveFileDialogParams(
        sourceFilePath: file!.path,
        fileName: App.isIOS ? filename : null,
      );
      final result = await FlutterFileDialog.saveFile(params: params);
      return result != null;
    } else {
      final result = await file_selector.getSaveLocation(
        suggestedName: filename,
      );
      if (result != null) {
        var xFile = file_selector.XFile(file!.path);
        await xFile.saveTo(result.path);
        return true;
      }
      return false;
    }
  } finally {
    Future.delayed(const Duration(milliseconds: 100), () {
      IO._isSelectingFiles = false;
    });
  }
}

final class _IOOverrides extends IOOverrides {
  @override
  Directory createDirectory(String path) {
    if (App.isAndroid) {
      var dir = AndroidDirectory.fromPathSync(path);
      if (dir == null) {
        return super.createDirectory(path);
      }
      return dir;
    } else {
      return super.createDirectory(path);
    }
  }

  @override
  File createFile(String path) {
    if (path.startsWith("file://")) {
      path = path.substring(7);
    }
    if (App.isAndroid) {
      var f = AndroidFile.fromPathSync(path);
      if (f == null) {
        return super.createFile(path);
      }
      return f;
    } else {
      return super.createFile(path);
    }
  }
}

T overrideIO<T>(T Function() f) {
  return IOOverrides.runWithIOOverrides<T>(f, _IOOverrides());
}

class Share {
  static void shareFile({
    required Uint8List data,
    required String filename,
    required String mime,
  }) {
    if (!App.isWindows) {
      s.SharePlus.instance.share(
        s.ShareParams(
          files: [s.XFile.fromData(data, mimeType: mime)],
          fileNameOverrides: [filename],
        ),
      );
    } else {
      // write to cache
      var file = File(FilePath.join(App.cachePath, filename));
      file.writeAsBytesSync(data);
      s.SharePlus.instance.share(s.ShareParams(files: [s.XFile(file.path)]));
    }
  }

  static void shareText(String text) {
    if (App.isDesktop) {
      Clipboard.setData(ClipboardData(text: text));
      App.rootContext.showMessage(message: "Copied".tl);
    } else {
      s.SharePlus.instance.share(s.ShareParams(text: text));
    }
  }
}

String bytesToReadableString(int bytes) {
  if (bytes < 1024) {
    return "$bytes B";
  } else if (bytes < 1024 * 1024) {
    return "${(bytes / 1024).toStringAsFixed(2)} KB";
  } else if (bytes < 1024 * 1024 * 1024) {
    return "${(bytes / 1024 / 1024).toStringAsFixed(2)} MB";
  } else {
    return "${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB";
  }
}

class FileSelectResult {
  final String path;

  static final _finalizer = Finalizer<String>((path) {
    if (path.startsWith(App.cachePath)) {
      File(path).deleteIgnoreError();
    }
  });

  FileSelectResult(this.path) {
    _finalizer.attach(this, path);
  }

  Future<void> saveTo(String path) async {
    await File(this.path).copy(path);
  }

  Future<Uint8List> readAsBytes() {
    return File(path).readAsBytes();
  }

  String get name => File(path).name;
}
