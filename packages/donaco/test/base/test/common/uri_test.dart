// Upstream: src/vs/base/test/common/uri.test.ts
import 'package:donaco/src/base/common/platform.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  for (final system in <OperatingSystem>[.linux, .windows]) {
    group('URI on ${system.name}', () {
      ensureNoDisposablesAreLeakedInTestSuite();

      setUp(() => operatingSystem = system);
      tearDown(() => operatingSystem = .linux);

      test('file#toString', () {
        expect(
          ResourceUri.file('c:/win/path').toString(),
          'file:///c%3A/win/path',
        );
        expect(
          ResourceUri.file('C:/win/path').toString(),
          'file:///c%3A/win/path',
        );
        expect(
          ResourceUri.file('c:/win/path/').toString(),
          'file:///c%3A/win/path/',
        );
        expect(
          ResourceUri.file('/c:/win/path').toString(),
          'file:///c%3A/win/path',
        );
      });

      test('URI.file (win-special)', () {
        if (isWindows) {
          expect(
            ResourceUri.file('c:\\win\\path').toString(),
            'file:///c%3A/win/path',
          );
          expect(
            ResourceUri.file('c:\\win/path').toString(),
            'file:///c%3A/win/path',
          );
        } else {
          expect(
            ResourceUri.file('c:\\win\\path').toString(),
            'file:///c%3A%5Cwin%5Cpath',
          );
          expect(
            ResourceUri.file('c:\\win/path').toString(),
            'file:///c%3A%5Cwin/path',
          );
        }
      });

      test('file#fsPath (win-special)', () {
        if (isWindows) {
          expect(ResourceUri.file('c:\\win\\path').fsPath, 'c:\\win\\path');
          expect(ResourceUri.file('c:\\win/path').fsPath, 'c:\\win\\path');

          expect(ResourceUri.file('c:/win/path').fsPath, 'c:\\win\\path');
          expect(ResourceUri.file('c:/win/path/').fsPath, 'c:\\win\\path\\');
          expect(ResourceUri.file('C:/win/path').fsPath, 'c:\\win\\path');
          expect(ResourceUri.file('/c:/win/path').fsPath, 'c:\\win\\path');
          expect(ResourceUri.file('./c/win/path').fsPath, '\\.\\c\\win\\path');
        } else {
          expect(ResourceUri.file('c:/win/path').fsPath, 'c:/win/path');
          expect(ResourceUri.file('c:/win/path/').fsPath, 'c:/win/path/');
          expect(ResourceUri.file('C:/win/path').fsPath, 'c:/win/path');
          expect(ResourceUri.file('/c:/win/path').fsPath, 'c:/win/path');
          expect(ResourceUri.file('./c/win/path').fsPath, '/./c/win/path');
        }
      });

      test('URI#fsPath - no `fsPath` when no `path`', () {
        final value = ResourceUri.parse(
          'file://%2Fhome%2Fticino%2Fdesktop%2Fcpluscplus%2Ftest.cpp',
        );
        expect(value.authority, '/home/ticino/desktop/cpluscplus/test.cpp');
        expect(value.path, '/');
        if (isWindows) {
          expect(value.fsPath, '\\');
        } else {
          expect(value.fsPath, '/');
        }
      });

      test('http#toString', () {
        expect(
          ResourceUri(
            scheme: 'http',
            authority: 'www.example.com',
            path: '/my/path',
          ).toString(),
          'http://www.example.com/my/path',
        );
        expect(
          ResourceUri(
            scheme: 'http',
            authority: 'www.example.com',
            path: '/my/path',
          ).toString(),
          'http://www.example.com/my/path',
        );
        expect(
          ResourceUri(
            scheme: 'http',
            authority: 'www.EXAMPLE.com',
            path: '/my/path',
          ).toString(),
          'http://www.example.com/my/path',
        );
        expect(
          ResourceUri(
            scheme: 'http',
            authority: '',
            path: 'my/path',
          ).toString(),
          'http:/my/path',
        );
        expect(
          ResourceUri(
            scheme: 'http',
            authority: '',
            path: '/my/path',
          ).toString(),
          'http:/my/path',
        );
        //http://example.com/#test=true
        expect(
          ResourceUri(
            scheme: 'http',
            authority: 'example.com',
            path: '/',
            query: 'test=true',
          ).toString(),
          'http://example.com/?test%3Dtrue',
        );
        expect(
          ResourceUri(
            scheme: 'http',
            authority: 'example.com',
            path: '/',
            query: '',
            fragment: 'test=true',
          ).toString(),
          'http://example.com/#test%3Dtrue',
        );
      });

      test('http#toString, encode=FALSE', () {
        expect(
          ResourceUri(
            scheme: 'http',
            authority: 'example.com',
            path: '/',
            query: 'test=true',
          ).toString(skipEncoding: true),
          'http://example.com/?test=true',
        );
        expect(
          ResourceUri(
            scheme: 'http',
            authority: 'example.com',
            path: '/',
            query: '',
            fragment: 'test=true',
          ).toString(skipEncoding: true),
          'http://example.com/#test=true',
        );
        expect(
          ResourceUri(
            scheme: 'http',
            path: '/api/files/test.me',
            query: 't=1234',
          ).toString(skipEncoding: true),
          'http:/api/files/test.me?t=1234',
        );

        final value = ResourceUri.parse('file://shares/pröjects/c%23/#l12');
        expect(value.authority, 'shares');
        expect(value.path, '/pröjects/c#/');
        expect(value.fragment, 'l12');
        expect(value.toString(), 'file://shares/pr%C3%B6jects/c%23/#l12');
        expect(
          value.toString(skipEncoding: true),
          'file://shares/pröjects/c%23/#l12',
        );

        final uri2 = ResourceUri.parse(value.toString(skipEncoding: true));
        final uri3 = ResourceUri.parse(value.toString());
        expect(uri2.authority, uri3.authority);
        expect(uri2.path, uri3.path);
        expect(uri2.query, uri3.query);
        expect(uri2.fragment, uri3.fragment);
      });

      test('toString, minimal encoding preserves delimiter boundaries and unchanged runs', () {
        final suffix = 'segment/' * 32;
        final cases = [
          ('', ''),
          ('a', 'a'),
          ('plain/path', 'plain/path'),
          ('?', '%3F'),
          ('#', '%23'),
          ('?#', '%3F%23'),
          ('#?', '%23%3F'),
          ('??##', '%3F%3F%23%23'),
          ('?tail', '%3Ftail'),
          ('#tail', '%23tail'),
          ('head?', 'head%3F'),
          ('head#', 'head%23'),
          ('before?between#after', 'before%3Fbetween%23after'),
          ('before#between?after', 'before%23between%3Fafter'),
          ('before??##after', 'before%3F%3F%23%23after'),
          ('%23/%3F?raw#', '%23/%3F%3Fraw%23'),
          ('\u00e9/\ud83d\udc31?\u7d42#', '\u00e9/\ud83d\udc31%3F\u7d42%23'),
          ('\ud800x?\udc00y#\ud800', '\ud800x%3F\udc00y%23\ud800'),
          ('prefix?$suffix#tail', 'prefix%3F$suffix%23tail'),
        ];

        for (final (path, expected) in cases) {
          expect(
            ResourceUri(
              scheme: 'test',
              path: path,
            ).toString(skipEncoding: true),
            'test:$expected',
          );
        }
      });

      test('toString, minimal component encoding is independent of normal serialization caching', () {
        ResourceUri create() => ResourceUri(
          scheme: 'foo',
          authority: 'us?er:pa#ss@EXAMPLE.com:8080',
          path: '/path#before?after',
          query: 'query#part?more',
          fragment: 'fragment?#',
        );
        final minimalFirst = create();
        final normalFirst = create();
        const minimal =
            'foo://us%3Fer:pa%23ss@example.com:8080/path%23before%3Fafter?query%23part%3Fmore#fragment?#';
        const normal =
            'foo://us%3Fer:pa%23ss@example.com:8080/path%23before%3Fafter?query%23part%3Fmore#fragment%3F%23';

        expect(
          [
            minimalFirst.toString(skipEncoding: true),
            minimalFirst.toString(),
            minimalFirst.toString(skipEncoding: true),
          ],
          [minimal, normal, minimal],
        );
        expect(
          [
            normalFirst.toString(),
            normalFirst.toString(skipEncoding: true),
            normalFirst.toString(),
          ],
          [normal, minimal, normal],
        );
      });

      test('with, identity', () {
        final uri = ResourceUri.parse('foo:bar/path');

        expect(uri.copyWith(), same(uri));
        expect(uri.copyWith(scheme: 'foo', path: 'bar/path'), same(uri));
      });

      test('with, changes', () {
        expect(
          ResourceUri.parse('before:some/file/path')
              .copyWith(scheme: 'after')
              .toString(),
          'after:some/file/path',
        );
        expect(
          ResourceUri(scheme: 's')
              .copyWith(
                scheme: 'http',
                path: '/api/files/test.me',
                query: 't=1234',
              )
              .toString(),
          'http:/api/files/test.me?t%3D1234',
        );
        expect(
          ResourceUri(scheme: 's')
              .copyWith(
                scheme: 'http',
                authority: '',
                path: '/api/files/test.me',
                query: 't=1234',
                fragment: '',
              )
              .toString(),
          'http:/api/files/test.me?t%3D1234',
        );
        expect(
          ResourceUri(scheme: 's')
              .copyWith(
                scheme: 'https',
                authority: '',
                path: '/api/files/test.me',
                query: 't=1234',
                fragment: '',
              )
              .toString(),
          'https:/api/files/test.me?t%3D1234',
        );
        expect(
          ResourceUri(scheme: 's')
              .copyWith(
                scheme: 'HTTP',
                authority: '',
                path: '/api/files/test.me',
                query: 't=1234',
                fragment: '',
              )
              .toString(),
          'HTTP:/api/files/test.me?t%3D1234',
        );
        expect(
          ResourceUri(scheme: 's')
              .copyWith(
                scheme: 'HTTPS',
                authority: '',
                path: '/api/files/test.me',
                query: 't=1234',
                fragment: '',
              )
              .toString(),
          'HTTPS:/api/files/test.me?t%3D1234',
        );
        expect(
          ResourceUri(scheme: 's')
              .copyWith(
                scheme: 'boo',
                authority: '',
                path: '/api/files/test.me',
                query: 't=1234',
                fragment: '',
              )
              .toString(),
          'boo:/api/files/test.me?t%3D1234',
        );
      });

      test('with, remove components #8465', () {
        expect(
          ResourceUri.parse('scheme://authority/path')
              .copyWith(authority: '')
              .toString(),
          'scheme:/path',
        );
        expect(
          ResourceUri.parse('scheme:/path')
              .copyWith(authority: 'authority')
              .copyWith(authority: '')
              .toString(),
          'scheme:/path',
        );
        expect(
          ResourceUri.parse('scheme:/path')
              .copyWith(authority: 'authority')
              .copyWith(authority: '')
              .toString(),
          'scheme:/path',
        );
        expect(
          ResourceUri.parse('scheme:/path')
              .copyWith(authority: 'authority')
              .copyWith(path: '')
              .toString(),
          'scheme://authority',
        );
        expect(
          ResourceUri.parse('scheme:/path')
              .copyWith(authority: 'authority')
              .copyWith(path: '')
              .toString(),
          'scheme://authority',
        );
        expect(
          ResourceUri.parse('scheme:/path').copyWith(authority: '').toString(),
          'scheme:/path',
        );
        expect(
          ResourceUri.parse('scheme:/path').copyWith(authority: '').toString(),
          'scheme:/path',
        );
      });

      test('with, validation', () {
        final uri = ResourceUri.parse('foo:bar/path');
        expect(() => uri.copyWith(scheme: 'fai:l'), throwsFormatException);
        expect(() => uri.copyWith(scheme: 'fäil'), throwsFormatException);
        expect(() => uri.copyWith(authority: 'fail'), throwsFormatException);
        expect(() => uri.copyWith(path: '//fail'), throwsFormatException);
      });

      test('parse', () {
        var value = ResourceUri.parse('http:/api/files/test.me?t=1234');
        expect(value.scheme, 'http');
        expect(value.authority, '');
        expect(value.path, '/api/files/test.me');
        expect(value.query, 't=1234');
        expect(value.fragment, '');

        value = ResourceUri.parse('http://api/files/test.me?t=1234');
        expect(value.scheme, 'http');
        expect(value.authority, 'api');
        expect(value.path, '/files/test.me');
        expect(value.query, 't=1234');
        expect(value.fragment, '');

        value = ResourceUri.parse('file:///c:/test/me');
        expect(value.scheme, 'file');
        expect(value.authority, '');
        expect(value.path, '/c:/test/me');
        expect(value.fragment, '');
        expect(value.query, '');
        expect(value.fsPath, isWindows ? 'c:\\test\\me' : 'c:/test/me');

        value = ResourceUri.parse('file://shares/files/c%23/p.cs');
        expect(value.scheme, 'file');
        expect(value.authority, 'shares');
        expect(value.path, '/files/c#/p.cs');
        expect(value.fragment, '');
        expect(value.query, '');
        expect(
          value.fsPath,
          isWindows ? '\\\\shares\\files\\c#\\p.cs' : '//shares/files/c#/p.cs',
        );

        value = ResourceUri.parse(
          'file:///c:/Source/Z%C3%BCrich%20or%20Zurich%20(%CB%88zj%CA%8A%C9%99r%C9%AAk,/Code/resources/app/plugins/c%23/plugin.json',
        );
        expect(value.scheme, 'file');
        expect(value.authority, '');
        expect(
          value.path,
          '/c:/Source/Zürich or Zurich (ˈzjʊərɪk,/Code/resources/app/plugins/c#/plugin.json',
        );
        expect(value.fragment, '');
        expect(value.query, '');

        value = ResourceUri.parse('file:///c:/test %25/path');
        expect(value.scheme, 'file');
        expect(value.authority, '');
        expect(value.path, '/c:/test %/path');
        expect(value.fragment, '');
        expect(value.query, '');

        value = ResourceUri.parse('inmemory:');
        expect(value.scheme, 'inmemory');
        expect(value.authority, '');
        expect(value.path, '');
        expect(value.query, '');
        expect(value.fragment, '');

        value = ResourceUri.parse('foo:api/files/test');
        expect(value.scheme, 'foo');
        expect(value.authority, '');
        expect(value.path, 'api/files/test');
        expect(value.query, '');
        expect(value.fragment, '');

        value = ResourceUri.parse('file:?q');
        expect(value.scheme, 'file');
        expect(value.authority, '');
        expect(value.path, '/');
        expect(value.query, 'q');
        expect(value.fragment, '');

        value = ResourceUri.parse('file:#d');
        expect(value.scheme, 'file');
        expect(value.authority, '');
        expect(value.path, '/');
        expect(value.query, '');
        expect(value.fragment, 'd');

        value = ResourceUri.parse('f3ile:#d');
        expect(value.scheme, 'f3ile');
        expect(value.authority, '');
        expect(value.path, '');
        expect(value.query, '');
        expect(value.fragment, 'd');

        value = ResourceUri.parse('foo+bar:path');
        expect(value.scheme, 'foo+bar');
        expect(value.authority, '');
        expect(value.path, 'path');
        expect(value.query, '');
        expect(value.fragment, '');

        value = ResourceUri.parse('foo-bar:path');
        expect(value.scheme, 'foo-bar');
        expect(value.authority, '');
        expect(value.path, 'path');
        expect(value.query, '');
        expect(value.fragment, '');

        value = ResourceUri.parse('foo.bar:path');
        expect(value.scheme, 'foo.bar');
        expect(value.authority, '');
        expect(value.path, 'path');
        expect(value.query, '');
        expect(value.fragment, '');
      });

      test('parse, disallow //path when no authority', () {
        expect(
          () => ResourceUri.parse('file:////shares/files/p.cs'),
          throwsFormatException,
        );
      });

      test('URI#file, win-speciale', () {
        if (isWindows) {
          var value = ResourceUri.file('c:\\test\\drive');
          expect(value.path, '/c:/test/drive');
          expect(value.toString(), 'file:///c%3A/test/drive');

          value = ResourceUri.file('\\\\shäres\\path\\c#\\plugin.json');
          expect(value.scheme, 'file');
          expect(value.authority, 'shäres');
          expect(value.path, '/path/c#/plugin.json');
          expect(value.fragment, '');
          expect(value.query, '');
          expect(value.toString(), 'file://sh%C3%A4res/path/c%23/plugin.json');

          value = ResourceUri.file(
            '\\\\localhost\\c\$\\GitDevelopment\\express',
          );
          expect(value.scheme, 'file');
          expect(value.path, '/c\$/GitDevelopment/express');
          expect(value.fsPath, '\\\\localhost\\c\$\\GitDevelopment\\express');
          expect(value.query, '');
          expect(value.fragment, '');
          expect(
            value.toString(),
            'file://localhost/c%24/GitDevelopment/express',
          );

          value = ResourceUri.file('c:\\test with %\\path');
          expect(value.path, '/c:/test with %/path');
          expect(value.toString(), 'file:///c%3A/test%20with%20%25/path');

          value = ResourceUri.file('c:\\test with %25\\path');
          expect(value.path, '/c:/test with %25/path');
          expect(value.toString(), 'file:///c%3A/test%20with%20%2525/path');

          value = ResourceUri.file('c:\\test with %25\\c#code');
          expect(value.path, '/c:/test with %25/c#code');
          expect(value.toString(), 'file:///c%3A/test%20with%20%2525/c%23code');

          value = ResourceUri.file('\\\\shares');
          expect(value.scheme, 'file');
          expect(value.authority, 'shares');
          expect(value.path, '/'); // slash is always there

          value = ResourceUri.file('\\\\shares\\');
          expect(value.scheme, 'file');
          expect(value.authority, 'shares');
          expect(value.path, '/');
        }
      });

      test(
        'VSCode URI module\'s driveLetterPath regex is incorrect, #32961',
        () {
          final uri = ResourceUri.parse('file:///_:/path');
          expect(uri.fsPath, isWindows ? '\\_:\\path' : '/_:/path');
        },
      );

      test('URI#file, no path-is-uri check', () {
        // we don't complain here
        final value = ResourceUri.file('file://path/to/file');
        expect(value.scheme, 'file');
        expect(value.authority, '');
        expect(value.path, '/file://path/to/file');
      });

      test('URI#file, always slash', () {
        var value = ResourceUri.file('a.file');
        expect(value.scheme, 'file');
        expect(value.authority, '');
        expect(value.path, '/a.file');
        expect(value.toString(), 'file:///a.file');

        value = ResourceUri.parse(value.toString());
        expect(value.scheme, 'file');
        expect(value.authority, '');
        expect(value.path, '/a.file');
        expect(value.toString(), 'file:///a.file');
      });

      test('URI.toString, only scheme and query', () {
        final value = ResourceUri.parse('stuff:?qüery');
        expect(value.toString(), 'stuff:?q%C3%BCery');
      });

      test('URI#toString, upper-case percent espaces', () {
        final value = ResourceUri.parse('file://sh%c3%a4res/path');
        expect(value.toString(), 'file://sh%C3%A4res/path');
      });

      test('URI#toString, lower-case windows drive letter', () {
        expect(
          ResourceUri.parse('untitled:c:/Users/jrieken/Code/abc.txt')
              .toString(),
          'untitled:c%3A/Users/jrieken/Code/abc.txt',
        );
        expect(
          ResourceUri.parse('untitled:C:/Users/jrieken/Code/abc.txt')
              .toString(),
          'untitled:c%3A/Users/jrieken/Code/abc.txt',
        );
      });

      test('URI#toString preserves drive-like HTTP path case', () {
        final schemes = ['http', 'https', 'HtTp', 'HTTPS'];
        for (final scheme in schemes) {
          final uri = ResourceUri.parse('$scheme://example.test/C:/Secret');
          expect(uri.toString(), '$scheme://example.test/C%3A/Secret');
          expect(
            uri.toString(skipEncoding: true),
            '$scheme://example.test/C:/Secret',
          );
          expect(
            ResourceUri.parse(uri.toString()).toString(skipEncoding: true),
            '$scheme://example.test/C:/Secret',
          );
        }
      });

      test('URI#toString retains non-HTTP drive-letter normalization', () {
        final schemes = ['file', 'untitled', 'vscode-remote', 'custom'];
        for (final scheme in schemes) {
          expect(
            ResourceUri.parse('$scheme://server/C:/Secret')
                .toString(skipEncoding: true),
            '$scheme://server/c:/Secret',
          );
        }
      });

      test('URI#toString, escape all the bits', () {
        final value = ResourceUri.file(
          '/Users/jrieken/Code/_samples/18500/Mödel + Other Thîngß/model.js',
        );
        expect(
          value.toString(),
          'file:///Users/jrieken/Code/_samples/18500/M%C3%B6del%20%2B%20Other%20Th%C3%AEng%C3%9F/model.js',
        );
      });

      test('URI#toString, don\'t encode port', () {
        var value = ResourceUri.parse('http://localhost:8080/far');
        expect(value.toString(), 'http://localhost:8080/far');

        value = ResourceUri(
          scheme: 'http',
          authority: 'löcalhost:8080',
          path: '/far',
        );
        expect(value.toString(), 'http://l%C3%B6calhost:8080/far');
      });

      test('URI#toString, user information in authority', () {
        var value = ResourceUri.parse('http://foo:bar@localhost/far');
        expect(value.toString(), 'http://foo:bar@localhost/far');

        value = ResourceUri.parse('http://foo@localhost/far');
        expect(value.toString(), 'http://foo@localhost/far');

        value = ResourceUri.parse('http://foo:bAr@localhost:8080/far');
        expect(value.toString(), 'http://foo:bAr@localhost:8080/far');

        value = ResourceUri.parse('http://foo@localhost:8080/far');
        expect(value.toString(), 'http://foo@localhost:8080/far');

        value = ResourceUri(
          scheme: 'http',
          authority: 'föö:bör@löcalhost:8080',
          path: '/far',
        );
        expect(
          value.toString(),
          'http://f%C3%B6%C3%B6:b%C3%B6r@l%C3%B6calhost:8080/far',
        );
      });

      test(
        'URI#toString, colon in password splits userinfo at the first colon',
        () {
          final value = ResourceUri.parse('http://foo:pa:ss@localhost/far');
          expect(value.toString(), 'http://foo:pa%3Ass@localhost/far');
          expect(
            ResourceUri.parse(value.toString()).authority,
            'foo:pa:ss@localhost',
          );
        },
      );

      test('correctFileUriToFilePath2', () {
        void test(String input, String expected) {
          final value = ResourceUri.parse(input);
          expect(value.fsPath, expected, reason: input);
          final value2 = ResourceUri.file(value.fsPath);
          expect(value2.fsPath, expected, reason: input);
          expect(value.toString(), value2.toString());
        }

        test('file:///c:/alex.txt', isWindows ? 'c:\\alex.txt' : 'c:/alex.txt');
        test(
          'file:///c:/Source/Z%C3%BCrich%20or%20Zurich%20(%CB%88zj%CA%8A%C9%99r%C9%AAk,/Code/resources/app/plugins',
          isWindows
              ? 'c:\\Source\\Zürich or Zurich (ˈzjʊərɪk,\\Code\\resources\\app\\plugins'
              : 'c:/Source/Zürich or Zurich (ˈzjʊərɪk,/Code/resources/app/plugins',
        );
        test(
          'file://monacotools/folder/isi.txt',
          isWindows
              ? '\\\\monacotools\\folder\\isi.txt'
              : '//monacotools/folder/isi.txt',
        );
        test(
          'file://monacotools1/certificates/SSL/',
          isWindows
              ? '\\\\monacotools1\\certificates\\SSL\\'
              : '//monacotools1/certificates/SSL/',
        );
      });

      test('URI - http, query & toString', () {
        var uri = ResourceUri.parse(
          'https://go.microsoft.com/fwlink/?LinkId=518008',
        );
        expect(uri.query, 'LinkId=518008');
        expect(
          uri.toString(skipEncoding: true),
          'https://go.microsoft.com/fwlink/?LinkId=518008',
        );
        expect(
          uri.toString(),
          'https://go.microsoft.com/fwlink/?LinkId%3D518008',
        );

        var uri2 = ResourceUri.parse(uri.toString());
        expect(uri2.query, 'LinkId=518008');
        expect(uri2.query, uri.query);

        uri = ResourceUri.parse(
          'https://go.microsoft.com/fwlink/?LinkId=518008&foö&ké¥=üü',
        );
        expect(uri.query, 'LinkId=518008&foö&ké¥=üü');
        expect(
          uri.toString(skipEncoding: true),
          'https://go.microsoft.com/fwlink/?LinkId=518008&foö&ké¥=üü',
        );
        expect(
          uri.toString(),
          'https://go.microsoft.com/fwlink/?LinkId%3D518008%26fo%C3%B6%26k%C3%A9%C2%A5%3D%C3%BC%C3%BC',
        );

        uri2 = ResourceUri.parse(uri.toString());
        expect(uri2.query, 'LinkId=518008&foö&ké¥=üü');
        expect(uri2.query, uri.query);

        // #24849
        uri = ResourceUri.parse('https://twitter.com/search?src=typd&q=%23tag');
        expect(
          uri.toString(skipEncoding: true),
          'https://twitter.com/search?src=typd&q=%23tag',
        );
      });

      test('class URI cannot represent relative file paths #34449', () {
        var path = '/foo/bar';
        expect(ResourceUri.file(path).path, path);
        path = 'foo/bar';
        expect(ResourceUri.file(path).path, '/foo/bar');
        path = './foo/bar';
        expect(
          ResourceUri.file(path).path,
          '/./foo/bar',
        ); // missing normalization

        final fileUri1 = ResourceUri.parse('file:foo/bar');
        expect(fileUri1.path, '/foo/bar');
        expect(fileUri1.authority, '');
        final uri = fileUri1.toString();
        expect(uri, 'file:///foo/bar');
        final fileUri2 = ResourceUri.parse(uri);
        expect(fileUri2.path, '/foo/bar');
        expect(fileUri2.authority, '');
      });

      test(
        'Ctrl click to follow hash query param url gets urlencoded #49628',
        () {
          var input = 'http://localhost:3000/#/foo?bar=baz';
          var uri = ResourceUri.parse(input);
          expect(uri.toString(skipEncoding: true), input);

          input = 'http://localhost:3000/foo?bar=baz';
          uri = ResourceUri.parse(input);
          expect(uri.toString(skipEncoding: true), input);
        },
      );

      test('Unable to open \'%A0.txt\': URI malformed #76506', () {
        var uri = ResourceUri.file('/foo/%A0.txt');
        var uri2 = ResourceUri.parse(uri.toString());
        expect(uri.scheme, uri2.scheme);
        expect(uri.path, uri2.path);

        uri = ResourceUri.file('/foo/%2e.txt');
        uri2 = ResourceUri.parse(uri.toString());
        expect(uri.scheme, uri2.scheme);
        expect(uri.path, uri2.path);
      });

      test('from, from(strict), revive', () {
        expect(
          () => ResourceUri(scheme: '', strict: true),
          throwsFormatException,
        );
        expect(ResourceUri(scheme: '').scheme, 'file');
        expect(ResourceUri.fromJson({'scheme': ''}).scheme, '');
      });

      test('Unable to open \'%A0.txt\': URI malformed #76506, part 2', () {
        expect(
          ResourceUri.parse('file://some/%.txt').toString(),
          'file://some/%25.txt',
        );
        expect(
          ResourceUri.parse('file://some/%A0.txt').toString(),
          'file://some/%25A0.txt',
        );
      });

      test('URI - (de)serialize', () {
        final values = [
          ResourceUri.parse('http://localhost:8080/far'),
          ResourceUri.file('c:\\test with %25\\c#code'),
          ResourceUri.file('\\\\shäres\\path\\c#\\plugin.json'),
          ResourceUri.parse('http://api/files/test.me?t=1234'),
          ResourceUri.parse('http://api/files/test.me?t=1234#fff'),
          ResourceUri.parse('http://api/files/test.me#fff'),
        ];

        // console.profile();
        // var c = 100000;
        // while (c-- > 0) {
        for (final value in values) {
          final data = value.toJson();
          final clone = ResourceUri.fromJson(data);

          expect(clone.scheme, value.scheme);
          expect(clone.authority, value.authority);
          expect(clone.path, value.path);
          expect(clone.query, value.query);
          expect(clone.fragment, value.fragment);
          expect(clone.fsPath, value.fsPath);
          expect(clone.toString(), value.toString());
        }
        // }
        // console.profileEnd();
      });
      // Upstream also compares with the class URL of JavaScript.
      void assertJoined(String base, String fragment, String expected) {
        expect(
          ResourceUri.parse(base)
              .joinPath([fragment])
              .toString(skipEncoding: true),
          expected,
        );
      }

      test('URI#joinPath', () {
        assertJoined('file:///foo/', '../../bazz', 'file:///bazz');
        assertJoined('file:///foo', '../../bazz', 'file:///bazz');
        assertJoined('file:///foo', '../../bazz', 'file:///bazz');
        assertJoined('file:///foo/bar/', './bazz', 'file:///foo/bar/bazz');
        assertJoined('file:///foo/bar', './bazz', 'file:///foo/bar/bazz');
        assertJoined('file:///foo/bar', 'bazz', 'file:///foo/bar/bazz');

        // "auto-path" scheme
        assertJoined('file:', 'bazz', 'file:///bazz');
        assertJoined('http://domain', 'bazz', 'http://domain/bazz');
        assertJoined('https://domain', 'bazz', 'https://domain/bazz');
        assertJoined('http:', 'bazz', 'http:/bazz');
        assertJoined('https:', 'bazz', 'https:/bazz');

        // no "auto-path" scheme with and w/o paths
        assertJoined('foo:/', 'bazz', 'foo:/bazz');
        assertJoined('foo://bar/', 'bazz', 'foo://bar/bazz');

        // no "auto-path" + no path -> error
        expect(() => assertJoined('foo:', 'bazz', ''), throwsStateError);
        expect(() => assertJoined('foo://bar', 'bazz', ''), throwsStateError);
      });

      if (system != .windows) {
        test('URI#joinPath (posix)', () {
          assertJoined('file:///c:/foo/', '../../bazz', 'file:///bazz');
          assertJoined(
            'file://server/share/c:/',
            '../../bazz',
            'file://server/bazz',
          );
          assertJoined(
            'file://server/share/c:',
            '../../bazz',
            'file://server/bazz',
          );

          assertJoined(
            'file://ser/foo/',
            '../../bazz',
            'file://ser/bazz',
          ); // Firefox -> Different, Edge, Chrome, Safar -> OK
          assertJoined(
            'file://ser/foo',
            '../../bazz',
            'file://ser/bazz',
          ); // Firefox -> Different, Edge, Chrome, Safar -> OK
        });
      }

      if (system == .windows) {
        test('URI#joinPath (windows)', () {
          assertJoined('file:///c:/foo/', '../../bazz', 'file:///c:/bazz');
          assertJoined(
            'file://server/share/c:/',
            '../../bazz',
            'file://server/share/bazz',
          );
          assertJoined(
            'file://server/share/c:',
            '../../bazz',
            'file://server/share/bazz',
          );

          assertJoined('file://ser/foo/', '../../bazz', 'file://ser/foo/bazz');
          assertJoined('file://ser/foo', '../../bazz', 'file://ser/foo/bazz');

          //https://github.com/microsoft/vscode/issues/93831
          assertJoined(
            'file:///c:/foo/bar',
            './other/foo.img',
            'file:///c:/foo/bar/other/foo.img',
          );
        });
      }

      test('vscode-uri: URI.toString() wrongly encode IPv6 literals #154048', () {
        expect(
          ResourceUri.parse(
            'http://[FEDC:BA98:7654:3210:FEDC:BA98:7654:3210]:80/index.html',
          ).toString(),
          'http://[fedc:ba98:7654:3210:fedc:ba98:7654:3210]:80/index.html',
        );

        expect(
          ResourceUri.parse(
            'http://user@[FEDC:BA98:7654:3210:FEDC:BA98:7654:3210]:80/index.html',
          ).toString(),
          'http://user@[fedc:ba98:7654:3210:fedc:ba98:7654:3210]:80/index.html',
        );
        expect(
          ResourceUri.parse(
            'http://us[er@[FEDC:BA98:7654:3210:FEDC:BA98:7654:3210]:80/index.html',
          ).toString(),
          'http://us%5Ber@[fedc:ba98:7654:3210:fedc:ba98:7654:3210]:80/index.html',
        );
      });

      test('File paths containing apostrophes break URI parsing and cannot be opened #276075', () {
        if (isWindows) {
          final filePath =
              'C:\\Users\\Abd-al-Haseeb\'s_Dell\\Studio\\w3mage\\wp-content\\database.ht.sqlite';
          final uri = ResourceUri.file(filePath);
          expect(
            uri.path,
            '/C:/Users/Abd-al-Haseeb\'s_Dell/Studio/w3mage/wp-content/database.ht.sqlite',
          );
          expect(
            uri.fsPath,
            'c:\\Users\\Abd-al-Haseeb\'s_Dell\\Studio\\w3mage\\wp-content\\database.ht.sqlite',
          );
        }
      });
    });
  }

  // The tests below are our own.

  test('says why a URI is wrong', () {
    void check(ResourceUri Function() create, String message) => expect(
      create,
      throwsA(isFormatException.having((e) => e.message, 'message', message)),
    );

    check(
      () => ResourceUri.parse('//a/b?c#d', strict: true),
      '[UriError]: Scheme is missing: {scheme: "", authority: "a", '
      'path: "/b", query: "c", fragment: "d"}',
    );
    check(
      () => ResourceUri(scheme: 'a\u{1F600}b c'),
      "[UriError]: Scheme contains illegal characters. Found '\u{1F600}' at "
      'index 1 (2 total) (len:6)',
    );
    // Right characters, but not at the start.
    check(
      () => ResourceUri(scheme: '+a'),
      '[UriError]: Scheme contains illegal characters. (len:2)',
    );
    check(
      () => ResourceUri(scheme: 'a', authority: 'b', path: 'c'),
      '[UriError]: If a URI contains an authority component, then the path '
      'component must either be empty or begin with a slash ("/") character',
    );
    check(
      () => ResourceUri(scheme: 'a', path: '//c'),
      '[UriError]: If a URI does not contain an authority component, then the '
      'path cannot begin with two slash characters ("//")',
    );
  });

  test('half of a surrogate pair cannot be encoded', () {
    final uri = ResourceUri(scheme: 'a', path: 'b\ud800');
    expect(uri.toString, throwsFormatException);
    expect(uri.toString(skipEncoding: true), 'a:b\ud800');
    expect('${ResourceUri(scheme: 'a', path: '\u{1F600}')}', 'a:%F0%9F%98%80');
  });

  test('decodes as much as it can', () {
    for (final (encoded, path) in [
      ('%EF%BB%BFa', '\uFEFFa'),
      ('%41%EF%BB%BF', 'A\uFEFF'),
      ('%C3%41', '%C3A'),
      ('%zz%41', '%zzA'),
      ('%4', '%4'),
      ('%00a', '\u0000a'),
      ('%ED%A0%80', '%ED%A0%80'),
      ('%C3%B6%80%C3%B6', '%C3%B6%80\u00F6'),
      ('%C1%81', '%C1%81'),
      ('%C2%80%DF%BF', '\u0080\u07FF'),
      ('%C2%C0', '%C2%C0'),
      ('%E0%9F%BF', '%E0%9F%BF'),
      ('%E0%C0%80', '%E0%C0%80'),
      ('%E0%A0%80%EF%BF%BF', '\u0800\uFFFF'),
      ('%E1%80%80%EC%BF%BF', '\u1000\uCFFF'),
      ('%E1%C0%80', '%E1%C0%80'),
      ('%E1%80%7F', '%E1%80\u007F'),
      ('%E1%80%C0', '%E1%80%C0'),
      ('%ED%80%80', '\uD000'),
      ('%ED%9F%BF%EE%80%80', '\uD7FF\uE000'),
      ('%F0%8F%BF%BF', '%F0%8F%BF%BF'),
      ('%F0%90%80%80%F4%8F%BF%BF', '\u{10000}\u{10FFFF}'),
      ('%F1%80%80%80%F3%BF%BF%BF', '\u{40000}\u{FFFFF}'),
      ('%F0%C0%80%80', '%F0%C0%80%80'),
      ('%F1%C0%80%80', '%F1%C0%80%80'),
      ('%F4%80%80%80', '\u{100000}'),
      ('%F4%90%80%80', '%F4%90%80%80'),
      ('%F5%80%80%80', '%F5%80%80%80'),
      ('%F1%80%80', '%F1%80%80'),
      ('%F1%80%80%41', '%F1%80%80A'),
      ('%E1%zz%80', '%E1%zz%80'),
    ]) {
      expect(ResourceUri.parse('a:$encoded').path, path);
    }
  });

  test('equal are those with the same text', () {
    final uri = ResourceUri.parse('a://b/c?d#e');
    expect(ResourceUri.parse('a://b/c?d#e'), uri);
    expect(ResourceUri.parse('a://b/c?d#e').hashCode, uri.hashCode);
    for (final other in [
      uri.copyWith(scheme: 'x'),
      uri.copyWith(authority: 'x'),
      uri.copyWith(path: '/x'),
      uri.copyWith(query: 'x'),
      uri.copyWith(fragment: 'x'),
    ]) {
      expect(other, isNot(uri));
    }
    for (final (a, b) in [
      ('file:///C:/a', 'file:///c:/a'),
      ('http://EXAMPLE.com/a', 'http://example.com/a'),
    ]) {
      expect(ResourceUri.parse(a), ResourceUri.parse(b));
      expect({ResourceUri.parse(a): 1}[ResourceUri.parse(b)], 1);
    }
    expect(
      ResourceUri.parse('http://a/C:/a'),
      isNot(ResourceUri.parse('http://a/c:/a')),
    );
  });

  test('joinPath on Windows', () {
    operatingSystem = .windows;
    addTearDown(() => operatingSystem = .linux);
    expect(ResourceUri.parse('file:///C:/a').joinPath(['b']).path, '/C:/a/b');
    // Only a file has the paths of Windows.
    expect(ResourceUri.parse(r'a:/x\y').joinPath(['b']).path, r'/x\y/b');
  });

  test('JSON has only the components that are not empty', () {
    expect(ResourceUri.parse('a://b/c?d#e').toJson(), {
      r'$mid': 1,
      'scheme': 'a',
      'authority': 'b',
      'path': '/c',
      'query': 'd',
      'fragment': 'e',
    });
    expect(ResourceUri.parse('a:').toJson(), {r'$mid': 1, 'scheme': 'a'});
    // No validation.
    expect(ResourceUri.fromJson({'path': '//x'}).path, '//x');
  });

  test('can keep the case of the drive letter', () {
    final uri = ResourceUri.file('/C:/a');
    expect(uri.fsPath, 'c:/a');
    expect(uri.toFsPath(keepDriveLetterCasing: true), 'C:/a');
    // Nothing but the drive
    expect(ResourceUri.file('/C:').fsPath, 'c:');
  });
}
