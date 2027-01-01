import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_model.dart';

import '../scenario.dart';
import 'code_editor.dart' show createEditorServices, editorTextOptions;
import 'cursors.dart' show describeSelection;

/// Covers the search in a text: its marks, what is told of them, the way from one match
/// to another and the replacements, while the text, the cursors and what to search for
/// change.
class FindModelScenario extends Scenario {
  const FindModelScenario();

  static const words = [
    ...['foo', 'Foo', 'FOO', 'foobar', 'a', 'aa', 'aaa', ' ', ' ', '(', '\t'],
    ...['ế', '😀', 'bar', '\n', '\n', '\n', '\n\n'],
  ];

  static const _plain = [
    ...['foo', 'a', 'aa', 'oo', 'bar', ' ', 'x', 'ế', '😀', 'foo\n', '\n'],
    ...['Foo', '\nfoo', '(', r'\n', ''],
  ];

  static const _regexes = [
    ...['^', r'$', r'^$', '.*', r'^.*$', r'\n', r'o\n', r'\n+', '[a-z]+'],
    ...['(f)(o+)', '(?=a)', 'a|^', '(a)|(b)', '(', r'\s*', 'x*', r'\bfoo\b'],
    ...['foo', 'a', r'^\s', r'^a', r'a$', r'(?<=a)a', r'[^]*?o', '.', '(?:)'],
  ];

  static const _replacements = [
    ...['', 'x', 'foo', 'aa', 'a\nb', '\n', r'$1', r'<$&>', r'$1\n$2', 'Bar'],
  ];

  @override
  String get name => 'findModel';

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    // So many matches that not all of them are marked.
    final isLarge = rng.below(400) == 0;
    String someWords(int max) =>
        [for (var i = rng.below(max); i > 0; i--) pick(words)].join();

    Map<String, Object?> change() => generateChange(rng, isLarge: isLarge);

    return {
      'text': isLarge
          ? List.filled(
              190 + rng.below(20),
              pick(const ['ab', 'a ']) * 105,
            ).join('\n')
          : someWords(20),
      'isWindows': rng.below(6) == 0,
      'settings': {
        if (rng.below(8) == 0) 'readOnly': true,
        if (rng.below(8) == 0) 'find': {'cursorMoveOnType': false},
        if (rng.below(8) == 0) 'multiCursorLimit': 3,
      },
      'start': change(),
      'steps': [
        for (var i = 1 + rng.below(isLarge ? 5 : 12); i > 0; i--)
          switch (rng.below(20)) {
            < 4 => ['change', change(), rng.below(3) > 0],
            < 7 => ['next'],
            < 9 => ['previous'],
            < 12 => ['replace'],
            12 => ['replaceAll'],
            13 => ['selectAll'],
            14 => ['go', rng.below(6)],
            15 => [
              'select',
              [
                for (var i = 1 + rng.below(2); i > 0; i--)
                  generateRange(rng, isLarge ? 200 : 6),
              ],
              rng.below(2) == 0,
            ],
            16 => [
              'type',
              pick(const ['a', 'foo', 'x', '\n']),
            ],
            17 => ['edit', generateRange(rng, isLarge ? 200 : 6), someWords(4)],
            18 => rng.below(3) == 0 ? ['set', someWords(12)] : ['undo'],
            _ => ['wait'],
          },
      ],
    };
  }

  /// What the user does in the box, or an application with the state.
  static Map<String, Object?> generateChange(Rng rng, {bool isLarge = false}) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    final isRegex = rng.below(2) == 0;
    return {
      if (rng.below(3) > 0) ...{
        'searchString': isLarge
            ? pick(const ['a', 'A', 'ab'])
            : pick(isRegex ? _regexes : _plain),
        'isRegex': isRegex,
      },
      if (rng.below(3) == 0) 'replaceString': pick(_replacements),
      if (rng.below(6) == 0) 'isReplaceRevealed': rng.below(2) == 0,
      if (rng.below(5) == 0) 'wholeWord': rng.below(2) == 0,
      if (rng.below(5) == 0) 'matchCase': rng.below(2) == 0,
      if (rng.below(5) == 0) 'preserveCase': rng.below(2) == 0,
      if (rng.below(12) == 0) 'matchCaseOverride': rng.below(2) == 0,
      if (rng.below(12) == 0) 'isRegexOverride': rng.below(2) == 0,
      if (rng.below(12) == 0) 'wholeWordOverride': rng.below(2) == 0,
      if (rng.below(6) == 0) 'loop': rng.below(2) == 0,
      if (rng.below(4) == 0)
        'searchScope': [
          for (var i = rng.below(3); i > 0; i--)
            generateRange(rng, isLarge ? 200 : 6),
        ],
    };
  }

  static List<int> generateRange(Rng rng, int lines) => [
    1 + rng.below(lines),
    1 + rng.below(6),
    1 + rng.below(lines),
    1 + rng.below(6),
  ];

  @override
  Object? run(Object? input) => runWithTimers(
    (timers) => _Run(input! as Map<String, Object?>, timers).run(),
  );
}

