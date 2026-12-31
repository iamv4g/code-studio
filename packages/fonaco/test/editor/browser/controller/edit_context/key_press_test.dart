import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide isWindows;
import 'package:fonaco/src/editor/browser/controller/edit_context/key_press.dart';

/// A keyboard on which [logicalKeysPressed] are held down.
class _Keyboard(@override final Set<LogicalKeyboardKey> logicalKeysPressed)
    extends HardwareKeyboard {
  @override
  bool isLogicalKeyPressed(LogicalKeyboardKey key) =>
      logicalKeysPressed.contains(key);
}

KeyMeaning _press(
  LogicalKeyboardKey key, {
  String? character,
  Set<LogicalKeyboardKey> held = const {},
  PhysicalKeyboardKey physicalKey = .keyA,
  bool isComposing = false,
  bool mayHaveControl = false,
  bool isWeb = false,
}) => meaningOf(
  KeyDownEvent(
    physicalKey: physicalKey,
    logicalKey: key,
    character: character,
    timeStamp: .zero,
  ),
  _Keyboard(held),
  mayHaveControl: mayHaveControl,
  isComposing: isComposing,
  isWeb: isWeb,
);

/// What has a command, or null.
KeyPress? _command(KeyMeaning meaning) => switch (meaning) {
  CommandKey(:final press) => press,
  _ => null,
};

