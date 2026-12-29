import 'package:dextmate/src/grammar/grammar_dependencies.dart';
import 'package:test/test.dart';

void main() {
  test('an include names a grammar, a rule, or a rule of a grammar', () {
    String nameOf(String include) => switch (IncludeReference.parse(include)) {
      BaseReference() => 'base',
      SelfReference() => 'self',
      RelativeReference(:final ruleName) => 'rule $ruleName',
      TopLevelReference(:final scopeName) => 'grammar $scopeName',
      TopLevelRepositoryReference(:final scopeName, :final ruleName) =>
        'rule $ruleName of $scopeName',
    };
    expect(nameOf(r'$base'), 'base');
    expect(nameOf(r'$self'), 'self');
    expect(nameOf(r'$selfish'), r'grammar $selfish');
    expect(nameOf(r'#$base'), 'base');
    expect(nameOf(r'#$self'), 'self');
    expect(nameOf(r'source.js#$base'), 'base');
    expect(nameOf(r'source.js#$self'), 'grammar source.js');
    expect(nameOf(''), 'rule ');
    expect(nameOf('#a#b'), 'rule a#b');
    expect(nameOf('#'), 'rule ');
    expect(nameOf('source.js'), 'grammar source.js');
    expect(nameOf('source.js#'), 'grammar source.js');
    expect(nameOf('source.js##'), 'rule # of source.js');
    expect(nameOf('source.js#a#b'), 'rule a#b of source.js');
  });
}
