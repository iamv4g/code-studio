@TestOn('vm')
library;

import 'dart:ui' show Tristate;

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart' show ScreenReaderContent;
import 'package:flutter/rendering.dart' show PipelineOwner;
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart' show operatingSystemOf;
import 'package:fonaco/src/editor/browser/controller/edit_context/screen_reader_field.dart';

import '../../../../support/shown_editor.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_input.dart';
import '../../../../support/test_system.dart';

/// A field alone whose pages are counted. Its editor has the focus.
class _CountedReader(String text) {
  int pages = 0;
  final TestEditor editor = TestEditor(
    text,
    options: EditorOptions(accessibilitySupport: .enabled),
  );
  late final ScreenReaderContent content = ScreenReaderContent(
    editor.context,
    linesPerPage: () {
      pages++;
      return 500;
    },
  );

  this {
    editor.viewModel.hasFocus = true;
    addTearDown(() {
      content.dispose();
      editor.dispose();
    });
  }
}

Future<_CountedReader> _showCounted(
  WidgetTester tester, {
  String text = 'one\ntwo',
}) async {
  final reader = _CountedReader(text);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await _showField(tester, reader.content, isFirst: true);
  return reader;
}

/// Shows it as the first or as the second of two.
Future<void> _showField(
  WidgetTester tester,
  ScreenReaderContent content, {
  required bool isFirst,
}) {
  final field = Expanded(child: ScreenReaderField(content: content));
  const other = Expanded(child: SizedBox());
  return tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: Row(children: isFirst ? [field, other] : [other, field]),
    ),
  );
}

