// Upstream: src/vs/editor/contrib/indentation/test/browser/indentationLineProcessor.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/auto_indent.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/indentation_line_processor.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../test/common/core/test_language_id_codec.dart';
import '../../../../test/common/modes/supports/indentation_rules.dart';
import '../../../../test/common/modes/test_language_configuration_service.dart';
import '../../../../test/common/test_text_model.dart';
import '../../../../test/common/test_tokenization_support.dart';

const _kLanguageId = 'ts-test';

typedef _Token = (int startIndex, StandardTokenType type);

void main() {
  late TestLanguageConfigurationService configurations;

  setUp(() {
    configurations = TestLanguageConfigurationService();
    addTearDown(configurations.dispose);
    configurations.register(
      _kLanguageId,
      LanguageConfiguration(
        brackets: const [
          (open: r'${', close: '}'),
          (open: '{', close: '}'),
          (open: '[', close: ']'),
          (open: '(', close: ')'),
        ],
        indentationRules: javascriptIndentationRules,
      ),
    );
  });

  /// Creates a model whose lines have [tokens].
  TextModel createModel(List<String> lines, List<List<_Token>> tokens) {
    final codec = TestLanguageIdCodec();
    final languageId = codec.encodeLanguageId(_kLanguageId).value;
    var line = 0;
    final registration = tokenizationRegistry.register(
      _kLanguageId,
      TestTokenizationSupport(
        (_, state) => (
          tokens: [
            for (final (startIndex, type) in tokens[line++]) ...[
              startIndex,
              languageId | type.index << kTokenTypeOffset,
            ],
          ],
          endState: state,
        ),
      ),
    );
    addTearDown(registration.dispose);
    final model = createTextModel(
      lines.join('\n'),
      languageId: _kLanguageId,
      languageConfigurationService: configurations,
      languageIdCodec: codec,
    );
    addTearDown(model.dispose);
    return model;
  }

  group('Indentation Context Processor - TypeScript/JavaScript', () {
    test('brackets inside of string', () {
      final model = createModel(
        ['const someVar = "{some text}"'],
        [
          [(0, .other), (16, .string), (28, .string)],
        ],
      );
      final context = IndentationContext(
        model,
        const Range(1, 23, 1, 23),
        configurations,
      );
      expect(context.beforeRangeText, 'const someVar = "some');
      expect(context.afterRangeText, ' text"');
      expect(context.previousLineText, '');
    });

    test('brackets inside of comment', () {
      final model = createModel(
        [
          'const someVar2 = /*(a])*/',
          'const someVar = /* [()] some other t{e}xt() */ "some text"',
        ],
        [
          [(0, .other), (17, .comment)],
          [(0, .other), (16, .comment), (46, .other), (47, .string)],
        ],
      );
      final context = IndentationContext(
        model,
        const Range(2, 29, 2, 35),
        configurations,
      );
      expect(context.beforeRangeText, 'const someVar = /*  some');
      expect(context.afterRangeText, ' text */ "some text"');
      expect(context.previousLineText, 'const someVar2 = /*a*/');
    });

    test('brackets inside of regex', () {
      final model = createModel(
        [
          'const someRegex2 = /(()))]/;',
          'const someRegex = /()a{h}{s}[(a}87(9a9()))]/;',
        ],
        [
          [(0, .other), (19, .regEx), (27, .other)],
          [(0, .other), (18, .regEx), (44, .other)],
        ],
      );
      final context = IndentationContext(
        model,
        const Range(1, 25, 2, 33),
        configurations,
      );
      expect(context.beforeRangeText, 'const someRegex2 = /');
      expect(context.afterRangeText, '879a9/;');
      expect(context.previousLineText, '');
    });
  });

  group('Processed Indent Rules Support - TypeScript/JavaScript', () {
    ProcessedIndentRulesSupport createSupport(
      List<String> lines,
      List<List<_Token>> tokens,
    ) => ProcessedIndentRulesSupport(
      TextVirtualModel(createModel(lines, tokens)),
      configurations.getLanguageConfiguration(_kLanguageId).indentRulesSupport!,
      configurations,
    );

    test('should increase', () {
      final support = createSupport(
        ['const someVar = {', 'const someVar2 = "{"', 'const someVar3 = /*{*/'],
        [
          [(0, .other)],
          [(0, .other), (17, .string)],
          [(0, .other), (17, .comment)],
        ],
      );
      expect(support.shouldIncrease(1), true);
      expect(support.shouldIncrease(2), false);
      expect(support.shouldIncrease(3), false);
    });

    test('should decrease', () {
      final support = createSupport(
        ['}', '"])some text}"', '])*/'],
        [
          [(0, .other)],
          [(0, .string)],
          [(0, .comment)],
        ],
      );
      expect(support.shouldDecrease(1), true);
      expect(support.shouldDecrease(2), false);
      expect(support.shouldDecrease(3), false);
    });

    test('should increase next line', () {
      final support = createSupport(
        ['if()', 'const someString = "if()"', 'const someRegex = /if()/'],
        [
          [(0, .other)],
          [(0, .other), (19, .string)],
          [(0, .other), (18, .regEx)],
        ],
      );
      expect(support.shouldIndentNextLine(1), true);
      expect(support.shouldIndentNextLine(2), false);
      expect(support.shouldIndentNextLine(3), false);
    });
  });
}
