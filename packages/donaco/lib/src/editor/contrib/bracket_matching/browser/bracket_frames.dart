import 'package:collection/collection.dart';

import '../../../../base/common/async.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/editor_color_registry.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';
import '../../../common/text_model_bracket_pairs.dart';
import '../../../common/view_model_event_dispatcher.dart';

/// The brackets with a frame, and whether one of the pair is at a cursor. Those of a pair
/// that is only around one are not in the overview ruler, as they are often far away from
/// what the user looks at.
typedef _Frames = Map<Range, bool>;

/// Frames around the brackets at the cursors, or around them, in one editor.
///
/// After a move that comes alone they are there at once. While the user types or holds a
/// key, with several cursors, and as long as there is no tree of brackets to ask, they
/// wait for a pause.
class BracketFrames(
  final CodeEditor _editor, {

  /// The time since the last move, for a test another one than that of the machine.
  Stopwatch? sinceMove,
}) extends Disposable {
  static const contribution = EditorContribution(BracketFrames.new);

  static const _pause = Duration(milliseconds: 50);

  static const _maxCursors = 100;

  final Stopwatch _sinceMove = sinceMove ?? Stopwatch();

  this {
    _sinceMove.start();
    registerDisposable(
      _editor.onDidChangeOptions.listen((event) {
        if (event.hasChanged(.matchBrackets)) {
          _listen();
          _found = null;
          update();
        }
      }),
    );
    _listen();
    _updateSoon();
  }

  /// What it listens to while the option is on.
  late final _listeners = registerDisposable(DisposableStore());

  /// What listens to the brackets of the text that the editor shows.
  MutableDisposable<IDisposable> _ofBrackets = MutableDisposable();

  /// Runs while the frames are to be looked at again after a pause, and never at rest. A
  /// move that comes alone needs none.
  late final _soon = registerDisposable(RunOnceScheduler(update, _pause));

  /// The decorations in the text that the editor shows.
  List<({String id, bool isAtCursor})> _shown = const [];

  /// Whether the theme had a color for those in [_shown].
  late bool _hasOwnColor;
  bool _isUpdating = false;

  /// What a search without a tree has found last. How far it comes in its time is not
  /// always the same, but for the same text and cursors the frames should be.
  ({int versionId, List<Selection> selections, _Frames frames})? _found;

  bool get _isOff => _editor.getOption(.matchBrackets) == MatchBrackets.never;

  void _listen() {
    _listeners.clear();
    if (_isOff) return;
    _listeners
      ..add(_editor.onDidChangeCursor.listen(_follow))
      ..add(_editor.onDidChangeContent.listen((_) => _updateSoon()))
      ..add(_editor.onDidChangeLanguage.listen((_) => _searchAgain()))
      ..add(
        _editor.onDidChangeLanguageConfiguration.listen((_) => _searchAgain()),
      )
      ..add(_editor.onDidChangeWidgetFocus.listen((_) => _updateSoon()))
      ..add(
        _editor.onDidChangeText.listen((_) {
          _shown = const []; // The editor took them out of the old text.
          _followBrackets();
          _searchAgain();
        }),
      )
      ..add(
        _editor.services.themes.onDidColorThemeChange.listen((_) => update()),
      )
      ..add(_ofBrackets = MutableDisposable());
    _followBrackets();
  }

  /// The tokens can tell that a bracket is in a string, which changes the tree of the
  /// brackets. There can be many of these events after each other, so that they do not
  /// start the pause anew. A text without a tree has none of them and is not searched
  /// again and again while it gets its tokens.
  void _followBrackets() =>
      _ofBrackets.value = _editor.text.bracketPairs.onDidChange.listen((_) {
        // When the first question makes the tree, its answer comes after this.
        if (!_isUpdating && !_soon.isScheduled) _updateSoon();
      });

  void _follow(CursorStateChangedEvent event) {
    final sinceMove = _sinceMove.elapsed;
    _sinceMove.reset();
    if (!_soon.isScheduled &&
        sinceMove >= _pause &&
        event.oldModelVersionId == event.modelVersionId &&
        event.selections.length == 1 &&
        _editor.text.bracketPairs.hasTree) {
      update();
    } else {
      _updateSoon();
    }
  }

  void _searchAgain() {
    _found = null;
    _updateSoon();
  }

  void _updateSoon() {
    if (_shown.isNotEmpty || !_isOff && _editor.hasWidgetFocus) {
      _soon.schedule();
    } else {
      _soon.cancel(); // There is nothing to show or to take away.
    }
  }

  /// Shows the frames for where the cursors are now.
  ///
  /// It tells listeners of the new tree and of the decorations. What one of them does to
  /// the editor is looked at after a pause.
  void update() {
    if (_isUpdating) {
      _updateSoon();
      return;
    }
    _soon.cancel();
    _isUpdating = true;
    try {
      _show();
    } finally {
      _isUpdating = false;
    }
  }

  void _show() {
    if (!_editor.hasOpenText) return;
    final text = _editor.text;
    final frames = _editor.hasWidgetFocus ? _find() : const <Range, bool>{};
    if (frames.isEmpty && _shown.isEmpty) return;
    if (!_editor.hasOpenText || _editor.text != text) return;

    final hasOwnColor =
        _editor.services.themes.colorTheme.getColor(
          kEditorBracketMatchForeground,
        ) !=
        null;
    if (_areShown(frames) && hasOwnColor == _hasOwnColor) return;
    _hasOwnColor = hasOwnColor;
    _editor.changeDecorations((accessor) {
      final ids = accessor.deltaDecorations(
        [for (final (:id, isAtCursor: _) in _shown) id],
        [
          for (final MapEntry(key: range, value: isAtCursor) in frames.entries)
            ModelDeltaDecoration(
              range: range,
              options: _optionsOf(
                isAtCursor: isAtCursor,
                hasOwnColor: hasOwnColor,
              ),
            ),
        ],
      );
      _shown = [
        for (final (i, isAtCursor) in frames.values.indexed)
          (id: ids[i], isAtCursor: isAtCursor),
      ];
    });
  }

  _Frames _find() {
    final option = _editor.getOption(.matchBrackets);
    final selections = _editor.selections;
    if (option == .never || selections.length > _maxCursors) return const {};
    final CodeEditor(text: ITextModel(:versionId, bracketPairs: brackets)) =
        _editor;
    if (_found case final last?
        when last.versionId == versionId &&
            const ListEquality<Selection>().equals(
              last.selections,
              selections,
            )) {
      return last.frames;
    }
    final frames = findBracketFrames(
      brackets,
      selections,
      findsEnclosing: option == .always,
    );
    _found = brackets.hasTree
        ? null
        : (versionId: versionId, selections: selections, frames: frames);
    return frames;
  }

  /// The text can have moved them since they were shown.
  bool _areShown(_Frames frames) {
    if (frames.length != _shown.length) return false;
    for (final (:id, :isAtCursor) in _shown) {
      final range = _editor.text.getDecorationRange(id);
      if (range == null || frames[range] != isAtCursor) return false;
    }
    return true;
  }

  /// Without a color of its own a bracket keeps that of its level, and its line does not
  /// have to be laid out again for a frame.
  static ModelDecorationOptions _optionsOf({
    required bool isAtCursor,
    required bool hasOwnColor,
  }) => switch ((isAtCursor, hasOwnColor)) {
    (true, true) => _atCursorInColor,
    (true, false) => _atCursor,
    (false, true) => _aroundInColor,
    (false, false) => _around,
  };

  static final _atCursor = _options(isAtCursor: true, inColor: false);
  static final _atCursorInColor = _options(isAtCursor: true, inColor: true);
  static final _around = _options(isAtCursor: false, inColor: false);
  static final _aroundInColor = _options(isAtCursor: false, inColor: true);

  static ModelDecorationOptions _options({
    required bool isAtCursor,
    required bool inColor,
  }) => ModelDecorationOptions(
    description: isAtCursor
        ? 'bracket-match-overview'
        : 'bracket-match-no-overview',
    stickiness: .neverGrowsWhenTypingAtEdges,
    className: 'bracket-match',
    inlineClassName: inColor ? 'bracket-match-inline' : null,
    overviewRuler: isAtCursor
        ? const ModelDecorationOverviewRulerOptions(
            color: ThemeDecorationColor(
              kEditorOverviewRulerBracketMatchForeground,
            ),
          )
        : null,
  );
}

