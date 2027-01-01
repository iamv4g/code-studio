import 'dart:convert';

import '../../../../base/common/async.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/position.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import 'suggest_item.dart';

/// Where an application keeps what the user took from the lists, to have it again after a
/// start.
abstract interface class ISuggestMemoryStorage {
  /// What was kept under [key], null if nothing. [isShared] is the option
  /// `suggest.shareSuggestSelections`: for all folders, and not for the one that is open.
  String? read(String key, {required bool isShared});

  void write(String key, String value, {required bool isShared});
}

/// Which item is selected when a list comes: one that the user took before, if the option
/// `suggestSelection` says so.
///
/// It is there once for all editors.
class SuggestMemory([final ISuggestMemoryStorage? _storage])
    implements IDisposable {
  final _memories = <(SuggestSelection, bool), SuggestSelectionMemory>{};

  /// Those that have something new.
  final _changed = <(SuggestSelection, bool)>{};
  late final _saveSoon = RunOnceScheduler(
    save,
    const Duration(milliseconds: 500),
  );

  /// The user took [item], with the cursor at [position] before that.
  void memorize(
    ITextModel model,
    Position position,
    SuggestItem item, {
    required SuggestSelection mode,
    required bool isShared,
  }) {
    if (mode == .first) return;
    _memoryOf(mode, isShared).memorize(model, position, item);
    if (_storage != null) {
      _changed.add((mode, isShared));
      _saveSoon.schedule();
    }
  }

  /// The place in [items] of the one to select.
  int select(
    ITextModel model,
    Position position,
    List<SuggestItem> items, {
    required SuggestSelection mode,
    required bool isShared,
  }) => _memoryOf(mode, isShared).select(model, position, items);

  SuggestSelectionMemory _memoryOf(SuggestSelection mode, bool isShared) =>
      _memories.putIfAbsent((mode, isShared), () {
        final memory = SuggestSelectionMemory(mode);
        if (mode != .first) {
          if (_storage?.read(_keyOf(mode), isShared: isShared)
              case final kept?) {
            memory.restore(kept);
          }
        }
        return memory;
      });

  static String _keyOf(SuggestSelection mode) =>
      'suggest/memories/${mode.name}';

  /// Writes what is new, which happens by itself half a second later. An application calls
  /// it before it ends.
  void save() {
    _saveSoon.cancel();
    for (final key in _changed) {
      final (mode, isShared) = key;
      _storage?.write(
        _keyOf(mode),
        _memories[key]!.toText(),
        isShared: isShared,
      );
    }
    _changed.clear();
  }

  @override
  void dispose() {
    save();
    _saveSoon.dispose();
  }
}

/// The memory for one value of `suggestSelection`.
abstract class SuggestSelectionMemory.withoutMemory() {
  factory(SuggestSelection mode) => switch (mode) {
    .first => _NoMemory(),
    .recentlyUsed => _LabelMemory(),
    .recentlyUsedByPrefix => _PrefixMemory(),
  };

  void memorize(ITextModel model, Position position, SuggestItem item);

  /// The first of the best items for which the provider asks, or else the first one.
  int select(ITextModel model, Position position, List<SuggestItem> items) {
    for (final (i, item) in _bestOf(items)) {
      if (item.completion.preselect) return i;
    }
    return 0;
  }

  static Iterable<(int, SuggestItem)> _bestOf(List<SuggestItem> items) sync* {
    int? score;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.score != (score ??= item.score)) return;
      yield (i, item);
    }
  }

  /// What [restore] reads.
  String toText();

  /// Takes over what was kept. What it cannot read it leaves out.
  void restore(String text);
}

class _NoMemory() extends SuggestSelectionMemory {
  this : super.withoutMemory();

  @override
  void memorize(ITextModel model, Position position, SuggestItem item) {}

  @override
  String toText() => '[]';

  @override
  void restore(String text) {}
}

