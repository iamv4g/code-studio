/// The inputs with which the keys are compared with VS Code.
library;

import 'scenario.dart';
import 'view_inputs.dart';

const _movingKeys = [
  'ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Home', 'End', //
];
const _modifiers = [
  <String>[], <String>[], <String>[],
  ['shift'], ['shift'],
  ['ctrlCmd'], ['ctrlCmd', 'shift'],
  ['alt'], ['alt', 'shift'],
  ['ctrlCmd', 'alt', 'shift'], //
];
const _emacsKeys = [
  'KeyA', 'KeyB', 'KeyD', 'KeyE', 'KeyF', 'KeyH', 'KeyN', 'KeyO', 'KeyP', //
];

/// What is typed: with one key, or as an input method gives a text. All of it is
/// in the font of the comparison.
const _texts = [
  'a', 'b', ' ', '.', '(', ')', '[', '{', '}', '"', "'", '\n', '\n', //
  'é', 'ß', 'tiếng Việt', 'ở ',
];

/// What an input method shows one after the other for a word.
const _words = [
  ['t', 'ti', 'tie', 'tiê', 'tiên', 'tiêng', 'tiếng'],
  ['d', 'đ', 'đo', 'đơ', 'đời'],
  ['´', 'é'],
  ['a', 'ab', 'a', ''],
  ['x', 'xin chào', 'xin'],
  ['(', '(a'],
];

/// What another program puts in the clipboard.
const _copiedTexts = [
  'a', 'one\ntwo', 'one\r\ntwo\r\n', '\n', '(a\n  b)\nc', 'tiếng Việt', //
];

/// Copies, cuts or pastes.
Map<String, Object?> _clipboardKey(Rng rng) {
  final action = _oneOf(rng, const ['copy', 'cut', 'paste', 'paste']);
  return {
    'clipboard': action,
    if (action == 'paste' && rng.below(4) == 0)
      'text': _oneOf(rng, _copiedTexts),
  };
}

/// The steps in which a text is composed. It is compared before the end too.
List<Map<String, Object?>> _compositionSteps(Rng rng) {
  final word = _oneOf(rng, _words);
  final last = word.last;
  final committed = last.isEmpty ? 'a' : last;
  final keys = <Map<String, Object?>>[
    for (final text in word) ...[
      {
        'compose': text,
        // Mostly the cursor is at the end. Some languages choose a part, or let it
        // move in the text.
        'selected': switch (rng.below(6)) {
          0 => [rng.below(text.length + 1), text.length],
          1 => List.filled(2, rng.below(text.length + 1)),
          _ => [text.length, text.length],
        },
      },
      // Another part of the same text is chosen.
      if (text.isNotEmpty && rng.below(4) == 0)
        {
          'compose': text,
          'selected': [0, 1 + rng.below(text.length)],
        },
      // Or only the cursor moves in it.
      if (text.isNotEmpty && rng.below(4) == 0)
        {
          'compose': text,
          'selected': List.filled(2, rng.below(text.length + 1)),
        },
    ],
  ];
  return [
    {'keys': keys},
    {
      'keys': [
        {'commit': rng.below(4) == 0 ? '$committed ' : committed},
      ],
    },
    // Where the cursors are then is what the step for undo has kept.
    if (rng.below(3) == 0)
      for (final modifiers in const [
        ['ctrlCmd'],
        ['ctrlCmd', 'shift'],
      ])
        {
          'keys': [
            {'code': 'KeyZ', 'modifiers': modifiers},
          ],
        },
  ];
}

/// How many results of [input] can be compared: all, or those before the first
/// text that is composed while another cursor stands before the first one in its
/// line.
///
/// VS Code changes other text then. The input method counts from the begin of the
/// line, and what was typed at the other cursor has moved that.
int comparableResults(
  Map<String, Object?> input,
  List<Map<String, Object?>> results,
) {
  final steps = (input['steps']! as List<Object?>).cast<Map<String, Object?>>();
  // The first result is the one before all steps.
  for (final (index, step) in steps.indexed) {
    if (index < results.length &&
        step['keys'] is List<Object?> &&
        (step['keys']! as List<Object?>).any(
          (key) => key is Map && key.containsKey('compose'),
        )) {
      final [first, ...others] = [
        for (final it in results[index]['selections']! as List<Object?>)
          (it! as List<Object?>).cast<int>(),
      ];
      final (start: (line, column), end: _) = _placesOf(first);
      if (others
          .map(_placesOf)
          .any(
            (it) =>
                it.end.$1 == line &&
                (it.start.$1 < line || it.start.$2 < column),
          )) {
        return index + 1;
      }
    }
  }
  return results.length;
}

/// What a result of the view tells of the text itself, and of the mouse on it.
const _inTheText = [
  ...['lines', 'backgrounds', 'decorations', 'whitespace', 'guides'],
  ...['cursors', 'places', 'mouse', 'targets', 'ruler'],
];