/// The timers and microtasks that wait. Nothing runs by itself.
class PendingWork() {
  final List<_Timer> _timers = [];
  final List<void Function()> _microtasks = [];

  void runMicrotasks() {
    while (_microtasks.isNotEmpty) {
      _microtasks.removeAt(0)();
    }
  }

  void runTimers() {
    for (final timer in _timers.toList()) {
      timer.fire();
    }
    _timers.clear();
  }

  /// Also those that they start.
  void runAllTimers() {
    while (_timers.isNotEmpty) {
      _timers.removeAt(0).fire();
    }
  }

  /// Runs all that waits, also what comes to wait meanwhile.
  void finish() {
    runMicrotasks();
    while (_timers.isNotEmpty) {
      final timers = _timers.toList();
      _timers.clear();
      for (final timer in timers) {
        timer.fire();
        runMicrotasks();
      }
    }
  }
}

T runWithTimers<T>(T Function(PendingWork work) run) {
  final work = PendingWork();
  return runZoned(
    () => run(work),
    zoneSpecification: ZoneSpecification(
      scheduleMicrotask: (_, _, _, callback) => work._microtasks.add(callback),
      createTimer: (_, _, _, _, callback) {
        final timer = _Timer(callback);
        work._timers.add(timer);
        return timer;
      },
    ),
  );
}

class _Timer(final void Function() _callback) implements Timer {
  @override
  bool isActive = true;

  void fire() {
    if (!isActive) return;
    isActive = false;
    _callback();
  }

  @override
  void cancel() => isActive = false;

  @override
  int get tick => 0;
}

class _Run(final Map<String, Object?> _input, final PendingWork _work) {
  final _store = DisposableStore();
  final List<Object?> _log = [];
  late final EditorServices _services = _store.add(
    createEditorServices(_store, []),
  );
  late final ITextModel _text = _services.createText(
    _input['text']! as String,
    options: editorTextOptions,
  );
  late final _editor = CodeEditor(
    _services,
    text: _text,
    options: .fromJson(_input['settings']! as Map<String, Object?>),
  );
  final _state = FindReplaceState();

  Object? run() {
    if (_input['isWindows']! as bool) _text.setEol(.crlf);
    _editor.configuration.environment = const EditorEnvironment(
      width: 100,
      height: 100,
    );
    _editor.viewModel.hasFocus = true;
    _store.add(logChanges(_state, _log));
    changeState(_state, _text, _input['start'], moveCursor: false);
    final model = FindModel(_editor, _state);
    final result = [
      _describe(),
      for (final step in _input['steps']! as List<Object?>) ...[
        () {
          _do(model, step! as List<Object?>);
          return _describe();
        }(),
      ],
    ];
    model.dispose();
    result.add(_describe());
    _editor.dispose();
    _text.dispose();
    _state.dispose();
    _store.dispose();
    return result;
  }

