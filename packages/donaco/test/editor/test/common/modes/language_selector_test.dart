// Upstream: src/vs/editor/test/common/modes/languageSelector.test.ts
import 'package:donaco/src/base/common/glob.dart';
import 'package:donaco/src/base/common/platform.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/language_selector.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

final _model = (
  language: 'farboo',
  uri: ResourceUri.parse('file:///testbed/file.fb'),
);

int _score(
  LanguageSelector selector,
  ResourceUri uri,
  String languageId, {
  bool isSynchronized = true,
  NotebookInfo? notebook,
}) => selector.score(
  uri,
  languageId,
  isSynchronized: isSynchronized,
  notebook: notebook,
);

void main() {
  group('LanguageSelector', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('score, invalid selector', () {
      // The type does not allow null, which upstream tests too.
      expect(_score(const LanguageFilter(), _model.uri, _model.language), 0);
      expect(
        _score(const LanguageFilter(language: ''), _model.uri, _model.language),
        0,
      );
    });

    test('score, any language', () {
      expect(
        _score(
          const LanguageFilter(language: '*'),
          _model.uri,
          _model.language,
        ),
        5,
      );
      expect(
        _score(
          const LanguageFilter(language: '*'),
          _model.uri,
          _model.language,
        ),
        5,
      );

      expect(
        _score(
          const LanguageFilter(language: '*'),
          ResourceUri.parse('foo:bar'),
          _model.language,
        ),
        5,
      );
      expect(
        _score(
          const LanguageFilter(language: 'farboo'),
          ResourceUri.parse('foo:bar'),
          _model.language,
        ),
        10,
      );
    });

    test('score, default schemes', () {
      final uri = ResourceUri.parse('git:foo/file.txt');
      const language = 'farboo';

      expect(_score(const LanguageFilter(language: '*'), uri, language), 5);
      expect(
        _score(const LanguageFilter(language: 'farboo'), uri, language),
        10,
      );
      expect(
        _score(
          const LanguageFilter(language: 'farboo', scheme: ''),
          uri,
          language,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(language: 'farboo', scheme: 'git'),
          uri,
          language,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(language: 'farboo', scheme: '*'),
          uri,
          language,
        ),
        10,
      );
      expect(
        _score(const LanguageFilter(language: 'farboo'), uri, language),
        10,
      );
      expect(_score(const LanguageFilter(language: '*'), uri, language), 5);

      expect(_score(const LanguageFilter(scheme: '*'), uri, language), 5);
      expect(_score(const LanguageFilter(scheme: 'git'), uri, language), 10);
    });

    test('score, filter', () {
      expect(
        _score(
          const LanguageFilter(language: 'farboo'),
          _model.uri,
          _model.language,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(language: 'farboo'),
          _model.uri,
          _model.language,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(language: 'farboo', scheme: 'file'),
          _model.uri,
          _model.language,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(language: 'farboo', scheme: 'http'),
          _model.uri,
          _model.language,
        ),
        0,
      );

      expect(
        _score(
          LanguageFilter(pattern: GlobPattern('**/*.fb')),
          _model.uri,
          _model.language,
        ),
        10,
      );
      expect(
        _score(
          LanguageFilter(pattern: GlobPattern('**/*.fb'), scheme: 'file'),
          _model.uri,
          _model.language,
        ),
        10,
      );
      expect(
        _score(
          LanguageFilter(pattern: GlobPattern('**/*.fb')),
          ResourceUri.parse('foo:bar'),
          _model.language,
        ),
        0,
      );
      expect(
        _score(
          LanguageFilter(pattern: GlobPattern('**/*.fb'), scheme: 'foo'),
          ResourceUri.parse('foo:bar'),
          _model.language,
        ),
        0,
      );

      final doc = (
        uri: ResourceUri.parse('git:/my/file.js'),
        langId: 'javascript',
      );
      expect(
        _score(
          const LanguageFilter(language: 'javascript'),
          doc.uri,
          doc.langId,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(language: 'javascript', scheme: 'git'),
          doc.uri,
          doc.langId,
        ),
        10,
      );
      expect(
        _score(const LanguageFilter(language: '*'), doc.uri, doc.langId),
        5,
      );
      expect(
        _score(const LanguageFilter(language: 'fooLang'), doc.uri, doc.langId),
        0,
      );
      expect(
        _score(
          const LanguageFilters([
            LanguageFilter(language: 'fooLang'),
            LanguageFilter(language: '*'),
          ]),
          doc.uri,
          doc.langId,
        ),
        5,
      );
    });

    test('score, max(filters)', () {
      const match = LanguageFilter(language: 'farboo', scheme: 'file');
      const fail = LanguageFilter(language: 'farboo', scheme: 'http');

      expect(_score(match, _model.uri, _model.language), 10);
      expect(_score(fail, _model.uri, _model.language), 0);
      expect(
        _score(
          const LanguageFilters([match, fail]),
          _model.uri,
          _model.language,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilters([fail, fail]),
          _model.uri,
          _model.language,
        ),
        0,
      );
      expect(
        _score(
          const LanguageFilters([
            LanguageFilter(language: 'farboo'),
            LanguageFilter(language: '*'),
          ]),
          _model.uri,
          _model.language,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilters([
            LanguageFilter(language: '*'),
            LanguageFilter(language: 'farboo'),
          ]),
          _model.uri,
          _model.language,
        ),
        10,
      );
    });

    test('score hasAccessToAllModels', () {
      final doc = (
        uri: ResourceUri.parse('file:/my/file.js'),
        langId: 'javascript',
      );
      expect(
        _score(
          const LanguageFilter(language: 'javascript'),
          doc.uri,
          doc.langId,
          isSynchronized: false,
        ),
        0,
      );
      expect(
        _score(
          const LanguageFilter(language: 'javascript', scheme: 'file'),
          doc.uri,
          doc.langId,
          isSynchronized: false,
        ),
        0,
      );
      expect(
        _score(
          const LanguageFilter(language: '*'),
          doc.uri,
          doc.langId,
          isSynchronized: false,
        ),
        0,
      );
      expect(
        _score(
          const LanguageFilter(language: 'fooLang'),
          doc.uri,
          doc.langId,
          isSynchronized: false,
        ),
        0,
      );
      expect(
        _score(
          const LanguageFilters([
            LanguageFilter(language: 'fooLang'),
            LanguageFilter(language: '*'),
          ]),
          doc.uri,
          doc.langId,
          isSynchronized: false,
        ),
        0,
      );

      expect(
        _score(
          const LanguageFilter(
            language: 'javascript',
            scheme: 'file',
            hasAccessToAllModels: true,
          ),
          doc.uri,
          doc.langId,
          isSynchronized: false,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilters([
            LanguageFilter(language: 'fooLang'),
            LanguageFilter(language: '*'),
            LanguageFilter(language: '*', hasAccessToAllModels: true),
          ]),
          doc.uri,
          doc.langId,
          isSynchronized: false,
        ),
        5,
      );
    });

    test('score, notebookType', () {
      final obj = (
        uri: ResourceUri.parse('vscode-notebook-cell:///my/file.js#blabla'),
        langId: 'javascript',
        notebookType: 'fooBook',
        notebookUri: ResourceUri.parse('file:///my/file.js'),
      );

      expect(
        _score(
          const LanguageFilter(language: 'javascript'),
          obj.uri,
          obj.langId,
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(language: 'javascript'),
          obj.uri,
          obj.langId,
          notebook: NotebookInfo(uri: obj.notebookUri, type: obj.notebookType),
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(notebookType: 'fooBook'),
          obj.uri,
          obj.langId,
          notebook: NotebookInfo(uri: obj.notebookUri, type: obj.notebookType),
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(
            notebookType: 'fooBook',
            language: 'javascript',
            scheme: 'file',
          ),
          obj.uri,
          obj.langId,
          notebook: NotebookInfo(uri: obj.notebookUri, type: obj.notebookType),
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(notebookType: 'fooBook', language: '*'),
          obj.uri,
          obj.langId,
          notebook: NotebookInfo(uri: obj.notebookUri, type: obj.notebookType),
        ),
        10,
      );
      expect(
        _score(
          const LanguageFilter(notebookType: '*', language: '*'),
          obj.uri,
          obj.langId,
          notebook: NotebookInfo(uri: obj.notebookUri, type: obj.notebookType),
        ),
        5,
      );
      expect(
        _score(
          const LanguageFilter(notebookType: '*', language: 'javascript'),
          obj.uri,
          obj.langId,
          notebook: NotebookInfo(uri: obj.notebookUri, type: obj.notebookType),
        ),
        10,
      );
    });

    test('Snippet choices lost #149363', () {
      LanguageFilter selector({String? notebookType}) => LanguageFilter(
        scheme: 'vscode-notebook-cell',
        pattern: GlobPattern('/some/path/file.py'),
        language: 'python',
        notebookType: notebookType,
      );
      final modelUri = ResourceUri.parse(
        'vscode-notebook-cell:///some/path/file.py',
      );
      final notebook = NotebookInfo(
        uri: .parse('file:///some/path/file.py'),
        type: 'jupyter',
      );
      expect(_score(selector(), modelUri, 'python', notebook: notebook), 10);
      expect(
        _score(
          selector(notebookType: 'jupyter'),
          modelUri,
          'python',
          notebook: notebook,
        ),
        0,
      );
    });

    test('Document selector match - unexpected result value #60232', () {
      final selector = LanguageFilter(
        language: 'json',
        scheme: 'file',
        pattern: GlobPattern('**/*.interface.json'),
      );
      expect(
        _score(
          selector,
          .parse('file:///C:/Users/zlhe/Desktop/test.interface.json'),
          'json',
        ),
        10,
      );
    });

    test('Document selector match - platform paths #99938', () {
      // Upstream only runs as on the system of the machine.
      final original = operatingSystem;
      addTearDown(() => operatingSystem = original);
      for (operatingSystem in OperatingSystem.values) {
        final selector = LanguageFilter(
          pattern: GlobPattern('*.json', base: '/home/user/Desktop'),
        );
        expect(
          _score(selector, .file('/home/user/Desktop/test.json'), 'json'),
          10,
          reason: '$operatingSystem',
        );
      }
    });

    test('NotebookType without notebook', () {
      final uri = ResourceUri.parse('file:///my/file.bat');
      for (final notebookType in ['xxx', '*']) {
        final selector = LanguageFilter(
          language: 'bat',
          notebookType: notebookType,
        );
        expect(_score(selector, uri, 'bat'), 0);
      }
    });

    test('selectLanguageIds', () {
      expect(const LanguageFilter(language: 'typescript').languageIds, [
        'typescript',
      ]);
      expect(
        const LanguageFilter(language: 'python', scheme: 'file').languageIds,
        ['python'],
      );
      expect(const LanguageFilter(scheme: 'file').languageIds, isEmpty);
      expect(
        const LanguageFilters([
          LanguageFilter(language: 'javascript'),
          LanguageFilter(language: 'css'),
          LanguageFilter(scheme: 'untitled'),
        ]).languageIds,
        ['javascript', 'css'],
      );
      expect(const LanguageFilter(language: '*').languageIds, ['*']);
    });
  });
}
