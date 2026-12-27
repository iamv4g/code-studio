// Upstream: src/vs/editor/test/common/services/languagesRegistry.test.ts
import 'dart:async';

import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/services/languages_registry.dart';
import 'package:test/test.dart';

LanguagesRegistry createRegistry() {
  final registry = LanguagesRegistry(usesModesRegistry: false);
  addTearDown(registry.dispose);
  return registry;
}

extension on LanguagesRegistry {
  void register(LanguageExtensionPoint definition) =>
      dynamicLanguages = [...dynamicLanguages, definition];
}

List<(String, String)> namesOf(LanguagesRegistry registry) => [
  for (final it in registry.sortedRegisteredLanguageNames)
    (it.languageName, it.languageId),
];

void main() {
  group('LanguagesRegistry', () {
    test('output language does not have a name', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(
          id: 'outputLangId',
          extensions: [],
          aliases: [],
          mimetypes: ['outputLanguageMimeType'],
        ),
      );

      expect(namesOf(registry), isEmpty);
    });

    test('language with alias does have a name', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(
          id: 'langId',
          extensions: [],
          aliases: ['LangName'],
          mimetypes: ['bla'],
        ),
      );

      expect(namesOf(registry), [('LangName', 'langId')]);
      expect(registry.getLanguageName('langId'), 'LangName');
    });

    test('language without alias gets a name', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(
          id: 'langId',
          extensions: [],
          mimetypes: ['bla'],
        ),
      );

      expect(namesOf(registry), [('langId', 'langId')]);
      expect(registry.getLanguageName('langId'), 'langId');
    });

    test('bug #4360: f# not shown in status bar', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(
          id: 'langId',
          extensions: ['.ext1'],
          aliases: ['LangName'],
          mimetypes: ['bla'],
        ),
      );

      registry.register(
        const LanguageExtensionPoint(
          id: 'langId',
          extensions: ['.ext2'],
          aliases: [],
          mimetypes: ['bla'],
        ),
      );

      expect(namesOf(registry), [('LangName', 'langId')]);
      expect(registry.getLanguageName('langId'), 'LangName');
    });

    test('issue #5278: Extension cannot override language name anymore', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(
          id: 'langId',
          extensions: ['.ext1'],
          aliases: ['LangName'],
          mimetypes: ['bla'],
        ),
      );

      registry.register(
        const LanguageExtensionPoint(
          id: 'langId',
          extensions: ['.ext2'],
          aliases: ['BetterLanguageName'],
          mimetypes: ['bla'],
        ),
      );

      expect(namesOf(registry), [('BetterLanguageName', 'langId')]);
      expect(registry.getLanguageName('langId'), 'BetterLanguageName');
    });

    test('mimetypes are generated if necessary', () {
      final registry = createRegistry();

      registry.register(const LanguageExtensionPoint(id: 'langId'));

      expect(registry.getMimeType('langId'), 'text/x-langId');
    });

    test('first mimetype wins', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(
          id: 'langId',
          mimetypes: ['text/langId', 'text/langId2'],
        ),
      );

      expect(registry.getMimeType('langId'), 'text/langId');
    });

    test('first mimetype wins 2', () {
      final registry = createRegistry();

      registry.register(const LanguageExtensionPoint(id: 'langId'));

      registry.register(
        const LanguageExtensionPoint(id: 'langId', mimetypes: ['text/langId']),
      );

      expect(registry.getMimeType('langId'), 'text/x-langId');
    });

    test('aliases', () {
      final registry = createRegistry();

      registry.register(const LanguageExtensionPoint(id: 'a'));

      expect(namesOf(registry), [('a', 'a')]);
      expect(registry.getLanguageIdByLanguageName('a'), 'a');
      expect(registry.getLanguageName('a'), 'a');

      registry.register(
        const LanguageExtensionPoint(id: 'a', aliases: ['A1', 'A2']),
      );

      expect(namesOf(registry), [('A1', 'a')]);
      expect(registry.getLanguageIdByLanguageName('a'), 'a');
      expect(registry.getLanguageIdByLanguageName('a1'), 'a');
      expect(registry.getLanguageIdByLanguageName('a2'), 'a');
      expect(registry.getLanguageName('a'), 'A1');

      registry.register(
        const LanguageExtensionPoint(id: 'a', aliases: ['A3', 'A4']),
      );

      expect(namesOf(registry), [('A3', 'a')]);
      expect(registry.getLanguageIdByLanguageName('a'), 'a');
      expect(registry.getLanguageIdByLanguageName('a1'), 'a');
      expect(registry.getLanguageIdByLanguageName('a2'), 'a');
      expect(registry.getLanguageIdByLanguageName('a3'), 'a');
      expect(registry.getLanguageIdByLanguageName('a4'), 'a');
      expect(registry.getLanguageName('a'), 'A3');
    });

    test('empty aliases array means no alias', () {
      final registry = createRegistry();

      registry.register(const LanguageExtensionPoint(id: 'a'));

      expect(namesOf(registry), [('a', 'a')]);
      expect(registry.getLanguageIdByLanguageName('a'), 'a');
      expect(registry.getLanguageName('a'), 'a');

      registry.register(const LanguageExtensionPoint(id: 'b', aliases: []));

      expect(namesOf(registry), [('a', 'a')]);
      expect(registry.getLanguageIdByLanguageName('a'), 'a');
      expect(registry.getLanguageIdByLanguageName('b'), 'b');
      expect(registry.getLanguageName('a'), 'a');
      expect(registry.getLanguageName('b'), null);
    });

    test('extensions', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(
          id: 'a',
          aliases: ['aName'],
          extensions: ['aExt'],
        ),
      );

      expect(registry.getExtensions('a'), ['aExt']);

      registry.register(
        const LanguageExtensionPoint(id: 'a', extensions: ['aExt2']),
      );

      expect(registry.getExtensions('a'), ['aExt', 'aExt2']);
    });

    test('extensions of primary language registration come first', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(id: 'a', extensions: ['aExt3']),
      );

      expect(registry.getExtensions('a')[0], 'aExt3');

      registry.register(
        LanguageExtensionPoint(
          id: 'a',
          configuration: ResourceUri.file('conf.json'),
          extensions: ['aExt'],
        ),
      );

      expect(registry.getExtensions('a')[0], 'aExt');

      registry.register(
        const LanguageExtensionPoint(id: 'a', extensions: ['aExt2']),
      );

      expect(registry.getExtensions('a')[0], 'aExt');
    });

    test('filenames', () {
      final registry = createRegistry();

      registry.register(
        const LanguageExtensionPoint(
          id: 'a',
          aliases: ['aName'],
          filenames: ['aFilename'],
        ),
      );

      expect(registry.getFilenames('a'), ['aFilename']);

      registry.register(
        const LanguageExtensionPoint(id: 'a', filenames: ['aFilename2']),
      );

      expect(registry.getFilenames('a'), ['aFilename', 'aFilename2']);
    });

    test('configuration', () {
      final registry = createRegistry();

      registry.register(
        LanguageExtensionPoint(
          id: 'a',
          aliases: ['aName'],
          configuration: ResourceUri.file('/path/to/aFilename'),
        ),
      );

      expect(registry.getConfigurationFiles('a'), [
        ResourceUri.file('/path/to/aFilename'),
      ]);
      expect(registry.getConfigurationFiles('aname'), isEmpty);
      expect(registry.getConfigurationFiles('aName'), isEmpty);

      registry.register(
        LanguageExtensionPoint(
          id: 'a',
          configuration: ResourceUri.file('/path/to/aFilename2'),
        ),
      );

      expect(registry.getConfigurationFiles('a'), [
        ResourceUri.file('/path/to/aFilename'),
        ResourceUri.file('/path/to/aFilename2'),
      ]);
      expect(registry.getConfigurationFiles('aname'), isEmpty);
      expect(registry.getConfigurationFiles('aName'), isEmpty);
    });
  });

  group('of donaco', () {
    test('a language without a type of file can be found by its own', () {
      final registry = createRegistry()
        ..register(const LanguageExtensionPoint(id: 'a', mimetypes: []))
        ..register(
          const LanguageExtensionPoint(id: 'b', mimetypes: ['x/b', 'x/c']),
        );
      expect(registry.getLanguageIdByMimeType('text/x-a'), 'a');
      expect(registry.getLanguageIdByMimeType('x/c'), 'b');
      expect(registry.getLanguageIdByMimeType('x/d'), null);
      expect(registry.getLanguageIdByMimeType(null), null);
      expect(registry.isRegisteredLanguageId('a'), true);
      expect(registry.isRegisteredLanguageId('A'), false);
      expect(registry.registeredLanguageIds, ['a', 'b']);
      expect(registry.getMimeType('c'), null);
      expect(registry.getExtensions('c'), isEmpty);
      expect(registry.getFilenames('c'), isEmpty);
    });

    test('the first icon stays', () {
      final light = ResourceUri.file('light'), dark = ResourceUri.file('dark');
      final icon = LanguageIcon(light: light, dark: dark);
      final registry = createRegistry()
        ..register(const LanguageExtensionPoint(id: 'a'))
        ..register(LanguageExtensionPoint(id: 'a', icon: icon))
        ..register(
          LanguageExtensionPoint(
            id: 'a',
            icon: LanguageIcon(light: dark, dark: light),
          ),
        );
      expect(registry.getIcon('a'), same(icon));
    });

    test('names are in order without regard to case', () {
      final registry = createRegistry();
      for (final id in ['b', 'C', 'B', 'a', 'c']) {
        registry.register(LanguageExtensionPoint(id: id));
      }
      expect(namesOf(registry).map((it) => it.$1), ['a', 'b', 'B', 'C', 'c']);
    });

    test('the languages that come and go', () {
      final registry = createRegistry();
      var changes = 0;
      registry.onDidChange.listen((_) => changes++);
      registry.dynamicLanguages = const [
        LanguageExtensionPoint(id: 'a', extensions: ['.x']),
      ];
      final uri = ResourceUri.file('/f.X');
      expect(registry.guessLanguageIdByFilepathOrFirstLine(uri), 'a');
      final number = registry.languageIdCodec.encodeLanguageId('a');
      registry.dynamicLanguages = const [];
      expect(registry.guessLanguageIdByFilepathOrFirstLine(uri), null);
      expect(registry.registeredLanguageIds, isEmpty);
      // Tokens still have its number.
      expect(registry.languageIdCodec.decodeLanguageId(number), 'a');
      expect(changes, 2);
    });

    test('hears no more of the languages after its end', () {
      final registry = LanguagesRegistry();
      var changes = 0;
      registry.onDidChange.listen((_) => changes++);
      registry.dispose();
      final registration = registry.registerLanguage(
        const LanguageExtensionPoint(id: 'late'),
      );
      addTearDown(registration.dispose);
      expect(changes, 0);
      expect(registry.isRegisteredLanguageId('late'), false);
      // Nobody can listen to it either.
      registry.onDidChange.listen((_) => changes++);
      registry.dynamicLanguages = const [];
      expect(changes, 0);
    });

    test('nobody changes its lists from outside', () {
      final registry = createRegistry();
      final definitions = [
        const LanguageExtensionPoint(
          id: 'a',
          extensions: ['.a'],
          filenames: ['a'],
        ),
      ];
      registry.dynamicLanguages = definitions;
      definitions.clear();
      expect(registry.registeredLanguageIds, ['a']);
      expect(registry.dynamicLanguages.clear, throwsUnsupportedError);
      expect(registry.getExtensions('a').clear, throwsUnsupportedError);
      expect(registry.getFilenames('a').clear, throwsUnsupportedError);
      expect(registry.getConfigurationFiles('a').clear, throwsUnsupportedError);
    });

    test('an empty type of file is none', () {
      final registry = createRegistry()
        ..register(const LanguageExtensionPoint(id: 'a', mimetypes: ['']))
        ..register(const LanguageExtensionPoint(id: 'b', mimetypes: ['', 'x']));
      expect(registry.getLanguageIdByMimeType('text/x-a'), 'a');
      expect(registry.getMimeType('a'), 'text/x-a');
      expect(registry.getLanguageIdByMimeType('text/x-b'), 'b');
      expect(registry.getLanguageIdByMimeType('x'), 'b');
      expect(registry.getMimeType('b'), 'x');
      expect(registry.getLanguageIdByMimeType(''), null);
    });

    test('a language that has gone stays until the next change', () {
      final registry = LanguagesRegistry();
      addTearDown(registry.dispose);
      registry
          .registerLanguage(const LanguageExtensionPoint(id: 'short'))
          .dispose();
      expect(registry.isRegisteredLanguageId('short'), true);
      registry.dynamicLanguages = const [LanguageExtensionPoint(id: 'a')];
      expect(registry.registeredLanguageIds, ['plaintext', 'a']);
    });

    test('an expression for the first line that is wrong', () {
      final printed = <String>[];
      runZoned(
        () {
          final registry = createRegistry()
            ..register(const LanguageExtensionPoint(id: 'a', firstLine: '('))
            ..register(const LanguageExtensionPoint(id: 'b', firstLine: 'x*'))
            ..register(const LanguageExtensionPoint(id: 'c', firstLine: 'yy'));
          String? idOf(String line) =>
              registry.guessLanguageIdByFilepathOrFirstLine(
                ResourceUri.file('f'),
                line,
              );
          expect(idOf('yyz'), 'c');
          expect(idOf('zyy'), null);
          expect(idOf('x'), null);
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printed.add(line),
        ),
      );
      expect(printed, everyElement(startsWith('[a]: Invalid')));
      expect(printed, isNotEmpty);
    });

    test('warns when two languages want the same files, if asked to', () {
      for (final warns in [true, false]) {
        final printed = <String>[];
        runZoned(
          () {
            final registry = warns
                ? LanguagesRegistry(
                    usesModesRegistry: false,
                    warnsOnOverwrite: true,
                  )
                : LanguagesRegistry(usesModesRegistry: false);
            addTearDown(registry.dispose);
            registry
              ..dynamicLanguages = const [
                LanguageExtensionPoint(id: 'a', extensions: ['.x']),
                LanguageExtensionPoint(id: 'b', extensions: ['.x']),
              ]
              ..registeredLanguageIds;
          },
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, line) => printed.add(line),
          ),
        );
        expect(printed, [
          if (warns) startsWith('Overwriting extension <<.x>> to now point'),
        ]);
      }
    });

    test('warns of a leak when 200 listen', () async {
      final registry = createRegistry();
      final errors = <Object>[];
      Future<void> listen(int count) async {
        runZonedGuarded(
          () {
            for (var i = 0; i < count; i++) {
              registry.onDidChange.listen((_) {});
            }
          },
          (error, _) => errors.add(error),
          zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
        );
        await pumpEventQueue();
      }

      await listen(199);
      expect(errors, isEmpty);
      await listen(1);
      expect(errors, [isA<ListenerLeakError>()]);
    });

    test('a language beyond the numbers of tokens counts as unknown', () {
      final codec = LanguageIdCodec();
      for (var i = 2; i < 300; i++) {
        codec.register('$i');
      }
      expect(codec.encodeLanguageId('255').value, 255);
      expect(codec.decodeLanguageId(codec.encodeLanguageId('255')), '255');
      expect(codec.encodeLanguageId('256'), LanguageId.nullLanguage);
      expect(codec.encodeLanguageId('no'), LanguageId.nullLanguage);
      expect(codec.encodeLanguageId('plaintext'), LanguageId.plainText);
    });
  });
}
