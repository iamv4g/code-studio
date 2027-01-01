import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';
import 'package:test/test.dart';

import '../../../base/test/common/timers.dart';
import 'test_code_editor.dart';

class _Command(super.id, {final bool Function()? isOn})
    extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) => isOn?.call() ?? true;

  @override
  void run(ICommandEditor editor, void arguments, String source) {}
}

void main() {
  void testWithEditor(String name, void Function(ICommandEditor editor) body) =>
      test(name, () => withTestCodeEditor('text', body));

  const left = KeyPress(.leftArrow);
  const right = KeyPress(.rightArrow);

  test('is written as the system writes it', () {
    List<String> labels(KeyPress keys) => [
      for (final system in <OperatingSystem>[.macintosh, .windows, .linux])
        keys.labelOn(system),
    ];
    const all = KeyPress(
      .keyF,
      ctrlCmd: true,
      shift: true,
      alt: true,
      winCtrl: true,
    );
    expect(labels(all), [
      '⌃⇧⌥⌘F',
      'Ctrl+Shift+Alt+Windows+F',
      'Ctrl+Shift+Alt+Super+F',
    ]);
    expect(labels(const KeyPress(.keyF)), ['F', 'F', 'F']);
    expect(labels(const KeyPress(.keyF, ctrlCmd: true)), [
      '⌘F',
      'Ctrl+F',
      'Ctrl+F',
    ]);
    expect(labels(const KeyPress(.keyF, winCtrl: true)), [
      '⌃F',
      'Windows+F',
      'Super+F',
    ]);
    expect(
      labels(
        const KeyPress(
          .keyK,
          ctrlCmd: true,
          then: KeyPress(.digit1, shift: true),
        ),
      ),
      ['⌘K ⇧1', 'Ctrl+K Shift+1', 'Ctrl+K Shift+1'],
    );
  });

  test('has a name for each key', () {
    String names(OperatingSystem system, List<KeyCode> keys) =>
        [for (final key in keys) KeyPress(key).labelOn(system)].join(' ');
    const arrows = <KeyCode>[.leftArrow, .rightArrow, .upArrow, .downArrow];
    expect(names(.macintosh, arrows), '← → ↑ ↓');
    for (final system in <OperatingSystem>[.windows, .linux]) {
      expect(names(system, arrows), 'LeftArrow RightArrow UpArrow DownArrow');
    }
    expect(
      names(.linux, const [
        ...[.keyA, .keyZ, .digit0, .digit9, .enter, .pageUp, .f1, .f12],
        ...[.bracketLeft, .bracketRight, .slash, .backslash, .semicolon],
        ...[.quote, .comma, .period, .minus, .equal, .backquote],
      ]),
      r"A Z 0 9 Enter PageUp F1 F12 [ ] / \ ; ' , . - = `",
    );
    expect({
      for (final key in KeyCode.values) KeyPress(key).labelOn(.linux),
    }, hasLength(KeyCode.values.length));
  });

  setUp(() {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
  });

  testWithEditor('is the one with the greatest weight that can run', (editor) {
    var isOn = true;
    final bindings = [
      KeyBinding(_Command('low'), const [left], weight: 0),
      KeyBinding(_Command('high', isOn: () => isOn), const [
        right,
        left,
      ], weight: 1),
      KeyBinding(_Command('other'), const [right], weight: 0),
    ];
    String? find(KeyPress key) =>
        findKeyBinding(bindings, key, editor)?.command.id;
    expect(find(left), 'high');
    expect(find(right), 'high');
    isOn = false;
    expect(find(left), 'low');
    expect(find(right), 'other');
    expect(find(const KeyPress(.leftArrow, shift: true)), isNull);
  });

  testWithEditor('there is none in an editor that has ended', (editor) {
    final bindings = [
      KeyBinding(_Command('a'), const [left], weight: 0),
    ];
    expect(findKeyBinding(bindings, left, editor), bindings.single);
    (editor.viewModel as ViewModel).dispose();
    expect(findKeyBinding(bindings, left, editor), isNull);
  });

  testWithEditor('has an order also for the same weight', (editor) {
    KeyBinding binding(String id, int argument) =>
        KeyBinding(_Command(id), const [left], weight: 0, arguments: argument);
    final [a, b, laterB] = [binding('a', 1), binding('b', 2), binding('b', 3)];
    expect(findKeyBinding([a, b, laterB], left, editor), same(laterB));
    expect(findKeyBinding([b, laterB, a], left, editor), same(laterB));
  });

  testWithEditor('can be another one on macOS', (editor) {
    final bindings = [
      KeyBinding(_Command('a'), const [left], mac: const [right], weight: 0),
    ];
    for (final system in OperatingSystem.values) {
      operatingSystem = system;
      final isMac = system == .macintosh;
      expect(
        findKeyBinding(bindings, left, editor),
        isMac ? isNull : isNotNull,
      );
      expect(
        findKeyBinding(bindings, right, editor),
        isMac ? isNotNull : isNull,
      );
    }
  });

  testWithEditor('holds for the text, and for a widget if it says so', (
    editor,
  ) {
    final both = KeyBinding(
      _Command('both'),
      const [left],
      weight: 0,
      whileInWidget: true,
    );
    final text = KeyBinding(_Command('text'), const [left], weight: 1);
    KeyBinding? find({required bool textHasFocus}) =>
        findKeyBinding([both, text], left, editor, textHasFocus: textHasFocus);
    expect(find(textHasFocus: true), same(text));
    expect(find(textHasFocus: false), same(both));
    expect(findKeyBinding([text], left, editor, textHasFocus: false), isNull);
  });

  testWithEditor('can be left out for a screen reader on Windows', (editor) {
    final bindings = [
      KeyBinding(_Command('stays'), const [right], weight: 0),
      KeyBinding(
        _Command('a'),
        const [left],
        weight: 0,
        isOffForScreenReaderOnWindows: true,
      ),
    ];
    for (final system in OperatingSystem.values) {
      operatingSystem = system;
      expect(findKeyBinding(bindings, left, editor), isNotNull);
      expect(
        findKeyBinding(bindings, right, editor, hasScreenReader: true),
        isNotNull,
      );
      expect(
        findKeyBinding(bindings, left, editor, hasScreenReader: true),
        system == .windows ? isNull : isNotNull,
      );
    }
  });

  testWithEditor('can be another one on Linux', (editor) {
    final bindings = [
      KeyBinding(_Command('a'), const [left], linux: const [right], weight: 0),
    ];
    for (final system in OperatingSystem.values) {
      operatingSystem = system;
      final isLinux = system == .linux;
      expect(
        findKeyBinding(bindings, left, editor),
        isLinux ? isNull : isNotNull,
      );
      expect(
        findKeyBinding(bindings, right, editor),
        isLinux ? isNotNull : isNull,
      );
    }
  });

  testWithEditor('can depend on the state of the editor', (editor) {
    for (final canRun in [false, true]) {
      final binding = KeyBinding(
        _Command('a'),
        const [left],
        weight: 0,
        when: (asked) {
          expect(asked, same(editor));
          return canRun;
        },
      );
      expect(
        findKeyBinding([binding], left, editor),
        canRun ? same(binding) : isNull,
      );
    }
  });

  test('has the weights of VS Code', () {
    expect(KeyBindingWeight.editorCore, 0);
    expect(KeyBindingWeight.editorContrib, 100);
  });

  test('keys are equal with the same modifiers', () {
    const key = KeyPress(.leftArrow, ctrlCmd: true, alt: true);
    // ignore: prefer_const_constructors
    expect(key, KeyPress(.leftArrow, ctrlCmd: true, alt: true));
    const keys = [
      KeyPress(.leftArrow),
      KeyPress(.rightArrow),
      KeyPress(.leftArrow, ctrlCmd: true),
      KeyPress(.leftArrow, shift: true),
      KeyPress(.leftArrow, alt: true),
      KeyPress(.leftArrow, winCtrl: true),
    ];
    for (final a in keys) {
      expect(keys.where((b) => a == b), [a]);
    }
  });

  group('several keys', () {
    const first = KeyPress(.keyK, ctrlCmd: true);
    const x = KeyPress(.keyX, ctrlCmd: true);
    final both = first.followedBy(x);

    test('begin with those that were pressed', () {
      expect(both, const KeyPress(.keyK, ctrlCmd: true, then: x));
      expect(both.hashCode, first.followedBy(x).hashCode);
      expect(both, isNot(first));
      expect(first, isNot(both));
      expect(both.startsWith(first), isTrue);
      expect(both.startsWith(both), isTrue);
      expect(both.startsWith(x), isFalse);
      expect(both.startsWith(first.followedBy(first)), isFalse);
      expect(first.startsWith(both), isFalse);
      final three = both.followedBy(left);
      expect(three.startsWith(both), isTrue);
      expect(both.startsWith(three), isFalse);
      const all = KeyPress(
        .keyK,
        ctrlCmd: true,
        shift: true,
        alt: true,
        winCtrl: true,
      );
      expect(all.followedBy(x).startsWith(all), isTrue);
    });

    testWithEditor('are found by the first one, as others by weight', (editor) {
      final one = KeyBinding(_Command('one'), const [first], weight: 1);
      final two = KeyBinding(_Command('two'), [both], weight: 2);
      expect(findKeyBinding([one, two], first, editor), two);
      expect(findKeyBinding([one, two], both, editor), two);
      expect(findKeyBinding([one, two], x, editor), isNull);
      final strong = KeyBinding(_Command('strong'), const [first], weight: 3);
      expect(findKeyBinding([strong, two], first, editor), strong);
    });

    test('wait for five seconds', () {
      withTime((elapse) {
        final told = <KeyPress?>[];
        final keys = PendingKeys(told.add);
        keys
          ..end()
          ..wait(first);
        elapse(4999);
        expect(keys.keys, first);
        keys.wait(both);
        elapse(4999);
        expect(keys.keys, both);
        elapse(1);
        expect(keys.keys, isNull);
        expect(told, [first, both, null]);
        keys
          ..wait(first)
          ..end()
          ..end();
        expect(told, [first, both, null, first, null]);
        elapse(5000);
        expect(told, hasLength(5));
        keys
          ..wait(first)
          ..dispose();
        elapse(5000);
        expect(keys.keys, isNull);
        expect(told, hasLength(6));
      });
    });
  });
}
