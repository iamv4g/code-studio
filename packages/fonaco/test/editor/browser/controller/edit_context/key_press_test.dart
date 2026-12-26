import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/key_press.dart';

/// A keyboard on which [logicalKeysPressed] are held down.
class _Keyboard(
  @override final Set<LogicalKeyboardKey> logicalKeysPressed, {
  bool hasNumLock = true,
}) extends HardwareKeyboard {
  @override
  final Set<KeyboardLockMode> lockModesEnabled = {
    if (hasNumLock) KeyboardLockMode.numLock,
  };

  @override
  bool isLogicalKeyPressed(LogicalKeyboardKey key) =>
      logicalKeysPressed.contains(key);
}

KeyMeaning _press(
  LogicalKeyboardKey key, {
  String? character,
  Set<LogicalKeyboardKey> held = const {},
  PhysicalKeyboardKey physicalKey = .keyA,
  bool hasNumLock = true,
  bool isComposing = false,
}) => meaningOf(
  KeyDownEvent(
    physicalKey: physicalKey,
    logicalKey: key,
    character: character,
    timeStamp: .zero,
  ),
  _Keyboard(held, hasNumLock: hasNumLock),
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
      for (final hasNumLock in [true, false]) {
        expect(_command(_press(key, hasNumLock: hasNumLock)), KeyPress(code));
        expect(
          _press(key, character: '4', hasNumLock: hasNumLock),
          isA<TextKey>(),
        );
      }
    }
  });

  testOn('the number pad with Ctrl or Alt goes by Num Lock', {.linux}, () {
    for (final (key, code) in numpad) {
      expect(_press(key, held: {.controlLeft}), isA<OtherKey>());
      expect(_press(key, held: {.altLeft}), isA<OtherKey>());
      expect(
        _command(_press(key, held: {.controlLeft}, hasNumLock: false)),
        KeyPress(code, ctrlCmd: true),
      );
      // Shift turns it around.
      expect(
        _command(_press(key, held: {.controlLeft, .shiftLeft})),
        KeyPress(code, ctrlCmd: true, shift: true),
      );
      expect(
        _press(key, held: {.controlLeft, .shiftLeft}, hasNumLock: false),
        isA<OtherKey>(),
      );
    }
  });

  testOn('Windows does not say what Num Lock is', {.windows}, () {
    // Otherwise Ctrl and the decimal point could delete a word.
    for (final (key, _) in numpad) {
      for (final hasNumLock in [true, false]) {
        expect(
          _press(key, held: {.controlLeft}, hasNumLock: hasNumLock),
          isA<OtherKey>(),
        );
      }
    }
  });

  testOn('Alt with a letter is for the menus elsewhere', others, () {
    final meaning = _press(.keyF, character: 'f', held: {.altLeft});
    expect(_command(meaning), const KeyPress(.keyF, alt: true));
    expect((meaning as CommandKey).typesText, isFalse);
    expect(_press(.comma, character: ',', held: {.altLeft}), isA<OtherKey>());
  });

  testOn('the number pad of a Mac always types', {.macintosh}, () {
    expect(_press(.numpad4, character: '4', hasNumLock: false), isA<TextKey>());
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
