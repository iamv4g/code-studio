import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/indent_rules.dart';
import 'package:test/test.dart';

void main() {
  test('getIndentMetadata combines what the rules say', () {
    final support = IndentRulesSupport(
      IndentationRule(
        increaseIndentPattern: RegExp('i'),
        decreaseIndentPattern: RegExp('d'),
        indentNextLinePattern: RegExp('n'),
        unIndentedLinePattern: RegExp('u'),
      ),
    );
    expect(support.getIndentMetadata(''), IndentMetadata.none);
    for (final (text, metadata) in const [
      ('i', IndentMetadata.increase),
      ('d', IndentMetadata.decrease),
      ('n', IndentMetadata.indentNextLine),
      ('u', IndentMetadata.unindent),
    ]) {
      expect(support.getIndentMetadata(text), metadata);
      expect(support.shouldIncrease(text), text == 'i');
      expect(support.shouldDecrease(text), text == 'd');
      expect(support.shouldIndentNextLine(text), text == 'n');
      expect(support.shouldIgnore(text), text == 'u');
    }
    final all = support.getIndentMetadata('idnu');
    expect(all.value, 15);
    expect(all.contains(.increase), isTrue);
    expect(support.getIndentMetadata('id').contains(.unindent), isFalse);
    expect(
      support
          .getIndentMetadata('id')
          .contains(IndentMetadata.increase | .unindent),
      isTrue,
    );
  });

  test('without the optional rules', () {
    final support = IndentRulesSupport(
      IndentationRule(
        increaseIndentPattern: RegExp('i'),
        decreaseIndentPattern: RegExp('d'),
      ),
    );
    expect(
      support.getIndentMetadata('idnu'),
      IndentMetadata.increase | IndentMetadata.decrease,
    );
  });
}