/// Leaves out of [results] what is seen of the text when the margin takes all of the
/// editor, and more. Returns in how many that was so.
///
/// VS Code gives the text a width below zero then, which the browser does not take:
/// the text keeps the width that it had, beside the editor, where nobody sees it.
int leaveOutHiddenText(List<Map<String, Object?>> results) {
  final hidden = [
    for (final it in results)
      if ((it['contentWidth']! as num) < 0) it,
  ];
  for (final result in hidden) {
    _inTheText.forEach(result.remove);
  }
  return hidden.length;
}

({(int line, int column) start, (int line, int column) end}) _placesOf(
  List<int> selection,
) {
  final [startLine, startColumn, line, column] = selection;
  final (a, b) = ((startLine, startColumn), (line, column));
  return startLine < line || startLine == line && startColumn < column
      ? (start: a, end: b)
      : (start: b, end: a);
}

T _oneOf<T>(Rng rng, List<T> values) => values[rng.below(values.length)];

/// `ctrlCmd` is Cmd on macOS and Ctrl elsewhere, `winCtrl` the other of the two.
Map<String, Object?> _key(Rng rng, {required bool isMac}) {
  Map<String, Object?> key(String code, [List<String> modifiers = const []]) =>
      {'code': code, 'modifiers': modifiers};
  switch (rng.below(isMac ? 14 : 12)) {
    case < 5:
      return key(_oneOf(rng, _movingKeys), _oneOf(rng, _modifiers));
    case 5:
      return key(
        _oneOf(rng, const ['PageUp', 'PageDown']),
        _oneOf(rng, [
          <String>[],
          const ['shift'],
          const ['ctrlCmd', 'alt', 'shift'],
          // These only scroll, by a page and by a line.
          [isMac ? 'ctrlCmd' : 'alt'],
          if (isMac) const ['winCtrl'],
        ]),
      );
    case 6 || 7:
      // Shift with Delete cuts.
      final code = _oneOf(rng, const ['Backspace', 'Backspace', 'Delete']);
      return key(
        code,
        _oneOf(rng, [
          <String>[],
          <String>[],
          if (code == 'Backspace') ['shift'],
          [isMac ? 'alt' : 'ctrlCmd'],
          if (isMac) ['winCtrl'],
        ]),
      );
    case 8:
      return key(
        'Tab',
        _oneOf(rng, const [
          <String>[],
          ['shift'],
        ]),
      );
    case 9:
      return key(
        'Escape',
        _oneOf(rng, const [
          <String>[],
          ['shift'],
        ]),
      );
    case 10:
      return key(
        'KeyZ',
        _oneOf(rng, const [
          ['ctrlCmd'],
          ['ctrlCmd', 'shift'],
        ]),
      );
    case 11:
      return rng.below(4) == 0
          ? key('KeyA', ['ctrlCmd'])
          : key('ArrowDown', ['ctrlCmd', 'alt', 'shift']);
    default:
      final code = _oneOf(rng, _emacsKeys);
      return key(code, [
        'winCtrl',
        if (const ['KeyA', 'KeyE'].contains(code) && rng.below(2) == 0) 'shift',
      ]);
  }
}

/// An editor of [createViewInput] with the focus, some selections, and keys and
/// texts that are typed.
Map<String, Object?> createKeyInput(Rng rng, {required bool isMac}) {
  final input = createViewInput(rng);
  // No selection may end between a letter and its accent.
  final text = (input['text']! as String).replaceAll('e\u0301', 'é');
  final lines = text.split('\n');
  List<int> place() {
    final line = rng.below(lines.length < 6 ? lines.length : 6);
    return [line + 1, 1 + rng.below(lines[line].length + 1)];
  }

  return {
    ...input,
    'text': text,
    'options': {
      ...input['options']! as Map<String, Object?>,
      if (rng.below(5) == 0) 'emptySelectionClipboard': false,
      if (rng.below(4) == 0) 'multiCursorPaste': 'full',
    },
    'places': <Object?>[],
    'steps': [
      {'focus': true},
      {
        'select': [
          for (var n = _oneOf(rng, const [1, 1, 2, 3]); n > 0; n--)
            if (place() case final start)
              [...start, ...rng.below(3) > 0 ? start : place()],
        ],
      },
      for (var i = 0; i < 8; i++)
        if (rng.below(4) == 0)
          ..._compositionSteps(rng)
        else
          {
            'keys': [
              for (var n = 1 + rng.below(3); n > 0; n--)
                if (rng.below(3) == 0)
                  {'text': _oneOf(rng, _texts)}
                else if (rng.below(4) == 0)
                  _clipboardKey(rng)
                else
                  _key(rng, isMac: isMac),
            ],
          },
    ],
  };
}
