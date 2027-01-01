import 'dart:math';

import '../../../../base/common/path.dart';
import '../../../../base/common/platform.dart';
import '../../../../base/common/uri.dart';
import '../../../../base/common/uuid.dart';

/// What the variables of a snippet ask the system and the application for.
///
/// This one knows what pure Dart does. An application extends it with what it knows
/// itself, and hands it to its `EditorServices`.
class SnippetEnvironment() {
  /// The local time.
  DateTime now() => DateTime.now();

  /// The name of the time zone of the user, such as `Europe/Paris`. Dart knows only a
  /// short one, such as `CET`, or null where the system has none.
  String? get timeZoneName => switch (now().timeZoneName) {
    '' => null,
    final name => name,
  };

  /// What the user has opened. Null if it is no folder and no workspace.
  SnippetWorkspace? get workspace => null;

  /// How a user reads the place of the file [uri], with [isRelative] from the folder on
  /// that is open.
  String labelOf(ResourceUri uri, {required bool isRelative}) {
    final path = uri.fsPath;
    if (isRelative) {
      if (workspace?._folderPath case final folder?) {
        final separator = PathStyle.platform.separator;
        final start = folder.endsWith(separator) ? folder : '$folder$separator';
        if (path.startsWith(start)) return path.substring(start.length);
      }
    }
    return _withLargeDrive(path);
  }

  /// Not the secure one, which is slower and not needed here.
  final Random _random = Random();

  /// A number from 0 up to, but not including, [max].
  int randomBelow(int max) => _random.nextInt(max);

  /// A new one each time.
  String uuid() => generateUuid();
}

/// A folder, or a file of VS Code that says which folders belong together.
class const SnippetWorkspace._(
  final ResourceUri _uri, {
  required final bool _isFile,
}) {
  const new folder(ResourceUri uri) : this._(uri, isFile: false);

  const new file(ResourceUri uri) : this._(uri, isFile: true);

  static const _extension = '.code-workspace';

  String get name {
    final name = PathStyle.posix.basename(_uri.path);
    return _isFile && name.endsWith(_extension)
        ? name.substring(0, name.length - _extension.length)
        : name;
  }

  /// The path of the folder, or of that in which the file is.
  String get folder => _withLargeDrive(_folderPath);

  String get _folderPath {
    final path = _uri.fsPath;
    if (!_isFile) return path;
    final end = path.length - PathStyle.platform.basename(path).length - 1;
    return end <= 0 ? '/' : path.substring(0, end);
  }
}

/// A drive has a capital where a user reads it.
String _withLargeDrive(String path) =>
    isWindows && path.length > 1 && path[1] == ':'
    ? path[0].toUpperCase() + path.substring(1)
    : path;