typedef _Taken = ({CompletionItemKind kind, String insertText});

/// Keeps what was taken last by a name, with the newest one at the end.
abstract class _RecentMemory() extends SuggestSelectionMemory {
  this : super.withoutMemory();

  static const _limit = 300;
  final _taken = <(String language, String name), _Taken>{};

  void _add((String, String) key, _Taken taken) {
    _taken
      ..remove(key)
      ..[key] = taken;
    if (_taken.length > _limit) _taken.remove(_taken.keys.first);
  }

  bool _isSame(_Taken? taken, SuggestItem item) =>
      taken != null &&
      taken.kind == item.completion.kind &&
      taken.insertText == item.completion.insertText;

  @override
  String toText() => jsonEncode([
    for (final MapEntry(key: (language, name), value: taken) in _taken.entries)
      [language, name, taken.kind.name, taken.insertText],
  ]);

  @override
  void restore(String text) {
    _taken.clear();
    final Object? entries;
    try {
      entries = jsonDecode(text);
    } on FormatException {
      return;
    }
    if (entries is! List) return;
    final kinds = CompletionItemKind.values.asNameMap();
    for (final entry in entries) {
      if (entry case [
        final String language,
        final String name,
        final String kind,
        final String insertText,
      ]) {
        if (kinds[kind] case final kind?) {
          _add((language, name), (kind: kind, insertText: insertText));
        }
      }
    }
  }
}

/// Selects the one of the best items that was taken last.
class _LabelMemory() extends _RecentMemory {
  @override
  void memorize(ITextModel model, Position position, SuggestItem item) => _add(
    (model.languageId, item.completion.label),
    (kind: item.completion.kind, insertText: item.completion.insertText),
  );

  @override
  int select(ITextModel model, Position position, List<SuggestItem> items) {
    if (_isAfterWhiteSpace(model, position)) {
      return super.select(model, position, items);
    }
    final language = model.languageId;
    final byLabel = <(String, String), int>{};
    for (final (i, item) in SuggestSelectionMemory._bestOf(items)) {
      if (item.completion.preselect) return i;
      final key = (language, item.completion.label);
      if (_isSame(_taken[key], item)) byLabel.putIfAbsent(key, () => i);
    }
    if (byLabel.isEmpty) return 0;
    for (final key in _taken.keys.toList().reversed) {
      if (byLabel[key] case final i?) return i;
    }
    return 0;
  }

  /// Looks at the end of the line, or of a part of it, and not only at the cursor. The
  /// tests of upstream want that.
  static bool _isAfterWhiteSpace(ITextModel model, Position position) {
    final Position(:lineNumber, :column) = position;
    final length = model.getLineLength(lineNumber);
    final start = column >= 10 ? column - 10 : length + column - 10;
    final end = (start < 0 ? 0 : start) + column - 1;
    final last = end < length ? end : length;
    return last > start &&
        last > 0 &&
        _whiteSpace.hasMatch(model.getLineContent(lineNumber)[last - 1]);
  }

  static final _whiteSpace = RegExp(r'\s');
}

/// Selects what was taken last after the same letters, or after the first ones of them.
class _PrefixMemory() extends _RecentMemory {
  @override
  void memorize(ITextModel model, Position position, SuggestItem item) => _add(
    (model.languageId, model.getWordUntilPosition(position).word),
    (kind: item.completion.kind, insertText: item.completion.insertText),
  );

  @override
  int select(ITextModel model, Position position, List<SuggestItem> items) {
    final word = model.getWordUntilPosition(position).word;
    if (word.isNotEmpty && _taken.isNotEmpty) {
      final language = model.languageId;
      for (var end = word.length; end >= 0; end--) {
        final taken = _taken[(language, word.substring(0, end))];
        if (taken == null) continue;
        final i = items.indexWhere((item) => _isSame(taken, item));
        if (i >= 0) return i;
        break;
      }
    }
    return super.select(model, position, items);
  }
}
