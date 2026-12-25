import 'package:donaco/src/base/common/glob.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/language_feature_registry.dart';
import 'package:donaco/src/editor/common/language_selector.dart';
import 'package:donaco/src/editor/common/model.dart';

import 'measure.dart';

/// The same work as in `language_features.ts`: to find the providers of a
/// feature for a text, as each key does it for several features, and to match
/// the patterns of their selectors.
void main() {
  _measurePatterns();
  for (final count in [1, 10, 100]) {
    _measureRegistry(count);
  }
}

void _measurePatterns() {
  const path =
      '/home/user/work/project/packages/editor/lib/src/view/lines.dart';
  final deep = '/${'folder/' * 40}file.dart';
  for (final (name, pattern, path) in [
    ('**/*.dart', '**/*.dart', path),
    ('**/lines.dart', '**/lines.dart', path),
    ('**/view/lines.dart', '**/view/lines.dart', path),
    ('**/*.{ts,js,dart}', '**/*.{ts,js,dart}', path),
    ('**/lib/**/*.dart', '**/lib/**/*.dart', path),
    ('**/src/*/l*.dart', '**/src/*/l*.dart', path),
    ('**/l[a-z]nes.*', '**/l[a-z]nes.*', path),
    ('no match, **/test/**/*_test.dart', '**/test/**/*_test.dart', path),
    ('no match, 3 times ** in 40 folders', '**/folder/**/x/**/*.ts', deep),
  ]) {
    final glob = GlobPattern(pattern);
    check('match $name', glob.matches(path));
    measure('match $name', 1000, (_) {
      var result = 0;
      for (var i = 0; i < 1000; i++) {
        if (glob.matches(path)) {
          result++;
        }
      }
      keep(result);
    });
  }

  final patterns = [for (var i = 0; i < 1000; i++) '**/lib$i/**/*.{dart,ts}'];
  measure('first match of a new pattern', 1000, (run) {
    var result = 0;
    for (final pattern in patterns) {
      if (GlobPattern('$pattern$run').matches(path)) {
        result++;
      }
    }
    keep(result);
  });
}

void _measureRegistry(int count) {
  final registry = LanguageFeatureRegistry<int>();
  for (var i = 0; i < count; i++) {
    registry.register(switch (i % 4) {
      0 => LanguageFilter(language: i % 8 == 0 ? 'dart' : 'language$i'),
      1 => LanguageFilter(
        language: 'dart',
        scheme: i % 8 == 1 ? 'file' : 'git',
      ),
      2 => LanguageFilter(pattern: GlobPattern('**/*.dart')),
      _ => const LanguageFilters([
        LanguageFilter(language: 'typescript'),
        LanguageFilter(language: '*', isBuiltin: true),
      ]),
    }, i);
  }
  final models = [
    for (var i = 0; i < 2; i++)
      _Model(.parse('file:///home/user/work/project/lib/file$i.dart')),
  ];
  check('$count providers', registry.ordered(models[0]).join(' '));
  for (final (name, mask) in [('1 text', 0), ('2 texts in turn', 1)]) {
    measure('$count providers, ordered for $name', 1000, (_) {
      var result = 0;
      for (var i = 0; i < 1000; i++) {
        result += registry.ordered(models[i & mask]).length;
      }
      keep(result);
    });
    measure('$count providers, has and all for $name', 1000, (_) {
      var result = 0;
      for (var i = 0; i < 1000; i++) {
        if (registry.has(models[i & mask])) {
          result += registry.all(models[i & mask]).length;
        }
      }
      keep(result);
    });
  }
  measure('$count providers, one more and away again', 100, (_) {
    for (var i = 0; i < 100; i++) {
      registry.register(const LanguageFilter(language: 'x'), -1).dispose();
    }
  });
}

class _Model(@override final ResourceUri uri) implements ITextModel {
  @override
  String get languageId => 'dart';

  @override
  bool get isTooLargeForSyncing => false;

  @override
  bool get isForSimpleWidget => false;

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}
