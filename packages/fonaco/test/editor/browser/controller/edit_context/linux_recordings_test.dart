@TestOn('vm')
library;

import 'dart:convert';

import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/linux_recordings.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_input.dart';

/// Tells an editor again what the engine has told another application.
class _Replay(
  final WidgetTester _tester,
  final TestSystem _system,
  final LinuxRecording _recording, {

  /// Whether a key that comes again does so only after all else is done.
  final bool isSecondKeyLate = false,
}) {
  static final _part = RegExp(
    r'(\|)'
    r'|(key|again|up):(\S+)'
    r'|(gone)'
    r'|(?:none|(\d+)-(\d+))=(ALL|"(?:[^"\\]|\\.)*")@(\d+)(?:~(\d+)-(\d+))?(!?)',
  );

  /// The text of the engine.
  late String text = _recording.text;

  /// Whether the engine tells of a selection that is gone already.
  bool _hasOldSelection = false;

  /// The text that the editor should have.
  String get expectedText => _hasOldSelection ? _withoutSelection : text;

  String get _withoutSelection {
    final LinuxRecording(:selectionStart, :selectionEnd) = _recording;
    final added = text.length - _recording.text.length;
    return text.replaceRange(selectionStart + added, selectionEnd + added, '');
  }

  bool isComposing = false;

  /// Where the engine has the cursor, or null before the first change.
  int? _cursor;
  int _composingEnd = -1;

  /// Where the editor should have it. A text over a selection has it behind it,
  /// wherever the input method has it.
  int? get expectedCursor =>
      _hasOldSelection && isComposing ? _composingEnd : _cursor;

  /// Whether the editor has taken a key, so that the engine did not get it.
  bool isTaken = false;

  /// Whether the engine has moved its cursor without the editor.
  bool isMoved = false;

  static LogicalKeyboardKey _keyOf(String name) => switch (name) {
    'ArrowLeft' => .arrowLeft,
    'ArrowRight' => .arrowRight,
    'ArrowUp' => .arrowUp,
    'ArrowDown' => .arrowDown,
    'Home' => .home,
    'End' => .end,
    'Backspace' => .backspace,
    'Delete' => .delete,
    'Enter' => .enter,
    'Escape' => .escape,
    'Space' => .space,
    'ControlLeft' => .controlLeft,
    'Dead' || '"' => .quote,
    _ => LogicalKeyboardKey(name.toLowerCase().codeUnits.single),
  };

  /// Calls [onTurn] after each turn of the event loop. Ends with the first key that
  /// the editor takes: the engine would not have got it.
  Future<void> run(void Function() onTurn) async {
    Future<void> endTurn() async {
      await _tester.idle();
      onTurn();
    }

    for (final match in _part.allMatches(_recording.log)) {
      if (match[1] != null) {
        await endTurn();
        if (isTaken) {
          break;
        }
      } else if (match[2] case final kind?) {
        final key = _keyOf(match[3]!);
        switch (kind) {
          case 'key':
            isTaken |= await _tester.sendKeyDownEvent(key, platform: 'linux');
          case 'again':
            if (isSecondKeyLate) {
              await endTurn();
            }
            isTaken |= await _tester.sendKeyRepeatEvent(key, platform: 'linux');
          case 'up':
            await _tester.sendKeyUpEvent(key, platform: 'linux');
        }
      } else if (match[4] != null) {
        text = _withoutSelection;
        _hasOldSelection = false;
      } else if (!isTaken) {
        await _change(match);
        _hasOldSelection = _recording.log
            .substring(match.end)
            .contains(' gone ');
      }
    }
    await endTurn();
    for (final key in HardwareKeyboard.instance.logicalKeysPressed) {
      await _tester.sendKeyUpEvent(key, platform: 'linux');
    }
    await endTurn();
  }

  Future<void> _change(RegExpMatch match) async {
    final start = int.parse(match[5] ?? '-1');
    final end = int.parse(match[6] ?? '-1');
    final cursor = _cursor = int.parse(match[8]!);
    isMoved = match[7] == 'ALL';
    final deltaText = isMoved ? text : jsonDecode(match[7]!) as String;
    final oldText = text;
    if (match[11]!.isNotEmpty) {
      text = deltaText;
    } else if (!isMoved && start >= 0) {
      text = oldText.replaceRange(start, end, deltaText);
    }
    isComposing = match[9] != null;
    _composingEnd = int.parse(match[10] ?? '-1');
    await _system.send([
      {
        'oldText': oldText,
        'deltaText': deltaText,
        'deltaStart': start,
        'deltaEnd': end,
        'selectionBase': cursor,
        'selectionExtent': cursor,
        'composingBase': int.parse(match[9] ?? '-1'),
        'composingExtent': _composingEnd,
      },
    ]);
  }
}

