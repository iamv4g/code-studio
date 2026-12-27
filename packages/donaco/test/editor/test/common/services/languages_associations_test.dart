// Upstream: src/vs/editor/test/common/services/languagesAssociations.test.ts
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/services/languages_associations.dart';
import 'package:test/test.dart';

/// As those of upstream, these stay from one test to the next.
final platform = LanguageAssociations(), configured = LanguageAssociations();

/// The types of a file, in the form of upstream's function.
List<String> getMimeTypes(ResourceUri? resource, [String firstLine = '']) =>
    switch (LanguageAssociations.find(
      [configured, platform],
      resource,
      firstLine,
    )) {
      null => const ['application/unknown'],
      LanguageAssociation(:final mime) => [mime, 'text/plain'],
    };

void main() {
  group('LanguagesAssociations', () {
    test('Dynamically Register Text Mime', () {
      var guess = getMimeTypes(ResourceUri.file('foo.monaco'));
      expect(guess, ['application/unknown']);

      platform.add(
        const LanguageAssociation(
          id: 'monaco',
          extension: '.monaco',
          mime: 'text/monaco',
        ),
      );
      guess = getMimeTypes(ResourceUri.file('foo.monaco'));
      expect(guess, ['text/monaco', 'text/plain']);

      guess = getMimeTypes(ResourceUri.file('.monaco'));
      expect(guess, ['text/monaco', 'text/plain']);

      platform.add(
        const LanguageAssociation(
          id: 'codefile',
          filename: 'Codefile',
          mime: 'text/code',
        ),
      );
      guess = getMimeTypes(ResourceUri.file('Codefile'));
      expect(guess, ['text/code', 'text/plain']);

      guess = getMimeTypes(ResourceUri.file('foo.Codefile'));
      expect(guess, ['application/unknown']);

      platform.add(
        const LanguageAssociation(
          id: 'docker',
          filenamePattern: 'Docker*',
          mime: 'text/docker',
        ),
      );
      guess = getMimeTypes(ResourceUri.file('Docker-debug'));
      expect(guess, ['text/docker', 'text/plain']);

      guess = getMimeTypes(ResourceUri.file('docker-PROD'));
      expect(guess, ['text/docker', 'text/plain']);

      platform.add(
        LanguageAssociation(
          id: 'niceregex',
          mime: 'text/nice-regex',
          firstLine: RegExp(r'RegexesAreNice'),
        ),
      );
      guess = getMimeTypes(
        ResourceUri.file('Randomfile.noregistration'),
        'RegexesAreNice',
      );
      expect(guess, ['text/nice-regex', 'text/plain']);

      guess = getMimeTypes(
        ResourceUri.file('Randomfile.noregistration'),
        'RegexesAreNotNice',
      );
      expect(guess, ['application/unknown']);

      guess = getMimeTypes(ResourceUri.file('Codefile'), 'RegexesAreNice');
      expect(guess, ['text/code', 'text/plain']);
    });

    test('Mimes Priority', () {
      platform.add(
        const LanguageAssociation(
          id: 'monaco',
          extension: '.monaco',
          mime: 'text/monaco',
        ),
      );
      platform.add(
        LanguageAssociation(
          id: 'foobar',
          mime: 'text/foobar',
          firstLine: RegExp(r'foobar'),
        ),
      );

      var guess = getMimeTypes(ResourceUri.file('foo.monaco'));
      expect(guess, ['text/monaco', 'text/plain']);

      guess = getMimeTypes(ResourceUri.file('foo.monaco'), 'foobar');
      expect(guess, ['text/monaco', 'text/plain']);

      platform.add(
        const LanguageAssociation(
          id: 'docker',
          filename: 'dockerfile',
          mime: 'text/winner',
        ),
      );
      platform.add(
        const LanguageAssociation(
          id: 'docker',
          filenamePattern: 'dockerfile*',
          mime: 'text/looser',
        ),
      );
      guess = getMimeTypes(ResourceUri.file('dockerfile'));
      expect(guess, ['text/winner', 'text/plain']);

      platform.add(
        LanguageAssociation(
          id: 'azure-looser',
          mime: 'text/azure-looser',
          firstLine: RegExp(r'azure'),
        ),
      );
      platform.add(
        LanguageAssociation(
          id: 'azure-winner',
          mime: 'text/azure-winner',
          firstLine: RegExp(r'azure'),
        ),
      );
      guess = getMimeTypes(ResourceUri.file('azure'), 'azure');
      expect(guess, ['text/azure-winner', 'text/plain']);
    });

    test('Specificity priority 1', () {
      platform.add(
        const LanguageAssociation(
          id: 'monaco2',
          extension: '.monaco2',
          mime: 'text/monaco2',
        ),
      );
      platform.add(
        const LanguageAssociation(
          id: 'monaco2',
          filename: 'specific.monaco2',
          mime: 'text/specific-monaco2',
        ),
      );

      expect(getMimeTypes(ResourceUri.file('specific.monaco2')), [
        'text/specific-monaco2',
        'text/plain',
      ]);
      expect(getMimeTypes(ResourceUri.file('foo.monaco2')), [
        'text/monaco2',
        'text/plain',
      ]);
    });

    test('Specificity priority 2', () {
      platform.add(
        const LanguageAssociation(
          id: 'monaco3',
          filename: 'specific.monaco3',
          mime: 'text/specific-monaco3',
        ),
      );
      platform.add(
        const LanguageAssociation(
          id: 'monaco3',
          extension: '.monaco3',
          mime: 'text/monaco3',
        ),
      );

      expect(getMimeTypes(ResourceUri.file('specific.monaco3')), [
        'text/specific-monaco3',
        'text/plain',
      ]);
      expect(getMimeTypes(ResourceUri.file('foo.monaco3')), [
        'text/monaco3',
        'text/plain',
      ]);
    });

    test('Mimes Priority - Longest Extension wins', () {
      platform.add(
        const LanguageAssociation(
          id: 'monaco',
          extension: '.monaco',
          mime: 'text/monaco',
        ),
      );
      platform.add(
        const LanguageAssociation(
          id: 'monaco',
          extension: '.monaco.xml',
          mime: 'text/monaco-xml',
        ),
      );
      platform.add(
        const LanguageAssociation(
          id: 'monaco',
          extension: '.monaco.xml.build',
          mime: 'text/monaco-xml-build',
        ),
      );

      var guess = getMimeTypes(ResourceUri.file('foo.monaco'));
      expect(guess, ['text/monaco', 'text/plain']);

      guess = getMimeTypes(ResourceUri.file('foo.monaco.xml'));
      expect(guess, ['text/monaco-xml', 'text/plain']);

      guess = getMimeTypes(ResourceUri.file('foo.monaco.xml.build'));
      expect(guess, ['text/monaco-xml-build', 'text/plain']);
    });

    test('Mimes Priority - User configured wins', () {
      configured.add(
        const LanguageAssociation(
          id: 'monaco',
          extension: '.monaco.xnl',
          mime: 'text/monaco',
        ),
      );
      platform.add(
        const LanguageAssociation(
          id: 'monaco',
          extension: '.monaco.xml',
          mime: 'text/monaco-xml',
        ),
      );

      final guess = getMimeTypes(ResourceUri.file('foo.monaco.xnl'));
      expect(guess, ['text/monaco', 'text/plain']);
    });

    test('Mimes Priority - Pattern matches on path if specified', () {
      platform.add(
        const LanguageAssociation(
          id: 'monaco',
          filenamePattern: '**/dot.monaco.xml',
          mime: 'text/monaco',
        ),
      );
      platform.add(
        const LanguageAssociation(
          id: 'other',
          filenamePattern: '*ot.other.xml',
          mime: 'text/other',
        ),
      );

      final guess = getMimeTypes(ResourceUri.file('/some/path/dot.monaco.xml'));
      expect(guess, ['text/monaco', 'text/plain']);
    });

    test('Mimes Priority - Last registered mime wins', () {
      platform.add(
        const LanguageAssociation(
          id: 'monaco',
          filenamePattern: '**/dot.monaco.xml',
          mime: 'text/monaco',
        ),
      );
      platform.add(
        const LanguageAssociation(
          id: 'other',
          filenamePattern: '**/dot.monaco.xml',
          mime: 'text/other',
        ),
      );

      final guess = getMimeTypes(ResourceUri.file('/some/path/dot.monaco.xml'));
      expect(guess, ['text/other', 'text/plain']);
    });

    test('Data URIs', () {
      platform.add(
        const LanguageAssociation(
          id: 'data',
          extension: '.data',
          mime: 'text/data',
        ),
      );

      expect(
        getMimeTypes(
          ResourceUri.parse('data:;label:something.data;description:data,'),
        ),
        ['text/data', 'text/plain'],
      );
    });

    test('Shebang detection for TypeScript runtimes', () {
      platform.add(
        LanguageAssociation(
          id: 'typescript',
          mime: 'text/typescript',
          firstLine: RegExp(r'^#!.*\b(deno|bun|ts-node)\b'),
        ),
      );

      // Deno shebangs
      expect(getMimeTypes(ResourceUri.file('script'), '#!/usr/bin/env deno'), [
        'text/typescript',
        'text/plain',
      ]);
      expect(
        getMimeTypes(ResourceUri.file('script'), '#!/usr/bin/env -S deno -A'),
        ['text/typescript', 'text/plain'],
      );
      expect(getMimeTypes(ResourceUri.file('script'), '#!/usr/bin/deno'), [
        'text/typescript',
        'text/plain',
      ]);

      // Bun shebangs
      expect(getMimeTypes(ResourceUri.file('script'), '#!/usr/bin/env bun'), [
        'text/typescript',
        'text/plain',
      ]);
      expect(
        getMimeTypes(ResourceUri.file('script'), '#!/usr/bin/env -S bun run'),
        ['text/typescript', 'text/plain'],
      );

      // ts-node shebangs
      expect(
        getMimeTypes(ResourceUri.file('script'), '#!/usr/bin/env ts-node'),
        ['text/typescript', 'text/plain'],
      );
      expect(
        getMimeTypes(
          ResourceUri.file('script'),
          '#!/usr/bin/env -S ts-node --esm',
        ),
        ['text/typescript', 'text/plain'],
      );

      // Should NOT match other shebangs
      expect(getMimeTypes(ResourceUri.file('script'), '#!/usr/bin/env node'), [
        'application/unknown',
      ]);
      expect(
        getMimeTypes(ResourceUri.file('script'), '#!/usr/bin/env python'),
        ['application/unknown'],
      );
      expect(getMimeTypes(ResourceUri.file('script'), '#!/bin/bash'), [
        'application/unknown',
      ]);
    });
  });

  group('of donaco', () {
    String? idOf(
      List<LanguageAssociation> associations,
      String uri, [
      String firstLine = '',
    ]) {
      final all = LanguageAssociations();
      associations.forEach(all.add);
      return LanguageAssociations.find(
        [all],
        ResourceUri.parse(uri),
        firstLine,
      )?.id;
    }

    LanguageAssociation pattern(String id, String glob) =>
        LanguageAssociation(id: id, mime: id, filenamePattern: glob);

    test('the longest pattern wins, then the last one', () {
      final all = [
        pattern('a', '*.abc'),
        pattern('b', '*z.abc'),
        pattern('c', '*.?bc'),
        pattern('empty', ''),
      ];
      expect(idOf(all, 'file:///x.abc'), 'c');
      expect(idOf(all, 'file:///xz.abc'), 'b');
      expect(idOf(all, 'file:///x.dbc'), 'c');
      expect(idOf(all, 'file:///x.d'), null);
    });

    test('a name comes before a pattern and that before an ending', () {
      final all = [
        const LanguageAssociation(id: 'name', mime: '', filename: 'A.txt'),
        const LanguageAssociation(id: 'ending', mime: '', extension: '.TXT'),
        pattern('pattern', '[ab].txt'),
        LanguageAssociation(id: 'line', mime: '', firstLine: RegExp('^x')),
      ];
      expect(idOf(all, 'file:///a.TXT', 'x'), 'name');
      expect(idOf(all, 'file:///B.txt', 'x'), 'pattern');
      expect(idOf(all, 'file:///c.txt', 'x'), 'ending');
      expect(idOf(all, 'file:///c', 'x'), 'line');
      expect(idOf(all, 'file:///c', '\u{feff}x'), 'line');
      expect(idOf(all, 'file:///c', 'yx'), null);
      expect(idOf(all, 'file:///c'), null);
    });

    test('a configured one wins, also over a longer or better one', () {
      final own = LanguageAssociations()
        ..add(const LanguageAssociation(id: 'own', mime: '', extension: '.b'))
        ..add(LanguageAssociation(id: 'own', mime: '', firstLine: RegExp('x')));
      final others = LanguageAssociations()
        ..add(const LanguageAssociation(id: 'other', mime: '', filename: 'a.b'))
        ..add(
          LanguageAssociation(id: 'other', mime: '', firstLine: RegExp('xy')),
        );
      for (final (name, line) in const [('a.b', ''), ('c', 'xy')]) {
        expect(
          LanguageAssociations.find(
            [own, others],
            ResourceUri.file(name),
            line,
          )?.id,
          'own',
        );
      }
    });

    test('where the name of a file comes from', () {
      const all = [LanguageAssociation(id: 'a', mime: '', extension: '.a')];
      expect(idOf(all, 'untitled:x.a'), 'a');
      expect(idOf(all, 'http://host/dir/x.a?q=x.b'), 'a');
      expect(idOf(all, 'data:text/plain;label:x.a;base64,AA=='), 'a');
      expect(idOf(all, 'data:text/plain;name:x.a;base64,AA=='), null);
      expect(idOf(all, 'data:;label:x.a;label:;a,'), 'a');
      expect(idOf(all, 'data:x.a'), null);
      expect(idOf(all, 'vscode-notebook-cell:/x.a'), null);
      expect(LanguageAssociations.find([], null, 'x'), null);
    });

    test('the longest ending counts', () {
      final all = [
        const LanguageAssociation(id: 'long', mime: '', extension: '.B.a'),
        const LanguageAssociation(id: 'a', mime: '', extension: '.a'),
      ];
      expect(idOf(all, 'file:///x.b.A'), 'long');
      expect(idOf(all, 'file:///x.c.A'), 'a');
      // The name is the ending, or shorter than one.
      expect(idOf(all, 'file:///.b.a'), 'long');
      expect(idOf(all, 'file:///.a'), 'a');
      expect(idOf(all, 'file:///a'), null);
    });

    test('a long name is searched once for its ending', () {
      const all = [LanguageAssociation(id: 'a', mime: '', extension: '.a')];
      final uri = ResourceUri.file('/${'x' * 60000}');
      final watch = Stopwatch()..start();
      expect(idOf(all, '$uri'), null);
      // Less than a millisecond, and about ten seconds if each of its ends is
      // tried.
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('an empty ending or pattern is none', () {
      final told = <String>[];
      final all = LanguageAssociations();
      for (final id in ['a', 'b']) {
        all.add(
          LanguageAssociation(
            id: id,
            mime: id,
            extension: '',
            filenamePattern: '',
          ),
          onOverwrite: told.add,
        );
      }
      expect(told, isEmpty);
      for (final uri in ['file:///', 'file:///x']) {
        expect(LanguageAssociations.find([all], ResourceUri.parse(uri)), null);
      }
      // As upstream, an empty name is that of the root.
      const name = LanguageAssociation(id: 'name', mime: '', filename: '');
      expect(idOf([name], 'file:///'), 'name');
      expect(idOf([name], 'file:///x'), null);
    });

    test('tells what another type of file has had', () {
      final told = <String>[];
      final all = LanguageAssociations();
      for (final mime in ['m', 'm', 'n', 'o']) {
        all.add(
          LanguageAssociation(
            id: mime,
            mime: mime,
            filename: 'F',
            extension: '.E',
            filenamePattern: 'P*',
          ),
          onOverwrite: told.add,
        );
      }
      expect(told, [
        for (final _ in ['n', 'o']) ...[
          'filename <<F>>',
          'extension <<.E>>',
          'filename pattern <<P*>>',
        ],
      ]);
    });
  });
}
