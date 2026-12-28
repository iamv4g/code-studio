import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
    for (final id in [0x2f, 0x3a, 0x60, 0x7b, 0x7f, 0x110000]) {
      expect(_press(LogicalKeyboardKey(id)), isA<OtherKey>(), reason: '$id');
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

  group('Ctrl without a place on Windows', () {
    const place = PhysicalKeyboardKey(0x1600000000);
    // The engine has no name for it.
    const shift = LogicalKeyboardKey(0x1600000000);
    KeyEvent down(
      LogicalKeyboardKey key, {
      PhysicalKeyboardKey at = place,
      bool synthesized = false,
    }) => KeyDownEvent(
      physicalKey: at,
      logicalKey: key,
      timeStamp: .zero,
      synthesized: synthesized,
    );
    KeyEvent up(
      LogicalKeyboardKey key, {
      PhysicalKeyboardKey at = place,
      bool synthesized = true,
    }) => KeyUpEvent(
      physicalKey: at,
      logicalKey: key,
      timeStamp: .zero,
      synthesized: synthesized,
    );
    List<KeyEvent> tap(
      LogicalKeyboardKey key, {
      PhysicalKeyboardKey at = place,
    }) => [down(key, at: at), up(key, at: at, synthesized: false)];
    final pressed = [down(.controlLeft), up(.controlLeft)];
    // The engine finds it held.
    final pressedByEngine = [
      down(.controlLeft, synthesized: true),
      up(.controlLeft),
    ];

    /// Of [events] only those at [replaced] have taken the place of Ctrl.
    void testRow(
      String name,
      List<KeyEvent> events, {
      Set<int> replaced = const {},
    }) => test(name, () {
      final control = ControlWithoutPlace();
      expect({
        for (final (index, event) in events.indexed)
          if (control.isReplacedBy(event)) index,
      }, replaced);
    });

    for (final control in <LogicalKeyboardKey>[.controlLeft, .controlRight]) {
      testRow(
        'is replaced by a key: ${control.debugName}',
        [down(control), up(control), ...tap(.keyV)],
        replaced: {2},
      );
    }
    testRow(
      'is replaced for each letter of UniKey',
      [
        for (var i = 0; i < 5; i++) ...[
          ...tap(.backspace),
          ...pressed,
          ...tap(.keyV),
          ...pressedByEngine,
          up(.keyS, at: .keyS, synthesized: false),
        ],
      ],
      replaced: {for (var i = 0; i < 5; i++) i * 9 + 4},
    );
    testRow(
      'is replaced though the key before is still held',
      [
        down(.backspace),
        up(.backspace),
        ...pressed,
        down(.period),
        up(.period),
        ...pressed,
        down(.keyV),
      ],
      replaced: {4, 8},
    );
    testRow(
      'is replaced though another key is let go',
      [
        down(.keyS, at: .keyS),
        down(.controlLeft),
        up(.keyS, at: .keyS, synthesized: false),
        up(.controlLeft),
        down(.keyV),
      ],
      replaced: {4},
    );

    for (final (name, other) in [
      ('Alt', LogicalKeyboardKey.altLeft),
      ('Shift', shift),
    ]) {
      final otherPressed = [down(other), up(other)];
      testRow('counts for no letter while $name is held', [
        ...otherPressed,
        ...pressed,
        ...tap(.keyX),
        ...pressedByEngine,
        ...tap(.keyX),
        // The engine does not find it held any more when many keys wait.
        ...pressed,
        ...tap(.keyX),
      ]);
      testRow('counts for no letter with $name behind it', [
        ...pressed,
        down(other),
        up(other),
        ...tap(.keyX),
        ...pressedByEngine,
        ...tap(.keyX),
        ...pressed,
        ...tap(.keyX),
      ]);
      testRow('counts for no letter when $name was pressed elsewhere', [
        up(other),
        ...pressed,
        ...tap(.keyX),
      ]);
      testRow(
        'counts again when a key shows that $name is not held',
        [...otherPressed, ...tap(.keyS, at: .keyS), ...pressed, ...tap(.keyX)],
        replaced: {6},
      );
      testRow('counts not yet when the engine has $name for held', [
        ...otherPressed,
        down(other, synthesized: true),
        ...tap(.keyS, at: .keyS),
        up(other),
        ...pressed,
        ...tap(.keyX),
      ]);
      testRow('counts not yet for a key that the engine lets go: $name', [
        ...otherPressed,
        down(.shiftLeft, at: .shiftLeft, synthesized: true),
        ...pressed,
        ...tap(.keyX),
      ]);
    }
    testRow('counts for no letter behind a key that was pressed elsewhere', [
      up(.keyF),
      ...pressed,
      ...tap(.keyX),
    ]);
    testRow(
      'counts only for the first letter',
      [...pressed, ...tap(.keyA), ...pressedByEngine, ...tap(.keyC)],
      replaced: {2},
    );
    testRow('is nothing when another key comes between', [
      ...pressed,
      down(.keyS, at: .keyS),
      down(.keyV),
    ]);
    testRow('is nothing for a key with a place', [
      ...pressed,
      down(.keyV, at: .keyV),
    ]);
    testRow('with a place is let go', [
      down(.controlLeft, at: .controlLeft),
      up(.controlLeft, at: .controlLeft),
      down(.keyV),
    ]);
    testRow('is let go when the system says so', [
      down(.controlLeft),
      up(.controlLeft, synthesized: false),
      down(.keyV),
    ]);
    testRow('is not replaced by a key that is let go', [
      ...pressed,
      up(.keyV, synthesized: false),
    ]);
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
    expect(_press(.comma, character: ',', held: {.altLeft}), isA<OtherKey>());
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
        physicalKey: .semicolon,
        character: 'ж',
      ),
      isA<TextKey>(),
    );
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
    expect(_press(.comma, character: ','), isA<TextKey>());
    expect(
      _press(.comma, character: ',', held: {.controlLeft}),
      isA<OtherKey>(),
    );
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
