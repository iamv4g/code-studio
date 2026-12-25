import 'char_code.dart';
import 'platform.dart';

bool _isSlash(int code) => code == CharCode.slash;

bool _isSlashOrBackslash(int code) =>
    code == CharCode.slash || code == CharCode.backslash;

bool _isWindowsDeviceRoot(int code) =>
    (code >= CharCode.upperA && code <= CharCode.upperZ) ||
    (code >= CharCode.lowerA && code <= CharCode.lowerZ);

/// Resolves . and .. elements in a path with directory names
String _normalizeString(
  String path,
  String separator,
  bool Function(int code) isPathSeparator, {
  required bool allowAboveRoot,
}) {
  var res = '';
  var lastSegmentLength = 0;
  var lastSlash = -1;
  var dots = 0;
  var code = 0;
  for (var i = 0; i <= path.length; ++i) {
    if (i < path.length) {
      code = path.codeUnitAt(i);
    } else if (isPathSeparator(code)) {
      break;
    } else {
      code = CharCode.slash;
    }

    if (isPathSeparator(code)) {
      if (lastSlash == i - 1 || dots == 1) {
        // NOOP
      } else if (dots == 2) {
        if (lastSegmentLength != 2 || !res.endsWith('..')) {
          if (res.length > 2) {
            final lastSlashIndex = res.lastIndexOf(separator);
            if (lastSlashIndex == -1) {
              res = '';
              lastSegmentLength = 0;
            } else {
              res = res.substring(0, lastSlashIndex);
              lastSegmentLength = res.length - 1 - res.lastIndexOf(separator);
            }
            lastSlash = i;
            dots = 0;
            continue;
          } else if (res.isNotEmpty) {
            res = '';
            lastSegmentLength = 0;
            lastSlash = i;
            dots = 0;
            continue;
          }
        }
        if (allowAboveRoot) {
          res += res.isEmpty ? '..' : '$separator..';
          lastSegmentLength = 2;
        }
      } else {
        final segment = path.substring(lastSlash + 1, i);
        res = res.isEmpty ? segment : '$res$separator$segment';
        lastSegmentLength = i - lastSlash - 1;
      }
      lastSlash = i;
      dots = 0;
    } else if (code == CharCode.period && dots != -1) {
      ++dots;
    } else {
      dots = -1;
    }
  }
  return res;
}

/// The conventions for the paths of files, as the `path` library of Node.js
/// has them.
enum PathStyle {
  posix,
  win32;

  /// The style of the user's system.
  static PathStyle get platform => isWindows ? win32 : posix;

  /// What stands between the parts of a path.
  String get separator => switch (this) {
    posix => '/',
    win32 => r'\',
  };

  /// Removes `.`, `..` and repeated separators. An empty path becomes `.`.
  String normalize(String path) => switch (this) {
    posix => _normalizePosix(path),
    win32 => _normalizeWin32(path),
  };

  /// Joins the [paths] with separators and normalizes the result.
  String join(List<String> paths) => switch (this) {
    posix => _joinPosix(paths),
    win32 => _joinWin32(paths),
  };

  /// Returns the last part of [path], without the separators at its end and
  /// without [suffix]. A part that is equal to [suffix] stays, unless it is the
  /// whole [path].
  String basename(String path, [String suffix = '']) => switch (this) {
    posix => _basename(path, suffix, _isSlash, 0),
    win32 => _basename(
      path,
      suffix,
      _isSlashOrBackslash,
      // Check for a drive letter prefix so as not to mistake the following
      // path separator as an extra separator at the end of the path that can be
      // disregarded
      path.length >= 2 &&
              _isWindowsDeviceRoot(path.codeUnitAt(0)) &&
              path.codeUnitAt(1) == CharCode.colon
          ? 2
          : 0,
    ),
  };
}

String _basename(
  String path,
  String suffix,
  bool Function(int code) isPathSeparator,
  int start,
) {
  final hasSuffix = suffix.isNotEmpty && suffix.length <= path.length;
  if (hasSuffix && suffix == path) {
    return '';
  }

  // The end without the separators
  var end = path.length;
  while (end > start && isPathSeparator(path.codeUnitAt(end - 1))) {
    end--;
  }

  var nameStart = end;
  while (nameStart > start &&
      !isPathSeparator(path.codeUnitAt(nameStart - 1))) {
    nameStart--;
  }

  final name = path.substring(nameStart, end);
  if (hasSuffix && name.length < suffix.length && suffix.endsWith(name)) {
    // Node.js keeps the separators at the end in this case.
    return path.substring(nameStart);
  }
  return hasSuffix && name != suffix && name.endsWith(suffix)
      ? name.substring(0, name.length - suffix.length)
      : name;
}

String _normalizePosix(String path) {
  if (path.isEmpty) {
    return '.';
  }

  final isAbsolute = path.startsWith('/');
  final trailingSeparator = path.endsWith('/');

  // Normalize the path
  path = _normalizeString(path, '/', _isSlash, allowAboveRoot: !isAbsolute);

  if (path.isEmpty) {
    if (isAbsolute) {
      return '/';
    }
    return trailingSeparator ? './' : '.';
  }
  if (trailingSeparator) {
    path += '/';
  }

  return isAbsolute ? '/$path' : path;
}

