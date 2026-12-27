import 'dart:collection';

import '../../../base/common/glob.dart';
import '../../../base/common/path.dart';
import '../../../base/common/strings.dart';
import '../../../base/common/uri.dart';

/// Which files are of the language [id]: those with [filename], those that end
/// with [extension], those that [filenamePattern] matches, and those whose first
/// line [firstLine] matches. The case only matters for [firstLine].
class const LanguageAssociation({
  required final String id,
  required final String mime,
  final String? filename,
  final String? extension,
  final String? filenamePattern,
  final RegExp? firstLine,
});

/// Finds the language of a file. Of two associations that fit alike the last one
/// wins: https://github.com/microsoft/vscode/issues/20074
class LanguageAssociations() {
  final Map<String, LanguageAssociation> _filenames = {};
  final Map<String, LanguageAssociation> _extensions = {};

  /// The lengths of [_extensions], the longest first.
  final Set<int> _extensionLengths = SplayTreeSet((a, b) => b.compareTo(a));

  /// The longest first, and of those of the same length the last one.
  final List<(GlobPattern, LanguageAssociation)> _patterns = [];
  final List<LanguageAssociation> _firstLines = [];

  /// Adds [association]. Calls [onOverwrite] with what another type of file has
  /// had until now.
  void add(
    LanguageAssociation association, {
    void Function(String what)? onOverwrite,
  }) {
    final LanguageAssociation(
      :mime,
      :filename,
      :extension,
      :filenamePattern,
      :firstLine,
    ) = association;
    void warnIfOther(LanguageAssociation? old, String what) {
      if (old != null && old.mime != mime) {
        onOverwrite?.call(what);
      }
    }

    if (filename != null) {
      final key = filename.toLowerCase();
      warnIfOther(_filenames[key], 'filename <<$filename>>');
      _filenames[key] = association;
    }
    if (extension != null && extension.isNotEmpty) {
      final key = extension.toLowerCase();
      warnIfOther(_extensions[key], 'extension <<$extension>>');
      _extensions[key] = association;
      _extensionLengths.add(key.length);
    }
    if (filenamePattern != null && filenamePattern.isNotEmpty) {
      final index = _patterns.indexWhere(
        (other) => other.$1.pattern.length <= filenamePattern.length,
      );
      for (final (pattern, other) in _patterns) {
        if (pattern.pattern == filenamePattern) {
          warnIfOther(other, 'filename pattern <<$filenamePattern>>');
          break;
        }
      }
      _patterns.insert(index < 0 ? _patterns.length : index, (
        GlobPattern(filenamePattern),
        association,
      ));
    }
    if (firstLine != null) {
      _firstLines.add(association);
    }
  }

  /// Finds the one for [path], which is in lower case.
  LanguageAssociation? _findByPath(String path) {
    final filename = PathStyle.platform.basename(path);
    if (_filenames[filename] case final association?) {
      return association;
    }
    for (final (pattern, association) in _patterns) {
      // One with a folder is for the whole path.
      final target = pattern.pattern.contains('/') ? path : filename;
      if (pattern.matches(target, ignoreCase: true)) {
        return association;
      }
    }
    // The longest one: `.d.ts` before `.ts`.
    for (final length in _extensionLengths) {
      if (length <= filename.length) {
        final end = filename.substring(filename.length - length);
        if (_extensions[end] case final association?) {
          return association;
        }
      }
    }
    return null;
  }

  LanguageAssociation? _findByFirstLine(String firstLine) {
    for (final association in _firstLines.reversed) {
      if (association.firstLine!.hasMatch(firstLine)) {
        return association;
      }
    }
    return null;
  }

  /// Finds the language of [resource] in [all], of which the first ones win. Only
  /// if its name says nothing, the [firstLine] of the text counts.
  static LanguageAssociation? find(
    List<LanguageAssociations> all,
    ResourceUri? resource, [
    String firstLine = '',
  ]) {
    final path = switch (resource?.scheme) {
      'file' => resource!.fsPath,
      'data' => _labelOf(resource!),
      // The name of a notebook says nothing about its cells.
      'vscode-notebook-cell' => null,
      _ => resource?.path,
    }?.toLowerCase();
    if (path == null || path.isEmpty) {
      return null;
    }
    for (final associations in all) {
      if (associations._findByPath(path) case final association?) {
        return association;
      }
    }
    final line = startsWithUtf8Bom(firstLine)
        ? firstLine.substring(1)
        : firstLine;
    if (line.isNotEmpty) {
      for (final associations in all) {
        if (associations._findByFirstLine(line) case final association?) {
          return association;
        }
      }
    }
    return null;
  }
}

/// The name of the file in
/// `data:image/png;size:2313;label:SomeLabel;description:Some;base64,77+9UE5…`
String? _labelOf(ResourceUri data) {
  String? label;
  if (data.path.split(';') case [_, ...final properties, _]) {
    for (final property in properties) {
      if (property.split(':') case ['label', final value, ...]
          when value.isNotEmpty) {
        label = value;
      }
    }
  }
  return label;
}
