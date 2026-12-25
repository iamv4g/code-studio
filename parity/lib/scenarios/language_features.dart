import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/glob.dart';
import 'package:donaco/src/editor/common/language_feature_registry.dart';
import 'package:donaco/src/editor/common/language_selector.dart';
import 'package:donaco/src/editor/common/model.dart';

import '../scenario.dart';

/// Covers `languageSelector.ts` and `languageFeatureRegistry.ts`: providers
/// that come and go, and the questions for several texts in between.
///
/// Where the port has a rule of its own, see `port/notes/languages.md`, the
/// input leaves the case out: at most one exclusive provider, and two texts
/// with the same address and language are both synchronized or both not. Without
/// a text the providers and the languages have no order here. Upstream gets a
/// filter with nothing but a language as a plain string, except for an empty one
/// and `*`, which mean something else there if a text has such a language. Some
/// registrations have the same provider. No address differs
/// from a base only in its case, which matters on some systems.
class LanguageFeaturesScenario extends Scenario {
  const LanguageFeaturesScenario();

  @override
  String get name => 'languageFeatures';

  static const _languages = ['', '*', 'a', 'b', 'a', 'b'];

  static const _uris = [
    'file:///x/a.js',
    'file:///x/y/b.js',
    'file:///z/a.js',
    'cell:///x/a.js#1',
    'cell:/x/b.ts',
    'git:x',
    'file:///x/[id].js',
  ];

  static T? _maybe<T>(Rng rng, List<T> values) =>
      rng.below(3) == 0 ? values[rng.below(values.length)] : null;

  static Map<String, Object?> _filter(Rng rng, {required bool isExclusive}) => {
    'language': rng.below(3) == 0
        ? null
        : _languages[rng.below(_languages.length)],
    'scheme': _maybe(rng, const ['', '*', 'file', 'file', 'cell', 'git']),
    'pattern': _maybe(rng, const [
      '', '/x/a.js', '**/*.js', '/x/[a.js', '/x/**', '/x/[id].js', //
    ]),
    'base': _maybe(rng, const ['/x', '/x/', '/x/y/..', '/x/./y']),
    'notebookType': rng.below(8) == 0
        ? const ['', '*', 'n', 'm'][rng.below(4)]
        : null,
    'hasAccessToAllModels': rng.below(3) == 0,
    'exclusive': isExclusive,
    'isBuiltin': rng.below(3) == 0,
  };

  @override
  Object? generate(Rng rng) {
    // The step that registers the exclusive provider, if there is one.
    final exclusive = rng.below(20);
    return {
      // For each address the notebook and whether the text is synchronized.
      'notebooks': [
        for (var i = 0; i < _uris.length; i++)
          rng.below(4) == 0
              ? [_uris[rng.below(_uris.length)], 'nm'[rng.below(2)]]
              : null,
      ],
      'synchronized': [
        for (var i = 0; i < _uris.length; i++) rng.below(4) != 0,
      ],
      'steps': [
        for (var i = 0; i < 12; i++)
          switch (rng.below(8)) {
            < 4 => {
              'register': i == exclusive || rng.below(3) != 0
                  ? _filter(rng, isExclusive: i == exclusive)
                  : [
                      for (var i = rng.below(3); i > 0; i--)
                        _filter(rng, isExclusive: false),
                    ],
            },
            4 => {'dispose': rng.below(6)},
            _ => {
              'uri': rng.below(_uris.length),
              'language': const ['a', 'b', 'a', '', '*'][rng.below(5)],
              'recursive': rng.below(4) == 0,
            },
          },
      ],
    };
  }

  static LanguageSelector _toSelector(Object? raw) => switch (raw) {
    final Map<String, Object?> raw => LanguageFilter(
      language: raw['language'] as String?,
      scheme: raw['scheme'] as String?,
      pattern: switch (raw['pattern']) {
        final String pattern => GlobPattern(
          pattern,
          base: raw['base'] as String?,
        ),
        _ => null,
      },
      notebookType: raw['notebookType'] as String?,
      hasAccessToAllModels: raw['hasAccessToAllModels']! as bool,
      isExclusive: raw['exclusive']! as bool,
      isBuiltin: raw['isBuiltin']! as bool,
    ),
    _ => LanguageFilters([
      for (final filter in raw! as List<Object?>)
        _toSelector(filter) as LanguageFilter,
    ]),
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final uris = _uris.map(ResourceUri.parse).toList();
    final notebooks = [
      for (final raw in input['notebooks']! as List<Object?>)
        if (raw case [final String uri, final String type])
          NotebookInfo(uri: .parse(uri), type: type)
        else
          null,
    ];
    final isSynchronized = (input['synchronized']! as List<Object?>)
        .cast<bool>();

    final registry = LanguageFeatureRegistry<int>(
      (uri) => notebooks[uris.indexOf(uri)],
    );
    final counts = <int>[];
    final listener = registry.onDidChange.listen(counts.add);
    final selectors = <LanguageSelector>[];
    final registrations = <IDisposable>[];
    final answers = <Object?>[];
    for (final step
        in (input['steps']! as List<Object?>).cast<Map<String, Object?>>()) {
      if (step.containsKey('register')) {
        final selector = _toSelector(step['register']);
        registrations.add(registry.register(selector, selectors.length % 5));
        selectors.add(selector);
      } else if (step['dispose'] case final int index) {
        if (index < registrations.length) {
          registrations[index].dispose();
        }
      } else {
        final index = step['uri']! as int;
        final model = _Model(
          uris[index],
          step['language']! as String,
          // Each of the two makes a text one that is not synchronized.
          isTooLargeForSyncing: !isSynchronized[index] && index.isEven,
          isForSimpleWidget: !isSynchronized[index] && index.isOdd,
        );
        answers.add({
          'ordered': registry.ordered(
            model,
            recursive: step['recursive']! as bool,
          ),
          'all': registry.all(model),
          'groups': registry.orderedGroups(model),
          'has': registry.has(model),
          'scores': [
            for (final selector in selectors)
              selector.score(
                model.uri,
                model.languageId,
                isSynchronized: isSynchronized[index],
                notebook: notebooks[index],
              ),
          ],
          'allNoModel': registry.allNoModel()..sort(),
          'languages': [...registry.registeredLanguageIds]..sort(),
        });
      }
    }
    for (final registration in registrations) {
      registration.dispose();
    }
    listener.dispose();
    return {'answers': answers, 'counts': counts};
  }
}

class _Model(
  @override final ResourceUri uri,
  @override final String languageId, {
  @override required final bool isTooLargeForSyncing,
  @override required final bool isForSimpleWidget,
}) implements ITextModel {
  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}