void main() {
  const text = 'one\ntwo\nthree';
  final field = find.semantics.byPredicate(
    (node) => node.flagsCollection.isTextField,
  );

  /// An editor with a screen reader, which has the focus.
  Future<ShownEditor> show(
    WidgetTester tester, {
    String text = text,
    EditorOptions? options,
    bool hasFocus = true,
    OperatingSystem system = .macintosh,
  }) async {
    operatingSystem = system;
    addTearDown(() => operatingSystem = .linux);
    TestSystem(tester);
    final shown = ShownEditor(
      tester,
      text: text,
      options: EditorOptions(accessibilitySupport: .enabled)
          .updatedWith(options ?? EditorOptions()),
    );
    await shown.show();
    if (hasFocus) {
      shown.textFocus.requestFocus();
      await tester.pump();
      await tester.pump();
    }
    return shown;
  }

  SemanticsData dataOf(WidgetTester tester) =>
      field.evaluate().single.getSemanticsData();

  testWidgets('is a text field with the text around the cursor', (
    tester,
  ) async {
    final shown = await show(tester);
    shown.editor.viewModel.setSelections('test', const [Selection(3, 3, 2, 2)]);
    await tester.pump();
    expect(
      tester.semantics.find(find.byType(ScreenReaderField)),
      isSemantics(
        label: 'Editor content',
        value: text,
        textDirection: TextDirection.ltr,
        isTextField: true,
        isMultiline: true,
        isFocusable: true,
        isFocused: true,
        isReadOnly: false,
        hasRequiredState: true,
        isRequired: false,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        hasFocusAction: true,
        hasSetSelectionAction: true,
        hasDidGainAccessibilityFocusAction: true,
      ),
    );
    final data = dataOf(tester);
    expect(
      data.textSelection,
      const TextSelection(baseOffset: 10, extentOffset: 5),
    );
    expect(data.rect, const Rect.fromLTWH(0, 0, 400, 240));
  }, variant: SystemVariant.only(.macOS));

  for (final OperatingSystem system in const [.windows, .linux]) {
    testWidgets('has only the line of the cursor on ${system.name}', (
      tester,
    ) async {
      final shown = await show(tester, system: system);
      shown.editor.viewModel.setSelections('test', const [
        Selection(2, 2, 2, 2),
      ]);
      await tester.pump();
      expect(dataOf(tester).value, 'two');
    });
  }

  testWidgets('follows what is typed, with one page for each frame', (
    tester,
  ) async {
    final reader = await _showCounted(tester);
    var updates = 0;
    void count() => updates++;
    final owner = tester.binding.renderViews.single.owner!.semanticsOwner!
      ..addListener(count);
    reader.pages = 0;
    for (final letter in ['a', 'b', 'c']) {
      reader.editor.viewModel.type(letter, 'keyboard');
    }
    expect(reader.pages, 0);
    await tester.pump();
    owner.removeListener(count);
    expect(reader.pages, 1);
    expect(updates, 1);
    expect(dataOf(tester).value, startsWith('abcone'));
    expect(
      dataOf(tester).textSelection,
      const TextSelection.collapsed(offset: 3),
    );
    // A picture in which the text stays.
    tester.renderObject(find.byType(ScreenReaderField)).markNeedsPaint();
    await tester.pump();
    expect(reader.pages, 1);
  });

  testWidgets('does not mix with what is around the editor', (tester) async {
    final reader = _CountedReader('one');
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Semantics(
          label: 'around',
          child: ScreenReaderField(content: reader.content),
        ),
      ),
    );
    expect(dataOf(tester).label, 'Editor content');
  });

  testWidgets('says what the options say', (tester) async {
    await show(
      tester,
      options: EditorOptions(
        ariaLabel: 'Search',
        ariaRequired: true,
        readOnly: true,
      ),
    );
    final data = dataOf(tester);
    expect(data.label, 'Search');
    expect(data.flagsCollection.isRequired, Tristate.isTrue);
    expect(data.flagsCollection.isReadOnly, isTrue);
    expect(data.value, isNotEmpty);
  });

  testWidgets('has no text when the user wants none', (tester) async {
    await show(tester, options: EditorOptions(accessibilitySupport: .disabled));
    final data = dataOf(tester);
    expect(data.label, 'The editor is not accessible at this time.');
    expect(data.value, isEmpty);
    expect(data.textSelection, isNull);
    expect(data.hasAction(.setSelection), isFalse);
  });

  group('the focus', () {
    for (final action in const [
      SemanticsAction.focus,
      SemanticsAction.didGainAccessibilityFocus,
      SemanticsAction.tap,
    ]) {
      testWidgets('comes with ${action.name}', (tester) async {
        final shown = await show(tester, hasFocus: false);
        expect(dataOf(tester).value, isEmpty);
        expect(dataOf(tester).flagsCollection.isFocused, Tristate.isFalse);
        expect(dataOf(tester).hasAction(.setSelection), isFalse);
        shown.editor.viewModel.setSelections('test', const [
          Selection(1, 2, 1, 2),
        ]);
        tester.semantics.performAction(field, action);
        await tester.pump();
        await tester.pump();
        expect(shown.textFocus.hasPrimaryFocus, isTrue);
        expect(dataOf(tester).flagsCollection.isFocused, Tristate.isTrue);
        expect(dataOf(tester).value, isNotEmpty);
        // The cursor stays: nothing was pressed in the text.
        expect(shown.editor.viewModel.selection, const Selection(1, 2, 1, 2));
      }, variant: SystemVariant.only(.macOS));
    }

    testWidgets('leaves the text as it was when it goes', (tester) async {
      // macOS gives the keyboard to a field whose value changes while nothing has
      // the focus.
      final shown = await show(tester);
      final value = dataOf(tester).value;
      shown.textFocus.unfocus();
      await tester.pump();
      await tester.pump();
      shown.editor.viewModel.type('x', 'keyboard');
      await tester.pump();
      expect(dataOf(tester).flagsCollection.isFocused, Tristate.isFalse);
      expect(dataOf(tester).value, value);
      expect(dataOf(tester).hasAction(.setSelection), isFalse);
      shown.textFocus.requestFocus();
      await tester.pump();
      await tester.pump();
      expect(dataOf(tester).value, startsWith('xone'));
    });

    testWidgets('is on one node only', (tester) async {
      await show(tester);
      expect(
        find.semantics.byPredicate(
          (node) => node.flagsCollection.isFocused != Tristate.none,
        ),
        findsOne,
      );
    });
  });

  testWidgets('the screen reader selects in the text', (tester) async {
    final shown = await show(tester);
    tester.semantics.setSelection(field, base: 6, extent: 1);
    await tester.pump();
    expect(shown.editor.viewModel.selection, const Selection(2, 3, 1, 2));
    expect(
      dataOf(tester).textSelection,
      const TextSelection(baseOffset: 6, extentOffset: 1),
    );
  });

  testWidgets('what the screen reader selects is scrolled to', (tester) async {
    final shown = await show(tester, text: List.filled(100, 'ab').join('\n'));
    tester.semantics.setSelection(field, base: 299, extent: 299);
    await tester.pump();
    expect(shown.editor.viewModel.selection, const Selection(100, 3, 100, 3));
    expect(shown.layout.currentScrollTop, greaterThan(2000));
  });

  group('with widgets in the editor', () {
    Widget label(String name) => Text(name, style: const TextStyle());

    Future<ShownEditor> showWidgets(WidgetTester tester) async {
      TestSystem(tester);
      final shown = ShownEditor(
        tester,
        text: text,
        options: EditorOptions(accessibilitySupport: .enabled),
        zoneBuilder: (_, _) => label('zone'),
        overlayWidgetBuilder: (_, _) => label('overlay'),
      );
      shown.editor.view.zones.changeZones(
        (change) =>
            change.add(ViewZone(afterLineNumber: 0, height: const .lines(1))),
      );
      shown.addOverlay(OverlayWidget(place: const .at(left: 200, top: 100)));
      await shown.show();
      await tester.pump();
      return shown;
    }

    testWidgets('it comes before all of them', (tester) async {
      await showWidgets(tester);
      expect(
        tester.semantics.simulatedAccessibilityTraversal().map(
          (node) => node.label,
        ),
        ['Editor content', 'zone', 'overlay'],
      );
    });

    testWidgets('it has no text of theirs', (tester) async {
      final shown = await showWidgets(tester);
      shown.textFocus.requestFocus();
      await tester.pump();
      await tester.pump();
      expect(dataOf(tester).label, 'Editor content');
      expect(dataOf(tester).value, isNot(contains('zone')));
      expect(field.evaluate().single.childrenCount, 0);
    });

    testWidgets('the first builder leaves all others as they are', (
      tester,
    ) async {
      TestSystem(tester);
      final shown = ShownEditor(tester, text: text);
      await shown.show();
      final before = tester.element(find.byType(ScreenReaderField));
      final id = field.evaluate().single.id;
      shown.zoneBuilder = (_, _) => label('zone');
      await shown.show();
      expect(tester.element(find.byType(ScreenReaderField)), same(before));
      expect(field.evaluate().single.id, id);
    });
  });

  testWidgets('hears of a change where it was shown last', (tester) async {
    final reader = await _showCounted(tester);
    final content = reader.content;
    // The new one is attached before the old one is gone.
    for (final isFirst in [false, true, false]) {
      await _showField(tester, content, isFirst: isFirst);
      reader.editor.viewModel.type('x', 'keyboard');
      await tester.pump();
      expect(dataOf(tester).value, startsWith('x'));
      expect(
        dataOf(tester).value,
        reader.editor.model.getValue(),
        reason: 'first: $isFirst',
      );
    }
    await tester.pumpWidget(const SizedBox());
    expect(content.onChanged, isNull);
  });

  testWidgets('has no text in a browser, and is told with each connection', (
    tester,
  ) async {
    final reader = _CountedReader('one\ntwo');
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: ScreenReaderField(content: reader.content, isWeb: true),
      ),
    );
    final before = dataOf(tester);
    expect(before.label, 'Editor content');
    expect(before.flagsCollection.isFocused, Tristate.isTrue);
    expect(before.value, isEmpty);
    expect(before.textSelection, isNull);
    expect(before.hasAction(.setSelection), isFalse);
    // The engine takes the focus to the field with each change that it hears of.
    var toldCount = 0;
    final owner = tester.binding.rootPipelineOwner;
    void count(PipelineOwner owner) {
      owner.semanticsOwner?.addListener(() => toldCount++);
      owner.visitChildren(count);
    }

    count(owner);
    reader.editor.viewModel.type('x', 'keyboard');
    await tester.pump();
    expect(toldCount, 0);
    expect(reader.pages, 0);
    reader.content.inputId = 7;
    await tester.pump();
    expect(toldCount, 1);
    expect(dataOf(tester).currentValueLength, 7);
  });

  testWidgets('leaves the content that another one takes the place of', (
    tester,
  ) async {
    final first = await _showCounted(tester, text: 'first');
    final second = _CountedReader('second');
    await _showField(tester, second.content, isFirst: true);
    expect(first.content.onChanged, isNull);
    expect(second.content.onChanged, isNotNull);
    expect(dataOf(tester).value, 'second');
  });

  for (final platform in TargetPlatform.values) {
    final isPhone = switch (platform) {
      .android || .iOS || .fuchsia => true,
      .macOS || .windows || .linux => false,
    };
    testWidgets(
      'a screen reader that passes gives the focus on ${platform.name}: '
      '${!isPhone}',
      (tester) async {
        await show(
          tester,
          hasFocus: false,
          system: operatingSystemOf(platform),
        );
        expect(dataOf(tester).hasAction(.didGainAccessibilityFocus), !isPhone);
        expect(dataOf(tester).hasAction(.focus), isTrue);
      },
      variant: SystemVariant.only(platform),
    );
  }

  group('while nobody listens', () {
    for (final hasSemantics in const [false, true]) {
      testWidgets('a letter makes no page, no widget and no message, '
          '${hasSemantics ? 'with' : 'without'} semantics', (tester) async {
        final shown = await show(
          tester,
          options: EditorOptions(accessibilitySupport: .unknown),
        );
        final content = shown.editor.view.screenReaderContent;
        final tell = content.onChanged!;
        var changes = 0;
        content.onChanged = () {
          changes++;
          tell();
        };
        final rebuilt = <Element>[];
        debugOnRebuildDirtyWidget = (element, _) => rebuilt.add(element);
        var updates = 0;
        void count() => updates++;
        final owner = tester.binding.renderViews.single.owner!.semanticsOwner;
        expect(owner, hasSemantics ? isNotNull : isNull);
        owner?.addListener(count);
        for (var i = 0; i < 5; i++) {
          shown.editor.viewModel.type('x', 'keyboard');
          await tester.pump();
        }
        owner?.removeListener(count);
        debugOnRebuildDirtyWidget = null;
        content.onChanged = tell;
        expect(changes, 0);
        expect(rebuilt, isEmpty);
        expect(updates, 0);
        expect(content.read(), isNull);
      }, semanticsEnabled: hasSemantics);
    }

    testWidgets('nothing asks for a frame at rest', (tester) async {
      await show(
        tester,
        options: EditorOptions(accessibilitySupport: .unknown),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  testWidgets('with a screen reader nothing asks for a frame at rest', (
    tester,
  ) async {
    await show(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
