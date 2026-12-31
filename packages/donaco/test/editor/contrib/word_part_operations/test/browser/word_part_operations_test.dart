// Upstream: src/vs/editor/contrib/wordPartOperations/test/browser/wordPartOperations.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';
import '../../../word_operations/test/browser/word_test_utils.dart';

/// Runs [command] from [start] until [isDone], and expects it to stop at the signs
/// `|` of [marked].
void _expectStops(
  String marked,
  EditorCommand<void> command,
  Position start,
  bool Function(TestCodeEditor editor) isDone, {
  Position Function(TestCodeEditor editor, String text)? record,
  String? separators,
}) {
  final (text, _) = deserializePipePositions(marked);
  final stops = testRepeatedActionAndExtractPositions(
    text,
    start,
    (editor) => command.execute(editor, null),
    (editor) => record?.call(editor, text) ?? editor.position,
    isDone,
    options: EditorOptions(wordSeparators: separators),
  );
  expect(serializePipePositions(text, stops), marked);
}

/// How much of the text is deleted, as a place in it.
Position _deleted(TestCodeEditor editor, String text) =>
    Position(1, text.length - editor.value.length + 1);

/// default characters sans '$-%~' plus '·'
const _kSeparators = '!"#&\'()*+,./:;<=>?@[\\]^`{|}·';

void main() {
  test('cursorWordPartLeft - basic', () {
    _expectStops(
      '|start| |line|\n'
      '|this|Is|A|Camel|Case|Var|  |this_|is_|a_|snake_|case_|var| |THIS_|IS_|CAPS_|SNAKE| |this_|IS|Mixed|Use|\n'
      '|end| |line',
      WordPartCommands.cursorWordPartLeft,
      const Position(1000, 1000),
      (editor) => editor.position == const Position(1, 1),
    );
  });

  test('cursorWordPartLeft - issue #53899: whitespace', () {
    _expectStops(
      "|myvar| |=| |'|demonstration|     |of| |selection| |with| |space|'",
      WordPartCommands.cursorWordPartLeft,
      const Position(1000, 1000),
      (editor) => editor.position == const Position(1, 1),
    );
  });

  test('cursorWordPartLeft - issue #53899: underscores', () {
    _expectStops(
      "|myvar| |=| |'|demonstration_____|of| |selection| |with| |space|'",
      WordPartCommands.cursorWordPartLeft,
      const Position(1000, 1000),
      (editor) => editor.position == const Position(1, 1),
    );
  });

  test('cursorWordPartRight - basic', () {
    _expectStops(
      'start| |line|\n'
      '|this|Is|A|Camel|Case|Var|  |this|_is|_a|_snake|_case|_var| |THIS|_IS|_CAPS|_SNAKE| |this|_IS|Mixed|Use|\n'
      '|end| |line|',
      WordPartCommands.cursorWordPartRight,
      const Position(1, 1),
      (editor) => editor.position == const Position(3, 9),
    );
  });

  test('cursorWordPartRight - issue #53899: whitespace', () {
    _expectStops(
      "myvar| |=| |'|demonstration|     |of| |selection| |with| |space|'|",
      WordPartCommands.cursorWordPartRight,
      const Position(1, 1),
      (editor) => editor.position == const Position(1, 52),
    );
  });

  test('cursorWordPartRight - issue #53899: underscores', () {
    _expectStops(
      "myvar| |=| |'|demonstration|_____of| |selection| |with| |space|'|",
      WordPartCommands.cursorWordPartRight,
      const Position(1, 1),
      (editor) => editor.position == const Position(1, 52),
    );
  });

  test('cursorWordPartRight - issue #53899: second case', () {
    _expectStops(
      ';| |--| |1|\n'
      '|;|        |--| |2|\n'
      '|;|    |#|3|\n'
      '|;|   |#|4|',
      WordPartCommands.cursorWordPartRight,
      const Position(1, 1),
      (editor) => editor.position == const Position(4, 7),
    );
  });

  test('issue #93239 - cursorWordPartRight', () {
    _expectStops(
      'foo|_bar|',
      WordPartCommands.cursorWordPartRight,
      const Position(1, 1),
      (editor) => editor.position == const Position(1, 8),
    );
  });

  test('issue #93239 - cursorWordPartLeft', () {
    _expectStops(
      '|foo_|bar',
      WordPartCommands.cursorWordPartLeft,
      const Position(1, 8),
      (editor) => editor.position == const Position(1, 1),
    );
  });

  test('deleteWordPartLeft - basic', () {
    _expectStops(
      '|   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |this|Is|A|Camel|Case|Var|  |this_|is_|a_|snake_|case_|var| |THIS_|IS_|CAPS_|SNAKE| |this_|IS|Mixed|Use',
      WordPartCommands.deleteWordPartLeft,
      const Position(1, 1000),
      (editor) => editor.value.isEmpty,
    );
  });

  test('deleteWordPartRight - basic', () {
    _expectStops(
      '   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |this|Is|A|Camel|Case|Var|  |this|_is|_a|_snake|_case|_var| |THIS|_IS|_CAPS|_SNAKE| |this|_IS|Mixed|Use|',
      WordPartCommands.deleteWordPartRight,
      const Position(1, 1),
      (editor) => editor.value.isEmpty,
      record: _deleted,
    );
  });

  test('issue #158667: cursorWordPartLeft stops at "-" even when "-" is not in word separators', () {
    _expectStops(
      '|this-|is-|a-|kebab-|case-|var| |THIS-|IS-|CAPS-|KEBAB| |this-|IS|Mixed|Use',
      WordPartCommands.cursorWordPartLeft,
      const Position(1000, 1000),
      (editor) => editor.position == const Position(1, 1),
      separators: _kSeparators,
    );
  });

  test('issue #158667: cursorWordPartRight stops at "-" even when "-" is not in word separators', () {
    _expectStops(
      'this|-is|-a|-kebab|-case|-var| |THIS|-IS|-CAPS|-KEBAB| |this|-IS|Mixed|Use|',
      WordPartCommands.cursorWordPartRight,
      const Position(1, 1),
      (editor) => editor.position == const Position(1, 60),
      separators: _kSeparators,
    );
  });

  test('issue #158667: deleteWordPartLeft stops at "-" even when "-" is not in word separators', () {
    _expectStops(
      '|this-|is-|a-|kebab-|case-|var| |THIS-|IS-|CAPS-|KEBAB| |this-|IS|Mixed|Use',
      WordPartCommands.deleteWordPartLeft,
      const Position(1000, 1000),
      (editor) => editor.value.isEmpty,
      separators: _kSeparators,
    );
  });

  test('issue #158667: deleteWordPartRight stops at "-" even when "-" is not in word separators', () {
    _expectStops(
      'this|-is|-a|-kebab|-case|-var| |THIS|-IS|-CAPS|-KEBAB| |this|-IS|Mixed|Use|',
      WordPartCommands.deleteWordPartRight,
      const Position(1, 1),
      (editor) => editor.value.isEmpty,
      record: _deleted,
      separators: _kSeparators,
    );
  });
}