void main() {
  void testOn(
    String name,
    Set<OperatingSystem> systems,
    void Function() body,
  ) => test(name, () {
    addTearDown(() => operatingSystem = .linux);
    for (final system in systems) {
      operatingSystem = system;
      body();
    }
  });

  const all = {...OperatingSystem.values};
  const others = {OperatingSystem.windows, OperatingSystem.linux};

  // Upstream: src/vs/base/test/browser/keyboardEvent.test.ts. The key that an
  // input method wants, KEY_IN_COMPOSITION, is one for the system alone.
  group('StandardKeyboardEvent', () {
    test('reports the pressed key when no composition is in progress', () {
      expect(_command(_press(.enter)), const KeyPress(.enter));
    });

    test('normalizes the key code to KEY_IN_COMPOSITION while composing', () {
      expect(_press(.enter, isComposing: true), isA<TextKey>());
    });

    test('normalizes modified keybindings while composing too', () {
      expect(
        _press(.enter, held: {.controlLeft}, isComposing: true),
        isA<TextKey>(),
      );
    });

    test('keeps matching KEY_IN_COMPOSITION while composing', () {
      // Windows names the key that the input method has taken so.
      for (final key in <LogicalKeyboardKey>[.process, .enter]) {
        expect(_press(key, isComposing: true), isA<TextKey>());
      }
    });

    test('resolves to a chord that matches no keybinding while composing', () {
      expect(_command(_press(.enter, isComposing: true)), isNull);
    });
  });

  testOn('what is beside the letters and digits is none', all, () {
    for (final id in [0x21, 0x24, 0x40, 0x5e, 0x7f, 0x110000]) {
      expect(_press(LogicalKeyboardKey(id)), isA<OtherKey>(), reason: '$id');
    }
    // Signs with Shift. Windows never names a key so.
    for (final (id, code) in const [
      (0x2b, KeyCode.equal),
      (0x3a, KeyCode.semicolon),
      (0x7b, KeyCode.bracketLeft),
    ]) {
      expect(
        _command(_press(LogicalKeyboardKey(id))),
        isWindows ? isNull : KeyPress(code, shift: true),
      );
    }
    // The signs beside them are no digit and no letter.
    for (final (id, code) in const [
      (0x2f, KeyCode.slash),
      (0x60, KeyCode.backquote),
    ]) {
      expect(_command(_press(LogicalKeyboardKey(id))), KeyPress(code));
    }
    // A letter that is not Latin is the key in its place, from the first one to
    // the last.
    for (final id in [0x80, 0x10ffff]) {
      expect(_command(_press(LogicalKeyboardKey(id))), const KeyPress(.keyA));
    }
  });

  testOn('letters and digits have commands and are typed', all, () {
    for (final (key, character, code)
        in <(LogicalKeyboardKey, String, KeyCode)>[
          (.keyA, 'a', .keyA),
          (.keyZ, 'z', .keyZ),
          (.digit0, '0', .digit0),
          (.digit9, '9', .digit9),
          (.space, ' ', .space),
        ]) {
      final meaning = _press(key, character: character) as CommandKey;
      expect(meaning.press, KeyPress(code));
      expect(meaning.typesText, isTrue);
    }
  });

  testOn('the modifiers are those of the system', {.macintosh}, () {
    expect(
      _command(_press(.keyA, held: {.metaLeft})),
      const KeyPress(.keyA, ctrlCmd: true),
    );
    expect(
      _command(_press(.keyA, held: {.controlRight, .shiftLeft})),
      const KeyPress(.keyA, winCtrl: true, shift: true),
    );
  });

  testOn('the modifiers are those of the other systems', others, () {
    expect(
      _command(_press(.keyA, held: {.controlLeft})),
      const KeyPress(.keyA, ctrlCmd: true),
    );
    expect(
      _command(_press(.keyA, held: {.metaLeft, .altLeft})),
      const KeyPress(.keyA, winCtrl: true, alt: true),
    );
  });

  testOn('a letter with Ctrl or Cmd is not typed', all, () {
    // Linux gives the letter also with Ctrl, macOS with Cmd.
    for (final held in <LogicalKeyboardKey>[.controlLeft, .metaLeft]) {
      final meaning = _press(.keyS, character: 's', held: {held}) as CommandKey;
      expect(meaning.typesText, isFalse);
    }
  });

  testOn('Alt with a letter types on a Mac', {.macintosh}, () {
    final meaning =
        _press(.keyA, character: 'å', held: {.altLeft}) as CommandKey;
    expect(meaning.press, const KeyPress(.keyA, alt: true));
    expect(meaning.typesText, isTrue);
  });

  testOn('AltGr on Windows is no command if it types', {.windows}, () {
    final held = <LogicalKeyboardKey>{.controlLeft, .altRight};
    expect(_press(.keyE, character: '€', held: held), isA<TextKey>());
    expect(
      _command(_press(.keyE, held: held)),
      const KeyPress(.keyE, ctrlCmd: true, alt: true),
    );
  });

  group('a Ctrl that may be held', () {
    testOn('is, for a letter or digit that types nothing', all, () {
      for (final (key, code) in <(LogicalKeyboardKey, KeyCode)>[
        (.keyV, .keyV),
        (.digit0, .digit0),
      ]) {
        final press = _command(_press(key, mayHaveControl: true))!;
        expect(press.key, code);
        expect(press.ctrlCmd || press.winCtrl, isTrue);
      }
    });

    testOn('is not, for a key that types', {.windows}, () {
      final meaning = _press(.keyV, character: 'v', mayHaveControl: true);
      expect(_command(meaning), const KeyPress(.keyV));
      expect((meaning as CommandKey).typesText, isTrue);
    });

    testOn('is not, for a key that never types', {.windows}, () {
      for (final (key, code) in <(LogicalKeyboardKey, KeyCode)>[
        (.backspace, .backspace),
        (.arrowLeft, .leftArrow),
      ]) {
        expect(_command(_press(key, mayHaveControl: true)), KeyPress(code));
      }
    });
  });

  // The rows that are said to be recorded are what Flutter's engine told on Windows
  // 11, from a program that sent keys without scan codes, or from UniKey.
  group('Ctrl without a place on Windows', () {
    const names = <String, LogicalKeyboardKey>{
      'Ctrl': .controlLeft,
      'CtrlR': .controlRight,
      'Alt': .altLeft,
      'Shift': .shiftLeft,
      'Back': .backspace,
      'Left': .arrowLeft,
      // The engine has no name for a Shift without a scan code.
      '?': LogicalKeyboardKey(0x1600000000),
      // The last key that is named by a character, and the first other one
      'last': LogicalKeyboardKey(0x10ffff),
      'other': LogicalKeyboardKey(0x110000),
    };

    /// Presses (+) and lets go (-) the keys of [row]. A key in brackets has a
    /// place of its own, and one with a ! is synthesized by the engine. Returns
    /// which of them have taken the place of Ctrl.
    List<String> replacements(String row) {
      final control = ControlWithoutPlace();
      final replacements = <String>[];
      for (final word in row.split(' ')) {
        final name = word.substring(1).replaceAll(RegExp('[()!]'), '');
        final key = names[name] ?? LogicalKeyboardKey(name.codeUnitAt(0));
        final physicalKey = PhysicalKeyboardKey(
          word.contains('(') ? key.keyId : 0x1600000000,
        );
        final create = word.startsWith('+') ? KeyDownEvent.new : KeyUpEvent.new;
        final event = create(
          physicalKey: physicalKey,
          logicalKey: key,
          timeStamp: .zero,
          synthesized: word.endsWith('!'),
        );
        expect(control.hear(event), isFalse);
        if (control.isReplacedBy(event)) {
          replacements.add(word);
        }
      }
      return replacements;
    }

    for (final (name, row, replaced) in [
      (
        'is replaced each time (recorded)',
        '+(q) -(q) +Ctrl -Ctrl! +x -x +Ctrl! -Ctrl! '
            '+(q) -(q) +Ctrl -Ctrl! +y -y +Ctrl! -Ctrl!',
        ['+x', '+y'],
      ),
      (
        'is replaced for each letter of UniKey, as in issue #266',
        '+(a) -(a) +(Back) -(Back) +Ctrl -Ctrl! +u -u +Ctrl! -Ctrl! '
            '+(d) -(d) +(Back) -(Back) +Ctrl -Ctrl! +v -v +Ctrl! -Ctrl!',
        ['+u', '+v'],
      ),
      (
        'is replaced for each letter once the engine knows Alt (recorded)',
        '+(q) -(q) +(a) -(a) +(Back) -(Back) +Ctrl -Alt! +Ctrl! -Alt! +u -Alt! '
            '+Ctrl! -Alt! +(d) -(d) +(Back) -(Back) +Ctrl -Alt! +Ctrl! -Alt! +v '
            '-Alt! +Ctrl! -Alt! +(Back) -(Back) +Ctrl -Alt! +Ctrl! -Alt! +w -Alt!',
        ['+u', '+v', '+w'],
      ),
      (
        'counts for no letter while Alt is held (recorded)',
        '+(q) -(q) +Alt -Ctrl! +Alt! -Alt! +Ctrl -Ctrl! +x -x +Ctrl! -Ctrl! +x '
            '-x +Ctrl! -Ctrl! +Alt! -Alt +Alt! -Ctrl!',
        <String>[],
      ),
      (
        'counts for no letter while Shift is held (recorded)',
        '+(q) -(q) +(Shift)! +? -Ctrl! +Ctrl -Alt! +Ctrl! -Alt! +x -Alt! +Ctrl! '
            '-Alt! +Ctrl! -Alt! +x -Alt! +Ctrl! -Alt! -(Shift)!',
        <String>[],
      ),
      (
        'counts again behind Alt',
        '+Alt -Ctrl! +Alt! -Alt! +Ctrl -Ctrl! +x -x +Ctrl! -Ctrl! +(q) -(q) '
            '+Ctrl -Alt! +Ctrl! -Alt! +v',
        ['+v'],
      ),
      // By reading: when many keys wait, the engine sees Alt let go too early.
      (
        'counts for no letter while Alt can be held',
        '+Alt -Alt! +Ctrl -Alt! +x -Alt! +Ctrl -Alt! +x',
        <String>[],
      ),
      (
        'counts for no letter while Alt is held behind it',
        '+Ctrl -Ctrl! +Alt -Alt! +x -x +Ctrl! -Ctrl! +x',
        <String>[],
      ),
      (
        'counts not yet while the engine finds Alt held',
        '+Alt! +(q) -(q) -Alt! +Ctrl -Ctrl! +x',
        <String>[],
      ),
      (
        'counts not yet for a key that the engine presses',
        '+Alt -Alt! +(Shift)! +Ctrl -Ctrl! +x',
        <String>[],
      ),
      ('is replaced on the right too', '+CtrlR -CtrlR! +v', ['+v']),
      (
        'is replaced for each letter while it is held',
        '+Ctrl -Ctrl! +a -a +Ctrl! -Ctrl! +c -c',
        ['+a', '+c'],
      ),
      (
        'is replaced though another key is let go',
        '+(s) +Ctrl -(s) -Ctrl! +v',
        ['+v'],
      ),
      (
        'is replaced though the key before was held',
        '+Back -Ctrl! +Ctrl -Ctrl! +u -Ctrl! +Back -Ctrl! +Ctrl -Ctrl! +v',
        ['+u', '+v'],
      ),
      (
        'is replaced by a key that has a name',
        '+Ctrl -Ctrl! +Left -Left',
        ['+Left'],
      ),
      (
        'counts behind a key that is named by its character',
        '+last -last +Ctrl -Ctrl! +v',
        ['+v'],
      ),
      (
        'counts for no letter behind a key without a name',
        '+other -other +Ctrl -Ctrl! +v',
        <String>[],
      ),
      ('is over when a key is pressed', '+Ctrl -Ctrl! +(s) +v', <String>[]),
      ('is over behind a letter', '+Ctrl -Ctrl! +a -a +b', ['+a']),
      ('has nothing to do with a key in its place', '+Ctrl +(v)', <String>[]),
      ('with a place is none', '+(Ctrl) -(Ctrl) +v', <String>[]),
      ('is needed', '+v -v +v', <String>[]),
    ]) {
      test(name, () => expect(replacements(row), replaced));
    }
  });

  testOn('Ctrl with Alt is a command elsewhere', {.linux}, () {
    expect(
      _command(_press(.keyE, character: 'e', held: {.controlLeft, .altLeft})),
      const KeyPress(.keyE, ctrlCmd: true, alt: true),
    );
  });

  testOn('Enter is typed unless a modifier asks for something else', all, () {
    for (final key in <LogicalKeyboardKey>[.enter, .numpadEnter]) {
      for (final (held, isTyped) in <(Set<LogicalKeyboardKey>, bool)>[
        ({}, true),
        ({.shiftLeft}, true),
        ({.controlLeft}, false),
        ({.metaLeft}, false),
        ({.altLeft}, false),
      ]) {
        final meaning = _press(key, character: '\r', held: held) as CommandKey;
        expect(meaning.press.key, KeyCode.enter);
        expect(meaning.typesText, isTyped, reason: '$held');
      }
    }
  });

  testOn('a control character is not typed', all, () {
    for (final (key, character) in <(LogicalKeyboardKey, String)>[
      (.backspace, '\b'),
      (.backspace, '\x7f'),
      (.tab, '\t'),
      (.escape, '\x1b'),
      (.arrowLeft, ''),
    ]) {
      final meaning = _press(key, character: character) as CommandKey;
      expect(meaning.typesText, isFalse);
    }
  });

  testOn('a text that comes with the key of a command is typed', all, () {
    expect(_press(.backspace, character: 'ệ'), isA<TextKey>());
    expect(_press(.arrowLeft, character: 'tiếng'), isA<TextKey>());
  });

  const numpad = <(LogicalKeyboardKey, KeyCode)>[
    (.numpad0, .insert),
    (.numpad1, .end),
    (.numpad2, .downArrow),
    (.numpad3, .pageDown),
    (.numpad4, .leftArrow),
    (.numpad6, .rightArrow),
    (.numpad7, .home),
    (.numpad8, .upArrow),
    (.numpad9, .pageUp),
    (.numpadDecimal, .delete),
  ];

  testOn('the number pad moves when it types nothing', others, () {
    for (final (key, code) in numpad) {
      expect(_command(_press(key)), KeyPress(code));
      expect(_press(key, character: '4'), isA<TextKey>());
    }
  });

  testOn('the number pad with Ctrl or Alt moves too', {.linux}, () {
    for (final (key, code) in numpad) {
      expect(
        _command(_press(key, held: {.controlLeft})),
        KeyPress(code, ctrlCmd: true),
      );
      // The engine names the character also with Ctrl.
      expect(
        _press(key, character: '4', held: {.controlLeft}),
        isA<OtherKey>(),
      );
      expect(_press(key, character: '4', held: {.altLeft}), isA<OtherKey>());
    }
  });

  testOn('Windows does not say what the number pad does', {.windows}, () {
    // Otherwise Ctrl and the decimal point could delete a word.
    for (final (key, _) in numpad) {
      expect(_press(key, held: {.controlLeft}), isA<OtherKey>());
      expect(_press(key, held: {.altLeft}), isA<OtherKey>());
    }
  });

  testOn('Alt with a letter is for the menus elsewhere', others, () {
    final meaning = _press(.keyF, character: 'f', held: {.altLeft});
    expect(_command(meaning), const KeyPress(.keyF, alt: true));
    expect((meaning as CommandKey).typesText, isFalse);
    expect(_press(.dollar, character: r'$', held: {.altLeft}), isA<OtherKey>());
    final plus = _press(.add, character: '+', held: {.altLeft});
    // Windows never names a key so.
    if (isWindows) {
      expect(plus, isA<OtherKey>());
    } else {
      expect(_command(plus), const KeyPress(.equal, alt: true, shift: true));
      expect((plus as CommandKey).typesText, isFalse);
    }
  });

  testOn('the number pad of a Mac always types', {.macintosh}, () {
    expect(_press(.numpad4, character: '4'), isA<TextKey>());
  });

  testOn('a letter that is not Latin counts by its place', all, () {
    // In a browser; the engines name the Latin letter themselves.
    expect(
      _command(
        _press(
          const LogicalKeyboardKey(0x44f),
          physicalKey: .keyZ,
          character: 'я',
          held: {.controlLeft, .metaLeft},
        ),
      )?.key,
      KeyCode.keyZ,
    );
    expect(
      _press(
        const LogicalKeyboardKey(0x436),
        physicalKey: .intlBackslash,
        character: 'ж',
      ),
      isA<TextKey>(),
    );
  });

  testOn('a modifier alone is told from other keys', all, () {
    for (final key in <LogicalKeyboardKey>[
      ...[.shiftLeft, .shiftRight, .controlLeft, .controlRight],
      ...[.altLeft, .altRight, .altGraph, .metaLeft, .metaRight],
      ...[.superKey, .fn],
    ]) {
      expect(_press(key), isA<JustModifier>());
    }
    expect(_press(.capsLock), isNot(isA<JustModifier>()));
  });

  testOn('other keys mean nothing', all, () {
    for (final key in <LogicalKeyboardKey>[
      .shiftLeft,
      .capsLock,
      .audioVolumeUp,
      .process,
    ]) {
      expect(_press(key), isA<OtherKey>());
    }
    expect(_press(.dollar, character: r'$'), isA<TextKey>());
    expect(
      _press(.dollar, character: r'$', held: {.controlLeft}),
      isA<OtherKey>(),
    );
  });

  /// A key with Ctrl, or Cmd on a Mac, and what it can be a command for.
  List<KeyPress> withCtrl(
    LogicalKeyboardKey key,
    PhysicalKeyboardKey physicalKey, {
    String? character,
    bool shift = false,
    bool alt = false,
    bool isWeb = false,
  }) => switch (_press(
    key,
    isWeb: isWeb,
    physicalKey: physicalKey,
    character: character,
    held: {
      operatingSystem == .macintosh ? .metaLeft : .controlLeft,
      if (shift) .shiftLeft,
      if (alt) .altLeft,
    },
  )) {
    CommandKey(:final press, :final otherPress, typesText: false) => [
      press,
      ?otherPress,
    ],
    _ => [],
  };

  group('a sign', () {
    const signs = <(LogicalKeyboardKey, PhysicalKeyboardKey, KeyCode)>[
      (.bracketLeft, .bracketLeft, .bracketLeft),
      (.bracketRight, .bracketRight, .bracketRight),
      (.slash, .slash, .slash),
      (.backslash, .backslash, .backslash),
      (.semicolon, .semicolon, .semicolon),
      (.quoteSingle, .quote, .quote),
      (.comma, .comma, .comma),
      (.period, .period, .period),
      (.minus, .minus, .minus),
      (.equal, .equal, .equal),
      (.backquote, .backquote, .backquote),
    ];

    testOn('is a command and is typed', all, () {
      for (var (key, place, code) in signs) {
        final character = key.keyLabel;
        if (isWindows && code == .quote) key = .quote;
        expect(withCtrl(key, place), [KeyPress(code, ctrlCmd: true)]);
        final typed =
            _press(key, physicalKey: place, character: character) as CommandKey;
        expect(typed.press, KeyPress(code));
        expect(typed.typesText, isTrue);
      }
    });

    testOn('has its Shift on an American keyboard', all, () {
      expect(
        // Windows does not say what the key types.
        withCtrl(
          isWindows ? .bracketLeft : .braceLeft,
          .bracketLeft,
          character: isWindows ? null : '{',
          shift: true,
        ),
        const [KeyPress(.bracketLeft, ctrlCmd: true, shift: true)],
      );
    });

    testOn('is where the layout has it', all, () {
      // The minus of a German keyboard is in the place of the slash.
      expect(
        withCtrl(.minus, .slash, character: isWindows ? null : '-'),
        const [KeyPress(.minus, ctrlCmd: true)],
      );
    });

    testOn(
      'can need Shift, which is not for the command then',
      {.macintosh, .linux},
      () {
        // The slash of a German keyboard, as the engines name it and as a browser can.
        expect(withCtrl(.digit7, .digit7, character: '/', shift: true), const [
          KeyPress(.digit7, ctrlCmd: true, shift: true),
          KeyPress(.slash, ctrlCmd: true),
        ]);
        expect(withCtrl(.slash, .digit7, character: '/', shift: true), const [
          KeyPress(.slash, ctrlCmd: true),
        ]);
      },
    );

    testOn(
      'that needs Shift on an American keyboard has it everywhere',
      {.macintosh, .linux},
      () {
        for (final (key, _, code) in signs) {
          const shifted = {
            ...{'[': '{', ']': '}', '/': '?', r'\': '|', ';': ':', "'": '"'},
            ...{',': '<', '.': '>', '-': '_', '=': '+', '`': '~'},
          };
          final character = shifted[key.keyLabel]!;
          final named = LogicalKeyboardKey(character.codeUnitAt(0));
          final press = [KeyPress(code, ctrlCmd: true, shift: true)];
          final PhysicalKeyboardKey place = code == .slash ? .minus : .slash;
          // A key that types it alone, as the plus of a German keyboard, in the place
          // of another sign.
          expect(withCtrl(named, place, character: character), press);
          expect(
            withCtrl(named, place, character: character, shift: true),
            press,
          );
          // The key of a digit.
          expect(
            withCtrl(.digit1, .digit1, character: character, shift: true),
            [const KeyPress(.digit1, ctrlCmd: true, shift: true), ...press],
          );
        }
      },
    );

    testOn('is no other character of ASCII', {.macintosh, .linux}, () {
      // Of a French keyboard, and one of a Spanish.
      for (final character in [r'$', ')', '*', '!', '^', '@']) {
        final key = LogicalKeyboardKey(character.codeUnitAt(0));
        expect(withCtrl(key, .bracketRight, character: character), isEmpty);
      }
      // What Unicode has behind them says nothing, so that the place counts.
      expect(withCtrl(const LogicalKeyboardKey(0x7f), .bracketRight), const [
        KeyPress(.bracketRight, ctrlCmd: true),
      ]);
    });

    testOn('is what a key types only if its name is a character', all, () {
      // The names behind the last character of Unicode are those of other keys.
      List<KeyPress> typed(int id) => withCtrl(
        LogicalKeyboardKey(id),
        .numpadDivide,
        character: ';',
        isWeb: true,
      );
      expect(typed(0x10ffff), const [KeyPress(.semicolon, ctrlCmd: true)]);
      expect(typed(0x110000), isEmpty);
    });

    testOn('is not on the key of a digit in Windows', {.windows}, () {
      expect(withCtrl(.digit7, .digit7, shift: true), const [
        KeyPress(.digit7, ctrlCmd: true, shift: true),
      ]);
    });

    testOn('that needs Alt on a Mac is none', {.macintosh}, () {
      expect(withCtrl(.digit5, .digit5, character: '[', alt: true), const [
        KeyPress(.digit5, ctrlCmd: true, alt: true),
      ]);
    });

    testOn(
      'that a layout does not have is in its American place',
      {.macintosh, .linux},
      () {
        for (final (key, character, shift)
            in <(LogicalKeyboardKey, String, bool)>[
              // Of a German keyboard.
              (const LogicalKeyboardKey(0xfc), 'ü', false),
              (const LogicalKeyboardKey(0xdc), 'Ü', true),
              // Of a Russian one: in a browser, and as the engines name it.
              (const LogicalKeyboardKey(0x445), 'х', false),
              (.bracketLeft, 'х', false),
              (.bracketLeft, 'Х', true),
            ]) {
          expect(
            withCtrl(key, .bracketLeft, character: character, shift: shift),
            [KeyPress(.bracketLeft, ctrlCmd: true, shift: shift)],
          );
          final typed = _press(
            key,
            physicalKey: .bracketLeft,
            character: character,
          );
          expect((typed as CommandKey).typesText, isTrue);
        }
        // The engines name this one by what it types with Shift.
        for (final shift in [false, true]) {
          expect(
            withCtrl(
              .quote,
              .quote,
              character: shift ? 'Э' : 'э',
              shift: shift,
            ),
            [KeyPress(.quote, ctrlCmd: true, shift: shift)],
          );
        }
      },
    );

    testOn('takes no key from a letter or a digit', all, () {
      // The M of a French keyboard, and the Z of one for Dvorak.
      expect(withCtrl(.keyM, .semicolon, character: 'm'), const [
        KeyPress(.keyM, ctrlCmd: true),
      ]);
      expect(withCtrl(.keyZ, .slash, character: 'z'), const [
        KeyPress(.keyZ, ctrlCmd: true),
      ]);
      expect(withCtrl(.digit6, .digit6, character: '6'), const [
        KeyPress(.digit6, ctrlCmd: true),
      ]);
    });

    testOn('is not on the number pad', all, () {
      for (final (key, character) in <(LogicalKeyboardKey, String)>[
        (.numpadDivide, '/'),
        (.numpadMultiply, '*'),
        (.numpadSubtract, '-'),
        (.numpadAdd, '+'),
        (.numpadEqual, '='),
      ]) {
        for (final isWeb in [false, true]) {
          expect(
            withCtrl(key, .numpadDivide, character: character, isWeb: isWeb),
            isEmpty,
          );
        }
      }
      // As the engine for Linux names it.
      expect(withCtrl(.period, .numpadDecimal, character: '.'), isEmpty);
    });

    testOn('has its Shift in a browser on Windows too', {.windows}, () {
      expect(
        withCtrl(
          .braceLeft,
          .bracketLeft,
          character: '{',
          shift: true,
          isWeb: true,
        ),
        const [KeyPress(.bracketLeft, ctrlCmd: true, shift: true)],
      );
      expect(
        withCtrl(.slash, .digit7, character: '/', shift: true, isWeb: true),
        const [KeyPress(.slash, ctrlCmd: true)],
      );
    });

    testOn('is no part of a longer text', all, () {
      final meaning = _press(.keyA, character: '/a') as CommandKey;
      expect(meaning.otherPress, isNull);
    });

    testOn('with AltGr is typed', {.windows}, () {
      // Ctrl and Alt, on the key of a German 8.
      expect(
        _press(.digit8, character: '[', held: {.controlLeft, .altRight}),
        isA<TextKey>(),
      );
    });
  });

  testOn('keys with a name are known', all, () {
    for (final (key, code) in <(LogicalKeyboardKey, KeyCode)>[
      (.arrowLeft, .leftArrow),
      (.arrowRight, .rightArrow),
      (.arrowUp, .upArrow),
      (.arrowDown, .downArrow),
      (.home, .home),
      (.end, .end),
      (.pageUp, .pageUp),
      (.pageDown, .pageDown),
      (.backspace, .backspace),
      (.delete, .delete),
      (.insert, .insert),
      (.tab, .tab),
      (.escape, .escape),
      (.f1, .f1),
      (.f2, .f2),
      (.f3, .f3),
      (.f4, .f4),
      (.f5, .f5),
      (.f6, .f6),
      (.f7, .f7),
      (.f8, .f8),
      (.f9, .f9),
      (.f10, .f10),
      (.f11, .f11),
      (.f12, .f12),
    ]) {
      expect(_command(_press(key)), KeyPress(code));
    }
  });
}