String _joinPosix(List<String> paths) =>
    _normalizePosix(paths.where((path) => path.isNotEmpty).join('/'));

String _normalizeWin32(String path) {
  final len = path.length;
  if (len == 0) {
    return '.';
  }
  var rootEnd = 0;
  String? device;
  var isAbsolute = false;
  final code = path.codeUnitAt(0);

  // Try to match a root
  if (len == 1) {
    // `path` contains just a single char, exit early to avoid
    // unnecessary work
    return _isSlash(code) ? r'\' : path;
  }
  if (_isSlashOrBackslash(code)) {
    // Possible UNC root

    // If we started with a separator, we know we at least have an absolute
    // path of some kind (UNC or otherwise)
    isAbsolute = true;

    if (_isSlashOrBackslash(path.codeUnitAt(1))) {
      // Matched double path separator at beginning
      var j = 2;
      var last = j;
      // Match 1 or more non-path separators
      while (j < len && !_isSlashOrBackslash(path.codeUnitAt(j))) {
        j++;
      }
      if (j < len && j != last) {
        final firstPart = path.substring(last, j);
        // Matched!
        last = j;
        // Match 1 or more path separators
        while (j < len && _isSlashOrBackslash(path.codeUnitAt(j))) {
          j++;
        }
        if (j < len) {
          // Matched!
          last = j;
          // Match 1 or more non-path separators
          while (j < len && !_isSlashOrBackslash(path.codeUnitAt(j))) {
            j++;
          }
          if (j == len) {
            // We matched a UNC root only
            // Return the normalized version of the UNC root since there
            // is nothing left to process
            return '\\\\$firstPart\\${path.substring(last)}\\';
          }
          // We matched a UNC root with leftovers
          device = '\\\\$firstPart\\${path.substring(last, j)}';
          rootEnd = j;
        }
      }
    } else {
      rootEnd = 1;
    }
  } else if (_isWindowsDeviceRoot(code) &&
      path.codeUnitAt(1) == CharCode.colon) {
    // Possible device root
    device = path.substring(0, 2);
    rootEnd = 2;
    if (len > 2 && _isSlashOrBackslash(path.codeUnitAt(2))) {
      // Treat separator following drive name as an absolute path
      // indicator
      isAbsolute = true;
      rootEnd = 3;
    }
  }

  var tail = _normalizeString(
    path.substring(rootEnd),
    r'\',
    _isSlashOrBackslash,
    allowAboveRoot: !isAbsolute,
  );
  if (tail.isEmpty && !isAbsolute) {
    tail = '.';
  }
  if (tail.isNotEmpty && _isSlashOrBackslash(path.codeUnitAt(len - 1))) {
    tail += r'\';
  }
  if (!isAbsolute && device == null) {
    // If the original path was not absolute and if we have not been able to
    // resolve it relative to a particular device, we need to ensure that the
    // `tail` has not become something that Windows might interpret as an
    // absolute path. See CVE-2024-36139.
    if (tail.length >= 2 &&
        _isWindowsDeviceRoot(tail.codeUnitAt(0)) &&
        tail.codeUnitAt(1) == CharCode.colon) {
      return '.\\$tail';
    }
    for (
      var index = path.indexOf(':');
      index != -1;
      index = path.indexOf(':', index + 1)
    ) {
      if (index == len - 1 || _isSlashOrBackslash(path.codeUnitAt(index + 1))) {
        return '.\\$tail';
      }
    }
  }
  return '${device ?? ''}${isAbsolute ? r'\' : ''}$tail';
}

String _joinWin32(List<String> paths) {
  final parts = [
    for (final path in paths)
      if (path.isNotEmpty) path,
  ];
  if (parts.isEmpty) {
    return '.';
  }
  final joined = parts.join(r'\');

  // Make sure that the joined path doesn't start with two slashes, because
  // normalize() will mistake it for a UNC path then.
  //
  // This step is skipped when it is very clear that the user actually
  // intended to point at a UNC path. This is assumed when the first
  // non-empty string arguments starts with exactly two slashes followed by
  // at least one more non-slash character.
  //
  // Note that for normalize() to treat a path as a UNC path it needs to
  // have at least 2 components, so we don't filter for that here.
  // This means that the user can use join to construct UNC paths from
  // a server name and a share name; for example:
  //   path.join('//server', 'share') -> '\\\\server\\share\\')
  if (_startOfUncPath.hasMatch(parts.first)) {
    return _normalizeWin32(joined);
  }

  // Replace the slashes if needed
  return _normalizeWin32(joined.replaceFirst(_severalSlashes, r'\'));
}

final _startOfUncPath = RegExp(r'^[/\\]{2}[^/\\]');
final _severalSlashes = RegExp(r'^[/\\]{2,}');