  void _do(FindModel model, List<Object?> step) {
    switch (step) {
      case ['next']:
        model.moveToNextMatch();
      case ['previous']:
        model.moveToPrevMatch();
      case ['replace']:
        model.replace();
      case ['replaceAll']:
        model.replaceAll();
      case ['selectAll']:
        model.selectAllMatches();
      case ['go', final int index]:
        model.moveToMatch(index);
      default:
        doFindStep(_editor, _state, _work, step);
    }
  }

  Object? _describe() => describeFind(_editor, _state, _log);
}

Range toRange(Object? json) {
  final [line, column, endLine, endColumn] = (json! as List<Object?>)
      .cast<int>();
  return Range(line, column, endLine, endColumn);
}

List<Range> toRanges(Object? json) =>
    (json! as List<Object?>).map(toRange).toList();

void changeState(
  FindReplaceState state,
  ITextModel text,
  Object? json, {
  required bool moveCursor,
}) {
  json as Map<String, Object?>;
  state.change(
    searchString: json['searchString'] as String?,
    replaceString: json['replaceString'] as String?,
    isReplaceRevealed: json['isReplaceRevealed'] as bool?,
    isRegex: json['isRegex'] as bool?,
    isRegexOverride: json['isRegexOverride'] as bool?,
    wholeWord: json['wholeWord'] as bool?,
    wholeWordOverride: json['wholeWordOverride'] as bool?,
    matchCase: json['matchCase'] as bool?,
    matchCaseOverride: json['matchCaseOverride'] as bool?,
    preserveCase: json['preserveCase'] as bool?,
    searchScope: switch (json['searchScope']) {
      null => null,
      final scopes => toRanges(scopes).map(text.validateRange).toList(),
    },
    loop: json['loop'] as bool?,
    moveCursor: moveCursor,
  );
}

/// What can happen to the text, the cursors and the state.
void doFindStep(
  CodeEditor editor,
  FindReplaceState state,
  PendingWork work,
  List<Object?> step,
) {
  final text = editor.text;
  switch (step) {
    case ['change', final change, final bool moveCursor]:
      changeState(state, text, change, moveCursor: moveCursor);
    case ['select', final selections, final bool isExplicit]:
      editor.setSelections([
        for (final range in toRanges(selections).map(text.validateRange))
          .fromPositions(range.startPosition, range.endPosition),
      ], reason: isExplicit ? .explicit : .notSet);
    case ['type', final String typed]:
      editor.type(typed);
    case ['edit', final range, final String replacement]:
      text.applyEdits([
        .new(range: text.validateRange(toRange(range)), text: replacement),
      ]);
    case ['set', final String value]:
      text.setValue(value);
    case ['undo']:
      text.undo();
    case ['wait']:
      work.runTimers();
  }
}

IDisposable logChanges(FindReplaceState state, List<Object?> log) =>
    state.onDidChange.listen(
      (event) => log.add(
        [
          for (final part in event.parts) part.name,
          event.moveCursor,
          event.updateHistory,
        ]..sort((a, b) => '$a'.compareTo('$b')),
      ),
    );

/// What the user sees, and what was written into [log] since the last time.
Object? describeFind(
  CodeEditor editor,
  FindReplaceState state,
  List<Object?> log,
) {
  final said = [...log];
  log.clear();
  final text = editor.text;
  return [
    said,
    state.matchesPosition,
    state.matchesCount,
    '${state.currentMatch}',
    state.canNavigateBack,
    state.canNavigateForward,
    editor.selections.map(describeSelection).toList(),
    text.getValue(),
    [
      for (final ModelDecoration(:range, :options) in text.getAllDecorations())
        if (options.description.contains('find'))
          // The one that the cursor left keeps its look of a few matches upstream.
          '${options.description.replaceFirst('-no-overview', '')} $range',
    ]..sort(),
  ];
}
