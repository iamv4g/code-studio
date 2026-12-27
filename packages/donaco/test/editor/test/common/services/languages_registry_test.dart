// Upstream: src/vs/editor/test/common/services/languagesRegistry.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/services/languages_registry.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  LanguagesRegistry createRegistry() {
    final registry = LanguagesRegistry(usesModesRegistry: false);
    addTearDown(registry.dispose);
    return registry;
  }

  void register(LanguagesRegistry registry, LanguageExtensionPoint language) =>
      registry.dynamicLanguages = [...registry.dynamicLanguages, language];

  List<(String, String)> names(LanguagesRegistry registry) => [
    for (final LanguageNameIdPair(:languageName, :languageId)
        in registry.sortedRegisteredLanguageNames)
      (languageName, languageId),
  ];

  test('output language does not have a name', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'outputLangId',
      extensions: [],
      aliases: [],
      mimetypes: ['outputLanguageMimeType'],
    ));

    expect(names(registry), []);

  });

  test('language with alias does have a name', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'langId',
      extensions: [],
      aliases: ['LangName'],
      mimetypes: ['bla'],
    ));

    expect(names(registry), [{ languageName: 'LangName', languageId: 'langId' ));
    expect(registry.getLanguageName('langId'), 'LangName');

  });

  test('language without alias gets a name', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'langId',
      extensions: [],
      mimetypes: ['bla'],
    ));

    expect(names(registry), [{ languageName: 'langId', languageId: 'langId' ));
    expect(registry.getLanguageName('langId'), 'langId');

  });

  test('bug #4360: f# not shown in status bar', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'langId',
      extensions: ['.ext1'],
      aliases: ['LangName'],
      mimetypes: ['bla'],
    ));

    register(registry, const LanguageExtensionPoint(
      id: 'langId',
      extensions: ['.ext2'],
      aliases: [],
      mimetypes: ['bla'],
    ));

    expect(names(registry), [{ languageName: 'LangName', languageId: 'langId' ));
    expect(registry.getLanguageName('langId'), 'LangName');

  });

  test('issue #5278: Extension cannot override language name anymore', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'langId',
      extensions: ['.ext1'],
      aliases: ['LangName'],
      mimetypes: ['bla'],
    ));

    register(registry, const LanguageExtensionPoint(
      id: 'langId',
      extensions: ['.ext2'],
      aliases: ['BetterLanguageName'],
      mimetypes: ['bla'],
    ));

    expect(names(registry), [{ languageName: 'BetterLanguageName', languageId: 'langId' ));
    expect(registry.getLanguageName('langId'), 'BetterLanguageName');

  });

  test('mimetypes are generated if necessary', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'langId'
    ));

    expect(registry.getMimeType('langId'), 'text/x-langId');

  });

  test('first mimetype wins', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'langId',
      mimetypes: ['text/langId', 'text/langId2']
    ));

    expect(registry.getMimeType('langId'), 'text/langId');

  });

  test('first mimetype wins 2', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'langId'
    ));

    register(registry, const LanguageExtensionPoint(
      id: 'langId',
      mimetypes: ['text/langId']
    ));

    expect(registry.getMimeType('langId'), 'text/x-langId');

  });

  test('aliases', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'a'
    ));

    expect(names(registry), [{ languageName: 'a', languageId: 'a' ));
    expect(registry.getLanguageIdByLanguageName('a'), 'a');
    expect(registry.getLanguageName('a'), 'a');

    register(registry, const LanguageExtensionPoint(
      id: 'a',
      aliases: ['A1', 'A2']
    ));

    expect(names(registry), [{ languageName: 'A1', languageId: 'a' ));
    expect(registry.getLanguageIdByLanguageName('a'), 'a');
    expect(registry.getLanguageIdByLanguageName('a1'), 'a');
    expect(registry.getLanguageIdByLanguageName('a2'), 'a');
    expect(registry.getLanguageName('a'), 'A1');

    register(registry, const LanguageExtensionPoint(
      id: 'a',
      aliases: ['A3', 'A4']
    ));

    expect(names(registry), [{ languageName: 'A3', languageId: 'a' ));
    expect(registry.getLanguageIdByLanguageName('a'), 'a');
    expect(registry.getLanguageIdByLanguageName('a1'), 'a');
    expect(registry.getLanguageIdByLanguageName('a2'), 'a');
    expect(registry.getLanguageIdByLanguageName('a3'), 'a');
    expect(registry.getLanguageIdByLanguageName('a4'), 'a');
    expect(registry.getLanguageName('a'), 'A3');

  });

  test('empty aliases array means no alias', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'a'
    ));

    expect(names(registry), [{ languageName: 'a', languageId: 'a' ));
    expect(registry.getLanguageIdByLanguageName('a'), 'a');
    expect(registry.getLanguageName('a'), 'a');

    register(registry, const LanguageExtensionPoint(
      id: 'b',
      aliases: []
    ));

    expect(names(registry), [{ languageName: 'a', languageId: 'a' ));
    expect(registry.getLanguageIdByLanguageName('a'), 'a');
    expect(registry.getLanguageIdByLanguageName('b'), 'b');
    expect(registry.getLanguageName('a'), 'a');
    expect(registry.getLanguageName('b'), null);

  });

  test('extensions', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'a',
      aliases: ['aName'],
      extensions: ['aExt']
    ));

    expect(registry.getExtensions('a'), ['aExt']);

    register(registry, const LanguageExtensionPoint(
      id: 'a',
      extensions: ['aExt2']
    ));

    expect(registry.getExtensions('a'), ['aExt', 'aExt2']);

  });

  test('extensions of primary language registration come first', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'a',
      extensions: ['aExt3']
    ));

    expect(registry.getExtensions('a')[0], 'aExt3');

    register(registry, LanguageExtensionPoint(
      id: 'a',
      configuration: ResourceUri.file('conf.json'),
      extensions: ['aExt']
    ));

    expect(registry.getExtensions('a')[0], 'aExt');

    register(registry, const LanguageExtensionPoint(
      id: 'a',
      extensions: ['aExt2']
    ));

    expect(registry.getExtensions('a')[0], 'aExt');

  });

  test('filenames', () {
    final registry = createRegistry();

    register(registry, const LanguageExtensionPoint(
      id: 'a',
      aliases: ['aName'],
      filenames: ['aFilename']
    ));

    expect(registry.getFilenames('a'), ['aFilename']);

    register(registry, const LanguageExtensionPoint(
      id: 'a',
      filenames: ['aFilename2']
    ));

    expect(registry.getFilenames('a'), ['aFilename', 'aFilename2']);

  });

  test('configuration', () {
    final registry = createRegistry();

    register(registry, LanguageExtensionPoint(
      id: 'a',
      aliases: ['aName'],
      configuration: ResourceUri.file('/path/to/aFilename')
    ));

    expect(registry.getConfigurationFiles('a'), [ResourceUri.file('/path/to/aFilename')]);
    expect(registry.getConfigurationFiles('aname'), []);
    expect(registry.getConfigurationFiles('aName'), []);

    register(registry, LanguageExtensionPoint(
      id: 'a',
      configuration: ResourceUri.file('/path/to/aFilename2')
    ));

    expect(registry.getConfigurationFiles('a'), [ResourceUri.file('/path/to/aFilename'), ResourceUri.file('/path/to/aFilename2')]);
    expect(registry.getConfigurationFiles('aname'), []);
    expect(registry.getConfigurationFiles('aName'), []);

  });
}
