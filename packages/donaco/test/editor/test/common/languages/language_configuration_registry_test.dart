import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:donaco/src/platform/configuration/common/configuration.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

// No upstream test covers these files on their own. languageConfiguration.test.ts
// has one for the priorities.
void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();

  LanguageConfigurationService create(Map<String, Object?> settings) =>
      store.add(
        LanguageConfigurationService(
          configurationService: _Settings(settings),
          languageService: _LanguageService(),
        ),
      );

  test('a pair of brackets without two texts is left out', () {
    const pairs = [
      ['{', '}'],
      // Upstream takes these three. With one in `editor.language.brackets`,
      // each call of getLanguageConfiguration throws a TypeError.
      [1, 2],
      ['(', null],
      [
        '[',
        [']'],
      ],
      ['<', '>'],
    ];
    const expected = [(open: '{', close: '}'), (open: '<', close: '>')];
    final config = create({
      'editor.language.brackets': pairs,
      'editor.language.colorizedBracketPairs': pairs,
    }).getLanguageConfiguration('a').underlyingConfig;
    expect(config.brackets, expected);
    expect(config.colorizedBracketPairs, expected);
  });

  test('brackets of a language with rules but without brackets', () {
    final service = create({});
    store
      ..add(
        service.register(
          'a',
          const LanguageConfiguration(
            onEnterRules: [],
            comments: CommentRule(blockComment: (open: '<', close: '>')),
          ),
        ),
      )
      ..add(service.register('b', const LanguageConfiguration()));
    final config = service.getLanguageConfiguration('a');
    expect(config.brackets!.brackets, hasLength(3));
    expect(config.autoClosingPairs.autoClosingPairsOpenByEnd.keys, [
      '(', '{', '[', //
    ]);
    expect(config.comments!.blockCommentStartToken, '<');
    expect(service.getLanguageConfiguration('b').brackets, isNull);
  });

  test('listeners find the new state, and none is left after the end', () {
    final settings = _Settings({});
    final service = LanguageConfigurationService(
      configurationService: settings,
      languageService: _LanguageService(),
    );
    final found = <int?>[];
    store.add(
      service.onDidChange.listen(
        (_) => found.add(
          service
              .getLanguageConfiguration('a')
              .underlyingConfig
              .brackets
              ?.length,
        ),
      ),
    );
    service.getLanguageConfiguration('a');
    const brackets = LanguageConfiguration(brackets: [(open: '{', close: '}')]);
    final registration = service.register('a', brackets);
    registration.dispose();
    settings.values['editor.language.brackets'] = const [
      ['{', '}'],
      ['(', ')'],
    ];
    settings.emitter.fire(const _BracketsChange());
    expect(found, [1, null, 2]);

    expect(settings.emitter.hasListeners, isTrue);
    service.dispose();
    expect(settings.emitter.hasListeners, isFalse);
    settings.emitter.dispose();
  });

  test('a configuration without a priority has 0', () {
    LanguageConfiguration comment(String text) => LanguageConfiguration(
      comments: CommentRule(lineComment: .new(comment: text)),
    );
    final service = create({});
    final registry = store.add(LanguageConfigurationRegistry());
    // Of two with the same priority the later one wins, so that the default
    // comes after a higher one and before a lower one.
    store
      ..add(service.register('a', comment('1'), priority: 1))
      ..add(service.register('a', comment('0')))
      ..add(service.register('b', comment('0')))
      ..add(service.register('b', comment('-1'), priority: -1))
      ..add(service.register('c', comment('-1'), priority: 0))
      ..add(service.register('c', comment('0')))
      ..add(registry.register('a', comment('1'), priority: 1))
      ..add(registry.register('a', comment('0')))
      ..add(registry.register('c', comment('-1'), priority: 0))
      ..add(registry.register('c', comment('0')));
    for (final (language, expected) in [('a', '1'), ('b', '0'), ('c', '0')]) {
      expect(
        service.getLanguageConfiguration(language).comments!.lineCommentToken,
        expected,
      );
    }
    for (final (language, expected) in [('a', '1'), ('c', '0')]) {
      expect(
        registry.getLanguageConfiguration(language)!.comments!.lineCommentToken,
        expected,
      );
    }
    expect(const CommentsConfiguration().lineCommentNoIndent, isFalse);
  });

  test('of two registrations of one configuration the right one ends', () {
    LanguageConfiguration comment(String text) => LanguageConfiguration(
      comments: CommentRule(lineComment: .new(comment: text)),
    );
    final service = create({});
    final first = comment('1');
    String? token() =>
        service.getLanguageConfiguration('a').comments?.lineCommentToken;
    store.add(service.register('a', first));
    store.add(service.register('a', comment('2')));
    final again = service.register('a', first);
    expect(token(), '1');
    again.dispose();
    expect(token(), '2');
  });

  test('of many registrations with one priority the last one counts', () {
    final service = create({});
    // `List.sort` keeps the order of a short list.
    for (var i = 0; i < 100; i++) {
      store.add(
        service.register(
          'a',
          LanguageConfiguration(
            comments: CommentRule(lineComment: .new(comment: '$i')),
          ),
        ),
      );
      expect(
        service.getLanguageConfiguration('a').comments?.lineCommentToken,
        '$i',
      );
    }
  });

  test('the service warns about a leak from 500 listeners on', () {
    final errors = <Object>[];
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    final service = create({});
    runZoned(() {
      for (var i = 0; i < 499; i++) {
        store.add(service.onDidChange.listen((_) {}));
      }
      expect(errors, isEmpty);
      store.add(service.onDidChange.listen((_) {}));
    }, zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}));
    expect(errors.single, isA<ListenerLeakError>());
  });

  test('modesRegistry has plain text', () {
    expect(
      modesRegistry.languages.map((language) => language.id),
      contains(kPlaintextLanguageId),
    );
  });

  test('a language can be taken back', () {
    final registry = store.add(EditorModesRegistry());
    var changes = 0;
    store.add(registry.onDidChangeLanguages.listen((_) => changes++));
    registry.registerLanguage(const LanguageExtensionPoint(id: 'a'));
    final second = registry.registerLanguage(
      const LanguageExtensionPoint(id: 'b'),
    );
    second
      ..dispose()
      ..dispose();
    expect(registry.languages.map((language) => language.id), ['a']);
    expect(changes, 2);

    registry
      ..dispose()
      ..registerLanguage(const LanguageExtensionPoint(id: 'c'));
    expect(changes, 2);
  });

  test('a registry gives no event after its end', () {
    final registry = LanguageConfigurationRegistry();
    var changes = 0;
    store.add(registry.onDidChange.listen((_) => changes++));
    registry
      ..register('a', const .new())
      ..dispose()
      ..register('a', const .new());
    expect(changes, 1);
  });
}

class const _BracketsChange() implements IConfigurationChangeEvent {
  @override
  ConfigurationChange get change =>
      const .new(keys: ['editor.language.brackets'], overrides: []);
}

class _Settings(final Map<String, Object?> values)
    implements IConfigurationService {
  final emitter = Emitter<IConfigurationChangeEvent>();

  @override
  Event<IConfigurationChangeEvent> get onDidChangeConfiguration =>
      emitter.event;

  @override
  Object? getValue(String section, [ConfigurationOverrides? overrides]) =>
      values[section];
}

class _LanguageService() implements ILanguageService {
  @override
  bool isRegisteredLanguageId(String languageId) => true;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
