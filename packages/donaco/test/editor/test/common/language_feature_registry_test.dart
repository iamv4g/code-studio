import 'package:donaco/src/base/common/glob.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/language_feature_registry.dart';
import 'package:donaco/src/editor/common/language_selector.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:test/test.dart';

import '../../../base/test/common/utils.dart';

// Upstream has no test of languageFeatureRegistry.ts.
void main() {
  group('LanguageFeatureRegistry', () {
    final store = ensureNoDisposablesAreLeakedInTestSuite();
    final a = _Model('file:///x/a.js', 'a');

    LanguageFeatureRegistry<String> createRegistry(
      Map<String, LanguageSelector> providers, [
      NotebookInfo? Function(ResourceUri uri)? resolver,
    ]) {
      final registry = LanguageFeatureRegistry<String>(resolver);
      providers.forEach(
        (name, selector) => store.add(registry.register(selector, name)),
      );
      return registry;
    }

    test('the best score comes first, then the last registered', () {
      final registry = createRegistry(const {
        'language 1': LanguageFilter(language: 'a'),
        'any 1': LanguageFilter(language: '*'),
        'other': LanguageFilter(language: 'b'),
        'any 2': LanguageFilter(language: '*'),
        'language 2': LanguageFilter(language: 'a'),
      });
      const expected = ['language 2', 'language 1', 'any 2', 'any 1'];
      expect(registry.ordered(a), expected);
      expect(registry.all(a), expected);
      expect(registry.orderedGroups(a), [
        ['language 2', 'language 1'],
        ['any 2', 'any 1'],
      ]);
      expect(registry.has(a), isTrue);
      expect(registry.has(_Model('file:///x/a.js', 'c')), isTrue);
    });

    test('has nothing for a text that no selector fits', () {
      final registry = createRegistry(const {
        'other': LanguageFilter(language: 'b'),
      });
      expect(registry.has(a), isFalse);
      expect(registry.all(a), isEmpty);
      expect(registry.orderedGroups(a), isEmpty);
    });

    test('what is built in comes last among those with the same score', () {
      final registry = createRegistry(const {
        'any': LanguageFilter(language: '*'),
        'language': LanguageFilter(language: 'a'),
        'built in': LanguageFilter(language: 'a', isBuiltin: true),
        // One that is built in is enough.
        'also built in': LanguageFilters([
          LanguageFilter(language: 'a'),
          LanguageFilter(language: 'b', isBuiltin: true),
        ]),
      });
      expect(registry.orderedGroups(a), [
        ['language', 'also built in', 'built in'],
        ['any'],
      ]);
    });

    test('an exclusive provider stands alone, and asks for the others', () {
      final registry = createRegistry(const {
        'language': LanguageFilter(language: 'a'),
        'exclusive': LanguageFilter(language: '*', isExclusive: true),
        'any': LanguageFilter(language: '*'),
      });
      expect(registry.ordered(a), ['exclusive']);
      expect(registry.orderedGroups(a), [
        ['exclusive'],
      ]);
      expect(registry.ordered(a, recursive: true), ['language', 'any']);
      expect(registry.ordered(a), ['exclusive']);
    });

    test('an exclusive provider that does not fit changes nothing', () {
      final registry = createRegistry(const {
        'language': LanguageFilter(language: 'a'),
        'exclusive': LanguageFilter(language: 'b', isExclusive: true),
      });
      expect(registry.ordered(a), ['language']);
    });

    test('a list is exclusive only if all of it is', () {
      const exclusive = LanguageFilter(language: 'a', isExclusive: true);
      final registry = createRegistry(const {
        'language': LanguageFilter(language: 'a'),
        'mixed': LanguageFilters([exclusive, LanguageFilter(language: 'b')]),
      });
      expect(registry.ordered(a), ['mixed', 'language']);
      store.add(
        registry.register(
          const LanguageFilters([exclusive, exclusive]),
          'exclusive',
        ),
      );
      expect(registry.ordered(a), ['exclusive']);
    });

    // Upstream keeps the first or the last registered of them, depending on
    // what it was asked before. See port/notes/languages.md.
    test(
      'all exclusive providers that fit stay, the last registered first',
      () {
        LanguageFilter exclusive(String path) =>
            LanguageFilter(pattern: GlobPattern(path), isExclusive: true);
        final registry = createRegistry({
          'older': exclusive('/x/a.js'),
          'elsewhere': exclusive('/x/b.js'),
          'newer': exclusive('/x/a.js'),
          'language': const LanguageFilter(language: 'a'),
        });
        expect(registry.ordered(a), ['newer', 'older']);
        expect(registry.ordered(_Model('file:///x/b.js', 'a')), ['elsewhere']);
        expect(registry.ordered(a), ['newer', 'older']);
        expect(registry.orderedGroups(a), [
          ['newer', 'older'],
        ]);
        expect(registry.ordered(a, recursive: true), ['language']);
      },
    );

    // Upstream gives the answer for the model before.
    test('sees that a text was opened again with another size', () {
      final registry = createRegistry(const {
        'usual': LanguageFilter(language: 'a'),
        'all models': LanguageFilter(language: 'a', hasAccessToAllModels: true),
      });
      final large = _Model('file:///x/a.js', 'a', isTooLargeForSyncing: true);
      expect(registry.ordered(a), ['all models', 'usual']);
      expect(registry.ordered(large), ['all models']);
      expect(registry.ordered(a), ['all models', 'usual']);
    });

    test('answers for many texts in turn', () {
      final registry = createRegistry({
        for (var i = 0; i < 20; i++)
          '$i': LanguageFilter(pattern: GlobPattern('/x/$i')),
      });
      for (final _ in [1, 2, 3]) {
        for (var i = 0; i < 20; i++) {
          expect(registry.ordered(_Model('file:///x/$i', 'a')), ['$i']);
        }
      }
      final one = _Model('file:///x/1', 'a');
      final two = _Model('file:///x/2', 'a');
      final first = registry.ordered(one);
      expect(registry.ordered(two), ['2']);
      expect(registry.ordered(one), same(first));
      // It does not keep the answers for all texts that were ever open.
      for (var i = 3; i < 20; i++) {
        registry.ordered(_Model('file:///x/$i', 'a'));
      }
      expect(registry.ordered(one), isNot(same(first)));
    });

    test('forgets the oldest answer first', () {
      final registry = createRegistry(const {
        'any': LanguageFilter(language: '*'),
      });
      final models = [for (var i = 0; i < 9; i++) _Model('file:///x/$i', 'a')];
      final answers = [for (final model in models) registry.ordered(model)];
      for (var i = 1; i < 9; i++) {
        expect(registry.ordered(models[i]), same(answers[i]), reason: '$i');
      }
      expect(registry.ordered(models[0]), isNot(same(answers[0])));
    });

    test('sees another language of the same text', () {
      final registry = createRegistry(const {
        'a': LanguageFilter(language: 'a'),
        'b': LanguageFilter(language: 'b'),
      });
      final model = _Model('file:///x/a.js', 'a');
      expect(registry.ordered(model), ['a']);
      model.languageId = 'b';
      expect(registry.ordered(model), ['b']);
    });

    test('asks for the notebook each time', () {
      NotebookInfo? notebook;
      final registry = createRegistry(const {
        'n': LanguageFilter(notebookType: 'n'),
        'folder': LanguageFilter(notebookType: '*', scheme: 'book'),
      }, (uri) => uri == a.uri ? notebook : null);
      expect(registry.ordered(a), isEmpty);
      notebook = NotebookInfo(uri: .parse('file:///x'), type: 'n');
      expect(registry.ordered(a), ['n']);
      notebook = NotebookInfo(uri: .parse('book:/x'), type: 'n');
      expect(registry.ordered(a), ['folder', 'n']);
      notebook = NotebookInfo(uri: .parse('book:/x'), type: 'm');
      expect(registry.ordered(a), ['folder']);
      expect(registry.ordered(_Model('file:///x/b.js', 'a')), isEmpty);
    });

    test('one provider can be registered twice', () {
      final registry = LanguageFeatureRegistry<String>();
      final first = registry.register(const LanguageFilter(language: 'a'), '1');
      store.add(registry.register(const LanguageFilter(language: 'b'), '1'));
      first.dispose();
      expect(registry.ordered(a), isEmpty);
      expect(registry.ordered(_Model('file:///x/a.js', 'b')), ['1']);
    });

    // The snippet controller has the path of its text as the pattern.
    test('a path can have the signs of a pattern', () {
      final registry = createRegistry({
        '1': LanguageFilter(pattern: GlobPattern('/x/[id]{.js')),
      });
      expect(registry.ordered(_Model('file:///x/[id]{.js', 'a')), ['1']);
      expect(registry.ordered(_Model('file:///x/i.js', 'a')), isEmpty);
    });

    test('tells how many there are', () {
      final registry = LanguageFeatureRegistry<String>();
      final counts = <int>[];
      store.add(registry.onDidChange.listen(counts.add));
      final first = registry.register(const LanguageFilter(language: 'a'), '1');
      final second = registry.register(
        const LanguageFilter(language: 'a'),
        '2',
      );
      expect(registry.ordered(a), ['2', '1']);
      first.dispose();
      expect(registry.ordered(a), ['2']);
      second.dispose();
      second.dispose();
      expect(registry.ordered(a), isEmpty);
      expect(counts, [1, 2, 1, 0]);
    });

    test('can be asked and changed while it tells of a change', () {
      final registry = LanguageFeatureRegistry<String>();
      final seen = <List<String>>[];
      var isFirst = true;
      store.add(
        registry.onDidChange.listen((_) {
          seen.add(registry.ordered(a));
          if (isFirst) {
            isFirst = false;
            store.add(
              registry.register(const LanguageFilter(language: 'a'), 'inner'),
            );
          }
        }),
      );
      store.add(
        registry.register(const LanguageFilter(language: 'a'), 'outer'),
      );
      expect(seen, [
        ['outer'],
        ['inner', 'outer'],
      ]);
      expect(registry.ordered(a), ['inner', 'outer']);
    });

    test('a list that was given out stays as it is', () {
      final registry = createRegistry(const {
        '1': LanguageFilter(language: 'a'),
      });
      final ordered = registry.ordered(a);
      final groups = registry.orderedGroups(a);
      store.add(registry.register(const LanguageFilter(language: 'a'), '2'));
      expect(registry.ordered(a), ['2', '1']);
      expect(ordered, ['1']);
      expect(groups, [
        ['1'],
      ]);
      expect(() => ordered.add('3'), throwsUnsupportedError);
      expect(() => groups.first.add('3'), throwsUnsupportedError);
    });

    test('names all providers and languages without a text', () {
      final registry = createRegistry(const {
        '1': LanguageFilter(language: 'a'),
        '2': LanguageFilters([
          LanguageFilter(language: 'b'),
          LanguageFilter(language: 'a'),
          LanguageFilter(scheme: 'file'),
        ]),
        '3': LanguageFilter(language: '*', isExclusive: true),
      });
      registry.ordered(a);
      expect(registry.allNoModel(), ['1', '2', '3']);
      expect(registry.registeredLanguageIds, {'a', 'b', '*'});
    });
  });
}

class _Model(
  String uri,
  @override var String languageId, {
  @override final bool isTooLargeForSyncing = false,
}) implements ITextModel {
  @override
  final ResourceUri uri = .parse(uri);

  @override
  bool get isForSimpleWidget => false;

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}