/// For all cursors together, the primary one first. Only a text without a tree needs that
/// long. Those that are left then only have the frames of a pair that is close.
const _kMaxDuration = Duration(milliseconds: 20);

/// The brackets of the pairs at those of [selections] that are empty, and with
/// [findsEnclosing] of those around them, each with whether a cursor is at its pair.
///
/// [stopwatch] is for a test, in place of one that begins now.
Map<Range, bool> findBracketFrames(
  IBracketPairsTextModelPart brackets,
  List<Selection> selections, {
  required bool findsEnclosing,
  Stopwatch? stopwatch,
}) {
  final clock = stopwatch ?? (Stopwatch()..start());
  final _Frames frames = {};
  for (final selection in selections) {
    if (!selection.isEmpty) continue;
    final position = selection.position;
    final maxDuration = _kMaxDuration - clock.elapsed;
    final found = findsEnclosing
        ? brackets.matchOrFindEnclosingBrackets(position, maxDuration)
        : switch (brackets.matchBracket(position, maxDuration)) {
            final pair? => (pair: pair, isAtPosition: true),
            null => null,
          };
    if (found case (pair: (final a, final b), :final isAtPosition)) {
      for (final range in [a, b]) {
        frames[range] = isAtPosition || (frames[range] ?? false);
      }
    }
  }
  return frames;
}