void main() {
  void testRecording(
    LinuxRecording recording,
    String name, {
    bool hasCommands = true,
    bool isSecondKeyLate = false,
    void Function(TestEditor editor, TestSystem system, _Replay replay)? onTurn,
    void Function(TestEditor editor)? atEnd,
  }) {
    // The second is what a screen reader makes of it, for an application that wants
    // more lines than one on Linux too.
    for (final options in [
      null,
      EditorOptions(accessibilitySupport: .enabled, accessibilityPageSize: 100),
    ]) {
      final from = recording.from.join('; ');
      final end = options == null ? '' : ', with a page';
      testWidgets('$name: ${recording.name} ($from)$end', (tester) async {
        final previous = operatingSystem;
        operatingSystem = .linux;
        addTearDown(() => operatingSystem = previous);
        final LinuxRecording(:text, :selectionStart, :selectionEnd) = recording;
        final editor = TestEditor(text, options: options);
        addTearDown(editor.dispose);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final system = TestSystem(tester);
        editor.viewModel.setSelections('test', [
          Selection(1, selectionStart + 1, 1, selectionEnd + 1),
        ]);
        await showInput(
          tester,
          editor,
          keyBindings: hasCommands ? kTestKeyBindings : const [],
        );
        // Most cases were recorded with the other direction. For them it makes no
        // difference, which was recorded too; for those `around` the cursor it does.
        expect(
          system.value.selection,
          TextSelection(baseOffset: selectionEnd, extentOffset: selectionStart),
        );
        system.calls.clear();
        final replay = _Replay(
          tester,
          system,
          recording,
          isSecondKeyLate: isSecondKeyLate,
        );
        await replay.run(() => onTurn?.call(editor, system, replay));
        atEnd?.call(editor);
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }

  for (final recording in kLinuxRecordings) {
    // Without a command for any key the editor is like the application of the
    // recording, and always has the text of the engine.
    testRecording(
      recording,
      'the same text',
      hasCommands: false,
      onTurn: (editor, system, replay) {
        expect(editor.model.getValue(), replay.expectedText);
        if (!replay.isMoved) {
          if (replay.expectedCursor case final cursor?) {
            expect(editor.viewModel.selections, [
              Selection.fromPositions(editor.model.getPositionAt(cursor)),
            ]);
          }
          // The engine has the text already, until there is another line. A state
          // would stop the input method, or damage what it has.
          if (!replay.text.contains('\n')) {
            expect(system.calls, isEmpty);
          }
        }
      },
    );

    for (final (name, isSecondKeyLate) in [
      ('with commands', false),
      if (recording.log.contains('again:')) ('with a late second key', true),
    ]) {
      testRecording(
        recording,
        name,
        isSecondKeyLate: isSecondKeyLate,
        atEnd: (editor) {
          final Selection(:isEmpty, :position) = editor.viewModel.selection;
          final offset = editor.model.getOffsetAt(position);
          expect(isEmpty, isTrue);
          expect(
            editor.model
                .getValue()
                .replaceRange(offset, offset, '|')
                .replaceAll('\n', r'\n'),
            recording.expected,
          );
        },
      );
    }
  }
}
