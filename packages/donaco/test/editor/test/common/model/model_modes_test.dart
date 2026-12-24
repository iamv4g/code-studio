// Upstream: src/vs/editor/test/common/model/model.modes.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';
import '../test_tokenization_support.dart';

/// Upstream's tokenizer changes the state that it gets.
class _ModelState2(var String prevLineContent) implements IState {
  @override
  IState clone() => _ModelState2(prevLineContent);

  @override
  bool equals(IState other) =>
      other is _ModelState2 && other.prevLineContent == prevLineContent;
}

void main() {
  var calledFor = <String>[];
  List<String> getAndClear() {
    final result = calledFor;
    calledFor = [];
    return result;
  }

  late TextModel model;
  late IDisposable languageRegistration;

  void create(String languageId, String text, ITokenizationSupport support) {
    calledFor = [];
    languageRegistration = tokenizationRegistry.register(languageId, support);
    model = createTextModel(text, languageId: languageId);
  }

  void dispose() {
    model.dispose();
    languageRegistration.dispose();
  }

  group('Editor Model - Model Modes 1', () {
    setUp(
      () => create(
        'modelModeTest1',
        '1\r\n2\n3\n4\r\n5',
        TestTokenizationSupport((line, state) {
          calledFor.add(line.isEmpty ? '' : line[0]);
          return (tokens: const [], endState: state);
        }),
      ),
    );
    tearDown(dispose);
    ensureNoDisposablesAreLeakedInTestSuite();

    test('model calls syntax highlighter 1', () {
      model.tokenization.forceTokenization(1);
      expect(getAndClear(), ['1']);
    });

    test('model calls syntax highlighter 2', () {
      model.tokenization.forceTokenization(2);
      expect(getAndClear(), ['1', '2']);

      model.tokenization.forceTokenization(2);
      expect(getAndClear(), isEmpty);
    });

    test('model caches states', () {
      model.tokenization.forceTokenization(1);
      expect(getAndClear(), ['1']);

      model.tokenization.forceTokenization(2);
      expect(getAndClear(), ['2']);

      model.tokenization.forceTokenization(3);
      expect(getAndClear(), ['3']);

      model.tokenization.forceTokenization(4);
      expect(getAndClear(), ['4']);

      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['5']);

      model.tokenization.forceTokenization(5);
      expect(getAndClear(), isEmpty);
    });

    test('model invalidates states for one line insert', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['1', '2', '3', '4', '5']);

      model.applyEdits([SingleEditOperation.insert(const Position(1, 1), '-')]);
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['-']);

      model.tokenization.forceTokenization(5);
      expect(getAndClear(), isEmpty);
    });

    test('model invalidates states for many lines insert', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['1', '2', '3', '4', '5']);

      model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), '0\n-\n+'),
      ]);
      expect(model.lineCount, 7);
      model.tokenization.forceTokenization(7);
      expect(getAndClear(), ['0', '-', '+']);

      model.tokenization.forceTokenization(7);
      expect(getAndClear(), isEmpty);
    });

    test('model invalidates states for one new line', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['1', '2', '3', '4', '5']);

      model.applyEdits([
        SingleEditOperation.insert(const Position(1, 2), '\n'),
      ]);
      model.applyEdits([SingleEditOperation.insert(const Position(2, 1), 'a')]);
      model.tokenization.forceTokenization(6);
      expect(getAndClear(), ['1', 'a']);
    });

    test('model invalidates states for one line delete', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['1', '2', '3', '4', '5']);

      model.applyEdits([SingleEditOperation.insert(const Position(1, 2), '-')]);
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['1']);

      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 1, 2))]);
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['-']);

      model.tokenization.forceTokenization(5);
      expect(getAndClear(), isEmpty);
    });

    test('model invalidates states for many lines delete', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['1', '2', '3', '4', '5']);

      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 3, 1))]);
      model.tokenization.forceTokenization(3);
      expect(getAndClear(), ['3']);

      model.tokenization.forceTokenization(3);
      expect(getAndClear(), isEmpty);
    });
  });

  group('Editor Model - Model Modes 2', () {
    setUp(
      () => create(
        'modelModeTest2',
        'Line1\r\nLine2\nLine3\nLine4\r\nLine5',
        TestTokenizationSupport(initialState: _ModelState2(''), (line, state) {
          calledFor.add(line);
          (state as _ModelState2).prevLineContent = line;
          return (tokens: const [], endState: state);
        }),
      ),
    );
    tearDown(dispose);
    ensureNoDisposablesAreLeakedInTestSuite();

    test('getTokensForInvalidLines one text insert', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['Line1', 'Line2', 'Line3', 'Line4', 'Line5']);
      model.applyEdits([SingleEditOperation.insert(const Position(1, 6), '-')]);
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['Line1-', 'Line2']);
    });

    test('getTokensForInvalidLines two text insert', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['Line1', 'Line2', 'Line3', 'Line4', 'Line5']);
      model.applyEdits([
        SingleEditOperation.insert(const Position(1, 6), '-'),
        SingleEditOperation.insert(const Position(3, 6), '-'),
      ]);

      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['Line1-', 'Line2', 'Line3-', 'Line4']);
    });

    test('getTokensForInvalidLines one multi-line text insert, one small text insert', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['Line1', 'Line2', 'Line3', 'Line4', 'Line5']);
      model.applyEdits([
        SingleEditOperation.insert(
          const Position(1, 6),
          '\nNew line\nAnother new line',
        ),
      ]);
      model.applyEdits([SingleEditOperation.insert(const Position(5, 6), '-')]);
      model.tokenization.forceTokenization(7);
      expect(getAndClear(), [
        'Line1',
        'New line',
        'Another new line',
        'Line2',
        'Line3-',
        'Line4',
      ]);
    });

    test('getTokensForInvalidLines one delete text', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['Line1', 'Line2', 'Line3', 'Line4', 'Line5']);
      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 1, 5))]);
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['1', 'Line2']);
    });

    test('getTokensForInvalidLines one line delete text', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['Line1', 'Line2', 'Line3', 'Line4', 'Line5']);
      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 2, 1))]);
      model.tokenization.forceTokenization(4);
      expect(getAndClear(), ['Line2']);
    });

    test('getTokensForInvalidLines multiple lines delete text', () {
      model.tokenization.forceTokenization(5);
      expect(getAndClear(), ['Line1', 'Line2', 'Line3', 'Line4', 'Line5']);
      model.applyEdits([const SingleEditOperation.delete(Range(1, 1, 3, 3))]);
      model.tokenization.forceTokenization(3);
      expect(getAndClear(), ['ne3', 'Line4']);
    });
  });
}
