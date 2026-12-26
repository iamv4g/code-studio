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

T _oneOf<T>(Rng rng, List<T> values) => values[rng.below(values.length)];

/// `ctrlCmd` is Cmd on macOS and Ctrl elsewhere, `winCtrl` the other of the two.
Map<String, Object?> _key(Rng rng, {required bool isMac}) {
  Map<String, Object?> key(String code, [List<String> modifiers = const []]) =>
      {'code': code, 'modifiers': modifiers};
  switch (rng.below(isMac ? 14 : 12)) {
    case < 5:
      final code = _oneOf(rng, _movingKeys);
      final modifiers = _oneOf(rng, _modifiers);
      // Elsewhere it only scrolls, which the port does not have yet.
      return !isMac &&
              const ['ArrowUp', 'ArrowDown'].contains(code) &&
              modifiers.length == 1 &&
              modifiers.single == 'ctrlCmd'
          ? key(code)
          : key(code, modifiers);
    case 5:
      return key(
        _oneOf(rng, const ['PageUp', 'PageDown']),
        _oneOf(rng, const [
          <String>[],
          ['shift'],
          ['ctrlCmd', 'alt', 'shift'],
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
        {
          'keys': [
            for (var n = 1 + rng.below(3); n > 0; n--)
              if (rng.below(3) == 0)
                {'text': _oneOf(rng, _texts)}
              else
                _key(rng, isMac: isMac),
          ],
        },
    ],
  };
}
