// Upstream: src/vs/editor/test/common/model/model.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../core/test_language_id_codec.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';
import '../test_tokenization_support.dart';

const kLine1 = 'My First Line';
const kLine2 = '\t\tMy Second Line';
const kLine3 = '    Third Line';
const kLine4 = '';
const kLine5 = '1';

void main() {
  group('Editor Model - Model', () {
    late TextModel model;

    setUp(() {
      final text = '$kLine1\r\n$kLine2\n$kLine3\n$kLine4\r\n$kLine5';
      model = createTextModel(text);
    });

    tearDown(() {
      model.dispose();
    });

    ensureNoDisposablesAreLeakedInTestSuite();

    // --------- insert text

    test('model getValue', () {
      expect(
        model.getValue(),
        'My First Line\n\t\tMy Second Line\n    Third Line\n\n1',
      );
    });

    test('model insert empty text', () {
      model.applyEdits([SingleEditOperation.insert(const Position(1, 1), '')]);
      expect(model.lineCount, 5);
      expect(model.getLineContent(1), 'My First Line');
    });

    test('model insert text without newline 1', () {
      model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), 'foo '),
      ]);
      expect(model.lineCount, 5);
      expect(model.getLineContent(1), 'foo My First Line');
    });

    test('model insert text without newline 2', () {
      model.applyEdits([
        SingleEditOperation.insert(const Position(1, 3), ' foo'),
      ]);
      expect(model.lineCount, 5);
      expect(model.getLineContent(1), 'My foo First Line');
    });

    test('model insert text with one newline', () {
      model.applyEdits([
        SingleEditOperation.insert(
          const Position(1, 3),
          ' new line\nNo longer',
        ),
      ]);
      expect(model.lineCount, 6);
      expect(model.getLineContent(1), 'My new line');
      expect(model.getLineContent(2), 'No longer First Line');
    });

    test('model insert text with two newlines', () {
      model.applyEdits([
        SingleEditOperation.insert(
          const Position(1, 3),
          ' new line\nOne more line in the middle\nNo longer',
        ),
      ]);
      expect(model.lineCount, 7);
      expect(model.getLineContent(1), 'My new line');
      expect(model.getLineContent(2), 'One more line in the middle');
      expect(model.getLineContent(3), 'No longer First Line');
    });

    test('model insert text with many newlines', () {
      model.applyEdits([
        SingleEditOperation.insert(const Position(1, 3), '\n\n\n\n'),
      ]);
      expect(model.lineCount, 9);
      expect(model.getLineContent(1), 'My');
      expect(model.getLineContent(2), '');
      expect(model.getLineContent(3), '');
      expect(model.getLineContent(4), '');
      expect(model.getLineContent(5), ' First Line');
    });

    // --------- insert text eventing

    ModelRawContentChangedEvent? withEventCapturing(void Function() callback) {
      final viewModel = _SpyViewModel();
      model.registerViewModel(viewModel);
      callback();
      model.unregisterViewModel(viewModel);
      return viewModel.event;
    }

    void expectChanges(
      ModelRawContentChangedEvent? event,
      List<ModelRawChange> changes,
    ) {
      expect(event!.changes.map(_describe), changes.map(_describe));
      expect(
        (event.versionId, event.isUndoing, event.isRedoing),
        (2, false, false),
      );
    }

    test('model insert empty text does not trigger eventing', () {
      final e = withEventCapturing(() {
        model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), ''),
        ]);
      });
      expect(e, null, reason: 'was not expecting event');
    });

    test('model insert text without newline eventing', () {
      final e = withEventCapturing(() {
        model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), 'foo '),
        ]);
      });
      expectChanges(e, [
        const ModelRawLineChanged(lineNumber: 1, lineNumberPostEdit: 1),
      ]);
    });

    test('model insert text with one newline eventing', () {
      final e = withEventCapturing(() {
        model.applyEdits([
          SingleEditOperation.insert(
            const Position(1, 3),
            ' new line\nNo longer',
          ),
        ]);
      });
      expectChanges(e, [
        const ModelRawLineChanged(lineNumber: 1, lineNumberPostEdit: 1),
        const ModelRawLinesInserted(
          fromLineNumber: 2,
          fromLineNumberPostEdit: 2,
          count: 1,
        ),
      ]);
    });

    // --------- delete text

    test('model delete empty text', () {
      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 1, 1))]);
      expect(model.lineCount, 5);
      expect(model.getLineContent(1), 'My First Line');
    });

    test('model delete text from one line', () {
      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 1, 2))]);
      expect(model.lineCount, 5);
      expect(model.getLineContent(1), 'y First Line');
    });

    test('model delete text from one line 2', () {
      model.applyEdits([SingleEditOperation.insert(const Position(1, 1), 'a')]);
      expect(model.getLineContent(1), 'aMy First Line');

      model.applyEdits([const SingleEditOperation.delete(Range(1, 2, 1, 4))]);
      expect(model.lineCount, 5);
      expect(model.getLineContent(1), 'a First Line');
    });

    test('model delete all text from a line', () {
      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 1, 14))]);
      expect(model.lineCount, 5);
      expect(model.getLineContent(1), '');
    });

    test('model delete text from two lines', () {
      model.applyEdits([const SingleEditOperation.delete(Range(1, 4, 2, 6))]);
      expect(model.lineCount, 4);
      expect(model.getLineContent(1), 'My Second Line');
    });

    test('model delete text from many lines', () {
      model.applyEdits([const SingleEditOperation.delete(Range(1, 4, 3, 5))]);
      expect(model.lineCount, 3);
      expect(model.getLineContent(1), 'My Third Line');
    });

    test('model delete everything', () {
      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 5, 2))]);
      expect(model.lineCount, 1);
      expect(model.getLineContent(1), '');
    });

    // --------- delete text eventing

    test('model delete empty text does not trigger eventing', () {
      final e = withEventCapturing(() {
        model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 1, 1))]);
      });
      expect(e, null, reason: 'was not expecting event');
    });

    test('model delete text from one line eventing', () {
      final e = withEventCapturing(() {
        model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 1, 2))]);
      });
      expectChanges(e, [
        const ModelRawLineChanged(lineNumber: 1, lineNumberPostEdit: 1),
      ]);
    });

    test('model delete all text from a line eventing', () {
      final e = withEventCapturing(() {
        model.applyEdits([
          const SingleEditOperation.delete(Range(1, 1, 1, 14)),
        ]);
      });
      expectChanges(e, [
        const ModelRawLineChanged(lineNumber: 1, lineNumberPostEdit: 1),
      ]);
    });

    test('model delete text from two lines eventing', () {
      final e = withEventCapturing(() {
        model.applyEdits([const SingleEditOperation.delete(Range(1, 4, 2, 6))]);
      });
      expectChanges(e, [
        const ModelRawLineChanged(lineNumber: 1, lineNumberPostEdit: 1),
        const ModelRawLinesDeleted(
          fromLineNumber: 2,
          toLineNumber: 2,
          lastUntouchedLinePostEdit: 1,
        ),
      ]);
    });

    test('model delete text from many lines eventing', () {
      final e = withEventCapturing(() {
        model.applyEdits([const SingleEditOperation.delete(Range(1, 4, 3, 5))]);
      });
      expectChanges(e, [
        const ModelRawLineChanged(lineNumber: 1, lineNumberPostEdit: 1),
        const ModelRawLinesDeleted(
          fromLineNumber: 2,
          toLineNumber: 3,
          lastUntouchedLinePostEdit: 1,
        ),
      ]);
    });

    // --------- getValueInRange

    test('getValueInRange', () {
      expect(model.getValueInRange(const Range(1, 1, 1, 1)), '');
      expect(model.getValueInRange(const Range(1, 1, 1, 2)), 'M');
      expect(model.getValueInRange(const Range(1, 2, 1, 3)), 'y');
      expect(model.getValueInRange(const Range(1, 1, 1, 14)), 'My First Line');
      expect(model.getValueInRange(const Range(1, 1, 2, 1)), 'My First Line\n');
      expect(
        model.getValueInRange(const Range(1, 1, 2, 2)),
        'My First Line\n\t',
      );
      expect(
        model.getValueInRange(const Range(1, 1, 2, 3)),
        'My First Line\n\t\t',
      );
      expect(
        model.getValueInRange(const Range(1, 1, 2, 17)),
        'My First Line\n\t\tMy Second Line',
      );
      expect(
        model.getValueInRange(const Range(1, 1, 3, 1)),
        'My First Line\n\t\tMy Second Line\n',
      );
      expect(
        model.getValueInRange(const Range(1, 1, 4, 1)),
        'My First Line\n\t\tMy Second Line\n    Third Line\n',
      );
    });

    // --------- getValueLengthInRange

    test('getValueLengthInRange', () {
      expect(model.getValueLengthInRange(const Range(1, 1, 1, 1)), ''.length);
      expect(model.getValueLengthInRange(const Range(1, 1, 1, 2)), 'M'.length);
      expect(model.getValueLengthInRange(const Range(1, 2, 1, 3)), 'y'.length);
      expect(
        model.getValueLengthInRange(const Range(1, 1, 1, 14)),
        'My First Line'.length,
      );
      expect(
        model.getValueLengthInRange(const Range(1, 1, 2, 1)),
        'My First Line\n'.length,
      );
      expect(
        model.getValueLengthInRange(const Range(1, 1, 2, 2)),
        'My First Line\n\t'.length,
      );
      expect(
        model.getValueLengthInRange(const Range(1, 1, 2, 3)),
        'My First Line\n\t\t'.length,
      );
      expect(
        model.getValueLengthInRange(const Range(1, 1, 2, 17)),
        'My First Line\n\t\tMy Second Line'.length,
      );
      expect(
        model.getValueLengthInRange(const Range(1, 1, 3, 1)),
        'My First Line\n\t\tMy Second Line\n'.length,
      );
      expect(
        model.getValueLengthInRange(const Range(1, 1, 4, 1)),
        'My First Line\n\t\tMy Second Line\n    Third Line\n'.length,
      );
    });

    // --------- setValue
    test('setValue eventing', () {
      final e = withEventCapturing(() {
        model.setValue('new value');
      });
      expectChanges(e, [const ModelRawFlush()]);
    });

    test('issue #46342: Maintain edit operation order in applyEdits', () {
      final res = model.applyEdits([
        const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'a'),
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'b'),
      ], computeUndoEdits: true)!;

      expect(res[0].range, const Range(2, 1, 2, 2));
      expect(res[1].range, const Range(1, 1, 1, 2));
    });
  });

  // --------- Special Unicode LINE SEPARATOR character
  group('Editor Model - Model Line Separators', () {
    late TextModel model;

    setUp(() {
      final text = '$kLine1\u2028$kLine2\n$kLine3\u2028$kLine4\r\n$kLine5';
      model = createTextModel(text);
    });

    tearDown(() {
      model.dispose();
    });

    ensureNoDisposablesAreLeakedInTestSuite();

    test('model getValue', () {
      expect(
        model.getValue(),
        'My First Line\u2028\t\tMy Second Line\n    Third Line\u2028\n1',
      );
    });

    test('model lines', () {
      expect(model.lineCount, 3);
    });

    test('Bug 13333:Model should line break on lonely CR too', () {
      final model = createTextModel('Hello\rWorld!\r\nAnother line');
      expect(model.lineCount, 3);
      expect(model.getValue(), 'Hello\r\nWorld!\r\nAnother line');
      model.dispose();
    });
  });

  // --------- Words

  group('Editor Model - Words', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('Get word at position', () {
      final text = ['This text has some  words. '];
      final model = createTextModel(text.join('\n'));
      addTearDown(model.dispose);

      expect(
        model.getWordAtPosition(const Position(1, 1)),
        const WordAtPosition(word: 'This', startColumn: 1, endColumn: 5),
      );
      expect(
        model.getWordAtPosition(const Position(1, 2)),
        const WordAtPosition(word: 'This', startColumn: 1, endColumn: 5),
      );
      expect(
        model.getWordAtPosition(const Position(1, 4)),
        const WordAtPosition(word: 'This', startColumn: 1, endColumn: 5),
      );
      expect(
        model.getWordAtPosition(const Position(1, 5)),
        const WordAtPosition(word: 'This', startColumn: 1, endColumn: 5),
      );
      expect(
        model.getWordAtPosition(const Position(1, 6)),
        const WordAtPosition(word: 'text', startColumn: 6, endColumn: 10),
      );
      expect(
        model.getWordAtPosition(const Position(1, 19)),
        const WordAtPosition(word: 'some', startColumn: 15, endColumn: 19),
      );
      expect(model.getWordAtPosition(const Position(1, 20)), null);
      expect(
        model.getWordAtPosition(const Position(1, 21)),
        const WordAtPosition(word: 'words', startColumn: 21, endColumn: 26),
      );
      expect(
        model.getWordAtPosition(const Position(1, 26)),
        const WordAtPosition(word: 'words', startColumn: 21, endColumn: 26),
      );
      expect(model.getWordAtPosition(const Position(1, 27)), null);
      expect(model.getWordAtPosition(const Position(1, 28)), null);
    });

    test('getWordAtPosition at embedded language boundaries', () {
      final codec = TestLanguageIdCodec();
      final registration = tokenizationRegistry.register(
        'outerMode',
        // Each x is of the inner language.
        TestTokenizationSupport((line, state) {
          final tokens = <int>[];
          String? previous;
          for (var i = 0; i < line.length; i++) {
            final languageId = line[i] == 'x' ? 'innerMode' : 'outerMode';
            if (languageId != previous) {
              tokens.addAll([i, codec.encodeLanguageId(languageId).value]);
            }
            previous = languageId;
          }
          return (tokens: tokens, endState: state);
        }),
      );
      final model = createTextModel(
        'ab<xx>ab<x>',
        languageId: 'outerMode',
        languageIdCodec: codec,
      );

      for (final (column, word, startColumn, endColumn) in [
        (1, 'ab', 1, 3),
        (2, 'ab', 1, 3),
        (3, 'ab', 1, 3),
        (4, 'xx', 4, 6),
        (5, 'xx', 4, 6),
        (6, 'xx', 4, 6),
        (7, 'ab', 7, 9),
      ]) {
        expect(
          model.getWordAtPosition(Position(1, column)),
          WordAtPosition(
            word: word,
            startColumn: startColumn,
            endColumn: endColumn,
          ),
        );
      }

      model.dispose();
      registration.dispose();
    });

    test('issue #61296: VS code freezes when editing CSS file with emoji', () {
      final languageId = 'testMode';
      final languageConfigurationService = TestLanguageConfigurationService();
      final registration = languageConfigurationService.register(
        languageId,
        LanguageConfiguration(
          wordPattern: RegExp(
            r'(#?-?\d*\.\d\w*%?)|(::?[\w-]*(?=[^,{;]*[,{]))|(([@#.!])?[\w\-?]+%?|[@#!.])',
          ),
        ),
      );
      final model = createTextModel(
        '.🐷-a-b',
        languageId: languageId,
        languageConfigurationService: languageConfigurationService,
      );

      expect(
        model.getWordAtPosition(const Position(1, 1)),
        const WordAtPosition(word: '.', startColumn: 1, endColumn: 2),
      );
      expect(
        model.getWordAtPosition(const Position(1, 2)),
        const WordAtPosition(word: '.', startColumn: 1, endColumn: 2),
      );
      expect(model.getWordAtPosition(const Position(1, 3)), null);
      expect(
        model.getWordAtPosition(const Position(1, 4)),
        const WordAtPosition(word: '-a-b', startColumn: 4, endColumn: 8),
      );
      expect(
        model.getWordAtPosition(const Position(1, 5)),
        const WordAtPosition(word: '-a-b', startColumn: 4, endColumn: 8),
      );
      expect(
        model.getWordAtPosition(const Position(1, 6)),
        const WordAtPosition(word: '-a-b', startColumn: 4, endColumn: 8),
      );
      expect(
        model.getWordAtPosition(const Position(1, 7)),
        const WordAtPosition(word: '-a-b', startColumn: 4, endColumn: 8),
      );
      expect(
        model.getWordAtPosition(const Position(1, 8)),
        const WordAtPosition(word: '-a-b', startColumn: 4, endColumn: 8),
      );

      model.dispose();
      registration.dispose();
      languageConfigurationService.dispose();
    });
  });
}

class _SpyViewModel implements IViewModel {
  ModelRawContentChangedEvent? event;

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    expect(this.event, isNull);
    this.event =
        (event as InternalModelContentChangeEvent).rawContentChangedEvent;
  }

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {}
}

Object _describe(ModelRawChange change) => switch (change) {
  ModelRawFlush() => 'flush',
  ModelRawEolChanged() => 'eol',
  ModelRawLineChanged(:final lineNumber, :final lineNumberPostEdit) => (
    changed: lineNumber,
    lineNumberPostEdit,
  ),
  ModelRawLinesDeleted(
    :final fromLineNumber,
    :final toLineNumber,
    :final lastUntouchedLinePostEdit,
  ) =>
    (deleted: fromLineNumber, toLineNumber, lastUntouchedLinePostEdit),
  ModelRawLinesInserted(
    :final fromLineNumber,
    :final fromLineNumberPostEdit,
    :final count,
  ) =>
    (inserted: fromLineNumber, fromLineNumberPostEdit, count),
};
