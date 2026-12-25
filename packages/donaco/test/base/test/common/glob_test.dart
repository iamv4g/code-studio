// Upstream: src/vs/base/test/common/glob.test.ts
import 'package:donaco/src/base/common/glob.dart';
import 'package:donaco/src/base/common/path.dart';
import 'package:donaco/src/base/common/platform.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:test/test.dart';

import 'utils.dart';

String nativeSep(String slashPath) =>
    slashPath.replaceAll('/', PathStyle.platform.separator);

GlobPattern _glob(Object pattern) =>
    pattern is GlobPattern ? pattern : GlobPattern(pattern as String);

void assertGlobMatch(Object pattern, String input, {bool? ignoreCase}) {
  final glob = _glob(pattern);
  for (final path in [input, nativeSep(input)]) {
    expect(
      glob.matches(path, ignoreCase: ignoreCase),
      isTrue,
      reason: '$glob should match $path',
    );
  }
}

void assertNoGlobMatch(Object pattern, String input, {bool? ignoreCase}) {
  final glob = _glob(pattern);
  for (final path in [input, nativeSep(input)]) {
    expect(
      glob.matches(path, ignoreCase: ignoreCase),
      isFalse,
      reason: '$glob should not match $path',
    );
  }
}

/// Runs [body] as on each system. Upstream only runs as on the one of the
/// machine.
void onEachSystem(void Function() body) {
  final original = operatingSystem;
  addTearDown(() => operatingSystem = original);
  for (final system in OperatingSystem.values) {
    operatingSystem = system;
    body();
  }
}

void main() {
  group('Glob', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('simple', () {
      var p = 'node_modules';

      assertGlobMatch(p, 'node_modules');
      assertNoGlobMatch(p, 'node_module');
      assertNoGlobMatch(p, '/node_modules');
      assertNoGlobMatch(p, 'test/node_modules');

      p = 'test.txt';
      assertGlobMatch(p, 'test.txt');
      assertNoGlobMatch(p, 'test?txt');
      assertNoGlobMatch(p, '/text.txt');
      assertNoGlobMatch(p, 'test/test.txt');

      p = 'test(.txt';
      assertGlobMatch(p, 'test(.txt');
      assertNoGlobMatch(p, 'test?txt');

      p = 'qunit';

      assertGlobMatch(p, 'qunit');
      assertNoGlobMatch(p, 'qunit.css');
      assertNoGlobMatch(p, 'test/qunit');

      // Absolute

      p = '/DNXConsoleApp/**/*.cs';
      assertGlobMatch(p, '/DNXConsoleApp/Program.cs');
      assertGlobMatch(p, '/DNXConsoleApp/foo/Program.cs');

      p = 'C:/DNXConsoleApp/**/*.cs';
      assertGlobMatch(p, r'C:\DNXConsoleApp\Program.cs');
      assertGlobMatch(p, r'C:\DNXConsoleApp\foo\Program.cs');

      p = '*';
      assertGlobMatch(p, '');
    });

    test('dot hidden', () {
      var p = '.*';

      assertGlobMatch(p, '.git');
      assertGlobMatch(p, '.hidden.txt');
      assertNoGlobMatch(p, 'git');
      assertNoGlobMatch(p, 'hidden.txt');
      assertNoGlobMatch(p, 'path/.git');
      assertNoGlobMatch(p, 'path/.hidden.txt');

      p = '**/.*';
      assertGlobMatch(p, '.git');
      assertGlobMatch(p, '/.git');
      assertGlobMatch(p, '.hidden.txt');
      assertNoGlobMatch(p, 'git');
      assertNoGlobMatch(p, 'hidden.txt');
      assertGlobMatch(p, 'path/.git');
      assertGlobMatch(p, 'path/.hidden.txt');
      assertGlobMatch(p, '/path/.git');
      assertGlobMatch(p, '/path/.hidden.txt');
      assertNoGlobMatch(p, 'path/git');
      assertNoGlobMatch(p, 'pat.h/hidden.txt');

      p = '._*';

      assertGlobMatch(p, '._git');
      assertGlobMatch(p, '._hidden.txt');
      assertNoGlobMatch(p, 'git');
      assertNoGlobMatch(p, 'hidden.txt');
      assertNoGlobMatch(p, 'path/._git');
      assertNoGlobMatch(p, 'path/._hidden.txt');

      p = '**/._*';
      assertGlobMatch(p, '._git');
      assertGlobMatch(p, '._hidden.txt');
      assertNoGlobMatch(p, 'git');
      assertNoGlobMatch(p, 'hidden._txt');
      assertGlobMatch(p, 'path/._git');
      assertGlobMatch(p, 'path/._hidden.txt');
      assertGlobMatch(p, '/path/._git');
      assertGlobMatch(p, '/path/._hidden.txt');
      assertNoGlobMatch(p, 'path/git');
      assertNoGlobMatch(p, 'pat.h/hidden._txt');
    });

    test('file pattern', () {
      var p = '*.js';

      assertGlobMatch(p, 'foo.js');
      assertNoGlobMatch(p, 'folder/foo.js');
      assertNoGlobMatch(p, '/node_modules/foo.js');
      assertNoGlobMatch(p, 'foo.jss');
      assertNoGlobMatch(p, 'some.js/test');

      p = 'html.*';
      assertGlobMatch(p, 'html.js');
      assertGlobMatch(p, 'html.txt');
      assertNoGlobMatch(p, 'htm.txt');

      p = '*.*';
      assertGlobMatch(p, 'html.js');
      assertGlobMatch(p, 'html.txt');
      assertGlobMatch(p, 'htm.txt');
      assertNoGlobMatch(p, 'folder/foo.js');
      assertNoGlobMatch(p, '/node_modules/foo.js');

      p = 'node_modules/test/*.js';
      assertGlobMatch(p, 'node_modules/test/foo.js');
      assertNoGlobMatch(p, 'folder/foo.js');
      assertNoGlobMatch(p, '/node_module/test/foo.js');
      assertNoGlobMatch(p, 'foo.jss');
      assertNoGlobMatch(p, 'some.js/test');
    });

    test('star', () {
      var p = 'node*modules';

      assertGlobMatch(p, 'node_modules');
      assertGlobMatch(p, 'node_super_modules');
      assertNoGlobMatch(p, 'node_module');
      assertNoGlobMatch(p, '/node_modules');
      assertNoGlobMatch(p, 'test/node_modules');

      p = '*';
      assertGlobMatch(p, 'html.js');
      assertGlobMatch(p, 'html.txt');
      assertGlobMatch(p, 'htm.txt');
      assertNoGlobMatch(p, 'folder/foo.js');
      assertNoGlobMatch(p, '/node_modules/foo.js');
    });

    test('file / folder match', () {
      const p = '**/node_modules/**';

      assertGlobMatch(p, 'node_modules');
      assertGlobMatch(p, 'node_modules/');
      assertGlobMatch(p, 'a/node_modules');
      assertGlobMatch(p, 'a/node_modules/');
      assertGlobMatch(p, 'node_modules/foo');
      assertGlobMatch(p, 'foo/node_modules/foo/bar');

      assertGlobMatch(p, '/node_modules');
      assertGlobMatch(p, '/node_modules/');
      assertGlobMatch(p, '/a/node_modules');
      assertGlobMatch(p, '/a/node_modules/');
      assertGlobMatch(p, '/node_modules/foo');
      assertGlobMatch(p, '/foo/node_modules/foo/bar');
    });

    test('questionmark', () {
      var p = 'node?modules';

      assertGlobMatch(p, 'node_modules');
      assertNoGlobMatch(p, 'node_super_modules');
      assertNoGlobMatch(p, 'node_module');
      assertNoGlobMatch(p, '/node_modules');
      assertNoGlobMatch(p, 'test/node_modules');

      p = '?';
      assertGlobMatch(p, 'h');
      assertNoGlobMatch(p, 'html.txt');
      assertNoGlobMatch(p, 'htm.txt');
      assertNoGlobMatch(p, 'folder/foo.js');
      assertNoGlobMatch(p, '/node_modules/foo.js');
    });

    test('globstar', () {
      var p = '**/*.js';

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, '/foo.js');
      assertGlobMatch(p, 'folder/foo.js');
      assertGlobMatch(p, '/node_modules/foo.js');
      assertNoGlobMatch(p, 'foo.jss');
      assertNoGlobMatch(p, 'some.js/test');
      assertNoGlobMatch(p, '/some.js/test');
      assertNoGlobMatch(p, r'\some.js\test');

      p = '**/project.json';

      assertGlobMatch(p, 'project.json');
      assertGlobMatch(p, '/project.json');
      assertGlobMatch(p, 'some/folder/project.json');
      assertGlobMatch(p, '/some/folder/project.json');
      assertNoGlobMatch(p, 'some/folder/file_project.json');
      assertNoGlobMatch(p, 'some/folder/fileproject.json');
      assertNoGlobMatch(p, 'some/rrproject.json');
      assertNoGlobMatch(p, r'some\rrproject.json');

      p = 'test/**';
      assertGlobMatch(p, 'test');
      assertGlobMatch(p, 'test/foo');
      assertGlobMatch(p, 'test/foo/');
      assertGlobMatch(p, 'test/foo.js');
      assertGlobMatch(p, 'test/other/foo.js');
      assertNoGlobMatch(p, 'est/other/foo.js');

      p = '**';
      assertGlobMatch(p, '/');
      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, 'folder/foo.js');
      assertGlobMatch(p, 'folder/foo/');
      assertGlobMatch(p, '/node_modules/foo.js');
      assertGlobMatch(p, 'foo.jss');
      assertGlobMatch(p, 'some.js/test');

      p = 'test/**/*.js';
      assertGlobMatch(p, 'test/foo.js');
      assertGlobMatch(p, 'test/other/foo.js');
      assertGlobMatch(p, 'test/other/more/foo.js');
      assertNoGlobMatch(p, 'test/foo.ts');
      assertNoGlobMatch(p, 'test/other/foo.ts');
      assertNoGlobMatch(p, 'test/other/more/foo.ts');

      p = '**/**/*.js';

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, '/foo.js');
      assertGlobMatch(p, 'folder/foo.js');
      assertGlobMatch(p, '/node_modules/foo.js');
      assertNoGlobMatch(p, 'foo.jss');
      assertNoGlobMatch(p, 'some.js/test');

      p = '**/node_modules/**/*.js';

      assertNoGlobMatch(p, 'foo.js');
      assertNoGlobMatch(p, 'folder/foo.js');
      assertGlobMatch(p, 'node_modules/foo.js');
      assertGlobMatch(p, '/node_modules/foo.js');
      assertGlobMatch(p, 'node_modules/some/folder/foo.js');
      assertGlobMatch(p, '/node_modules/some/folder/foo.js');
      assertNoGlobMatch(p, 'node_modules/some/folder/foo.ts');
      assertNoGlobMatch(p, 'foo.jss');
      assertNoGlobMatch(p, 'some.js/test');

      p = '{**/node_modules/**,**/.git/**,**/bower_components/**}';

      assertGlobMatch(p, 'node_modules');
      assertGlobMatch(p, '/node_modules');
      assertGlobMatch(p, '/node_modules/more');
      assertGlobMatch(p, 'some/test/node_modules');
      assertGlobMatch(p, r'some\test\node_modules');
      assertGlobMatch(p, '/some/test/node_modules');
      assertGlobMatch(p, r'\some\test\node_modules');
      assertGlobMatch(p, r'C:\\some\test\node_modules');
      assertGlobMatch(p, r'C:\\some\test\node_modules\more');

      assertGlobMatch(p, 'bower_components');
      assertGlobMatch(p, 'bower_components/more');
      assertGlobMatch(p, '/bower_components');
      assertGlobMatch(p, 'some/test/bower_components');
      assertGlobMatch(p, r'some\test\bower_components');
      assertGlobMatch(p, '/some/test/bower_components');
      assertGlobMatch(p, r'\some\test\bower_components');
      assertGlobMatch(p, r'C:\\some\test\bower_components');
      assertGlobMatch(p, r'C:\\some\test\bower_components\more');

      assertGlobMatch(p, '.git');
      assertGlobMatch(p, '/.git');
      assertGlobMatch(p, 'some/test/.git');
      assertGlobMatch(p, r'some\test\.git');
      assertGlobMatch(p, '/some/test/.git');
      assertGlobMatch(p, r'\some\test\.git');
      assertGlobMatch(p, r'C:\\some\test\.git');

      assertNoGlobMatch(p, 'tempting');
      assertNoGlobMatch(p, '/tempting');
      assertNoGlobMatch(p, 'some/test/tempting');
      assertNoGlobMatch(p, r'some\test\tempting');
      assertNoGlobMatch(p, '/some/test/tempting');
      assertNoGlobMatch(p, r'\some\test\tempting');
      assertNoGlobMatch(p, r'C:\\some\test\tempting');

      p = '{**/package.json,**/project.json}';
      assertGlobMatch(p, 'package.json');
      assertGlobMatch(p, '/package.json');
      assertNoGlobMatch(p, 'xpackage.json');
      assertNoGlobMatch(p, '/xpackage.json');
    });

    test('issue 41724', () {
      var p = 'some/**/*.js';

      assertGlobMatch(p, 'some/foo.js');
      assertGlobMatch(p, 'some/folder/foo.js');
      assertNoGlobMatch(p, 'something/foo.js');
      assertNoGlobMatch(p, 'something/folder/foo.js');

      p = 'some/**/*';

      assertGlobMatch(p, 'some/foo.js');
      assertGlobMatch(p, 'some/folder/foo.js');
      assertNoGlobMatch(p, 'something/foo.js');
      assertNoGlobMatch(p, 'something/folder/foo.js');
    });

    test('brace expansion', () {
      var p = '*.{html,js}';

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, 'foo.html');
      assertNoGlobMatch(p, 'folder/foo.js');
      assertNoGlobMatch(p, '/node_modules/foo.js');
      assertNoGlobMatch(p, 'foo.jss');
      assertNoGlobMatch(p, 'some.js/test');

      p = '*.{html}';

      assertGlobMatch(p, 'foo.html');
      assertNoGlobMatch(p, 'foo.js');
      assertNoGlobMatch(p, 'folder/foo.js');
      assertNoGlobMatch(p, '/node_modules/foo.js');
      assertNoGlobMatch(p, 'foo.jss');
      assertNoGlobMatch(p, 'some.js/test');

      p = '{node_modules,testing}';
      assertGlobMatch(p, 'node_modules');
      assertGlobMatch(p, 'testing');
      assertNoGlobMatch(p, 'node_module');
      assertNoGlobMatch(p, 'dtesting');

      p = '**/{foo,bar}';
      assertGlobMatch(p, 'foo');
      assertGlobMatch(p, 'bar');
      assertGlobMatch(p, 'test/foo');
      assertGlobMatch(p, 'test/bar');
      assertGlobMatch(p, 'other/more/foo');
      assertGlobMatch(p, 'other/more/bar');
      assertGlobMatch(p, '/foo');
      assertGlobMatch(p, '/bar');
      assertGlobMatch(p, '/test/foo');
      assertGlobMatch(p, '/test/bar');
      assertGlobMatch(p, '/other/more/foo');
      assertGlobMatch(p, '/other/more/bar');

      p = '{foo,bar}/**';
      assertGlobMatch(p, 'foo');
      assertGlobMatch(p, 'bar');
      assertGlobMatch(p, 'bar/');
      assertGlobMatch(p, 'foo/test');
      assertGlobMatch(p, 'bar/test');
      assertGlobMatch(p, 'bar/test/');
      assertGlobMatch(p, 'foo/other/more');
      assertGlobMatch(p, 'bar/other/more');
      assertGlobMatch(p, 'bar/other/more/');

      p = '{**/*.d.ts,**/*.js}';

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, 'testing/foo.js');
      assertGlobMatch(p, r'testing\foo.js');
      assertGlobMatch(p, '/testing/foo.js');
      assertGlobMatch(p, r'\testing\foo.js');
      assertGlobMatch(p, r'C:\testing\foo.js');

      assertGlobMatch(p, 'foo.d.ts');
      assertGlobMatch(p, 'testing/foo.d.ts');
      assertGlobMatch(p, r'testing\foo.d.ts');
      assertGlobMatch(p, '/testing/foo.d.ts');
      assertGlobMatch(p, r'\testing\foo.d.ts');
      assertGlobMatch(p, r'C:\testing\foo.d.ts');

      assertNoGlobMatch(p, 'foo.d');
      assertNoGlobMatch(p, 'testing/foo.d');
      assertNoGlobMatch(p, r'testing\foo.d');
      assertNoGlobMatch(p, '/testing/foo.d');
      assertNoGlobMatch(p, r'\testing\foo.d');
      assertNoGlobMatch(p, r'C:\testing\foo.d');

      p = '{**/*.d.ts,**/*.js,path/simple.jgs}';

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, 'testing/foo.js');
      assertGlobMatch(p, r'testing\foo.js');
      assertGlobMatch(p, '/testing/foo.js');
      assertGlobMatch(p, 'path/simple.jgs');
      assertNoGlobMatch(p, '/path/simple.jgs');
      assertGlobMatch(p, r'\testing\foo.js');
      assertGlobMatch(p, r'C:\testing\foo.js');

      p = '{**/*.d.ts,**/*.js,foo.[0-9]}';

      assertGlobMatch(p, 'foo.5');
      assertGlobMatch(p, 'foo.8');
      assertNoGlobMatch(p, 'bar.5');
      assertNoGlobMatch(p, 'foo.f');
      assertGlobMatch(p, 'foo.js');

      p = 'prefix/{**/*.d.ts,**/*.js,foo.[0-9]}';

      assertGlobMatch(p, 'prefix/foo.5');
      assertGlobMatch(p, 'prefix/foo.8');
      assertNoGlobMatch(p, 'prefix/bar.5');
      assertNoGlobMatch(p, 'prefix/foo.f');
      assertGlobMatch(p, 'prefix/foo.js');
    });

    test('brackets', () {
      var p = 'foo.[0-9]';

      assertGlobMatch(p, 'foo.5');
      assertGlobMatch(p, 'foo.8');
      assertNoGlobMatch(p, 'bar.5');
      assertNoGlobMatch(p, 'foo.f');

      p = 'foo.[^0-9]';

      assertNoGlobMatch(p, 'foo.5');
      assertNoGlobMatch(p, 'foo.8');
      assertNoGlobMatch(p, 'bar.5');
      assertGlobMatch(p, 'foo.f');

      p = 'foo.[!0-9]';

      assertNoGlobMatch(p, 'foo.5');
      assertNoGlobMatch(p, 'foo.8');
      assertNoGlobMatch(p, 'bar.5');
      assertGlobMatch(p, 'foo.f');

      p = 'foo.[0!^*?]';

      assertNoGlobMatch(p, 'foo.5');
      assertNoGlobMatch(p, 'foo.8');
      assertGlobMatch(p, 'foo.0');
      assertGlobMatch(p, 'foo.!');
      assertGlobMatch(p, 'foo.^');
      assertGlobMatch(p, 'foo.*');
      assertGlobMatch(p, 'foo.?');

      p = 'foo[/]bar';

      assertNoGlobMatch(p, 'foo/bar');

      p = 'foo.[[]';

      assertGlobMatch(p, 'foo.[');

      p = 'foo.[]]';

      assertGlobMatch(p, 'foo.]');

      p = 'foo.[][!]';

      assertGlobMatch(p, 'foo.]');
      assertGlobMatch(p, 'foo.[');
      assertGlobMatch(p, 'foo.!');

      p = 'foo.[]-]';

      assertGlobMatch(p, 'foo.]');
      assertGlobMatch(p, 'foo.-');
    });

    test('full path', () {
      assertGlobMatch('testing/this/foo.txt', 'testing/this/foo.txt');
    });

    test('ending path', () {
      assertGlobMatch(
        '**/testing/this/foo.txt',
        'some/path/testing/this/foo.txt',
      );
    });

    test('prefix agnostic', () {
      var p = '**/*.js';

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, '/foo.js');
      assertGlobMatch(p, r'\foo.js');
      assertGlobMatch(p, 'testing/foo.js');
      assertGlobMatch(p, r'testing\foo.js');
      assertGlobMatch(p, '/testing/foo.js');
      assertGlobMatch(p, r'\testing\foo.js');
      assertGlobMatch(p, r'C:\testing\foo.js');

      assertNoGlobMatch(p, 'foo.ts');
      assertNoGlobMatch(p, 'testing/foo.ts');
      assertNoGlobMatch(p, r'testing\foo.ts');
      assertNoGlobMatch(p, '/testing/foo.ts');
      assertNoGlobMatch(p, r'\testing\foo.ts');
      assertNoGlobMatch(p, r'C:\testing\foo.ts');

      assertNoGlobMatch(p, 'foo.js.txt');
      assertNoGlobMatch(p, 'testing/foo.js.txt');
      assertNoGlobMatch(p, r'testing\foo.js.txt');
      assertNoGlobMatch(p, '/testing/foo.js.txt');
      assertNoGlobMatch(p, r'\testing\foo.js.txt');
      assertNoGlobMatch(p, r'C:\testing\foo.js.txt');

      assertNoGlobMatch(p, 'testing.js/foo');
      assertNoGlobMatch(p, r'testing.js\foo');
      assertNoGlobMatch(p, '/testing.js/foo');
      assertNoGlobMatch(p, r'\testing.js\foo');
      assertNoGlobMatch(p, r'C:\testing.js\foo');

      p = '**/foo.js';

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, '/foo.js');
      assertGlobMatch(p, r'\foo.js');
      assertGlobMatch(p, 'testing/foo.js');
      assertGlobMatch(p, r'testing\foo.js');
      assertGlobMatch(p, '/testing/foo.js');
      assertGlobMatch(p, r'\testing\foo.js');
      assertGlobMatch(p, r'C:\testing\foo.js');
    });

    test('cached properly', () {
      const p = '**/*.js';

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, 'testing/foo.js');
      assertGlobMatch(p, r'testing\foo.js');
      assertGlobMatch(p, '/testing/foo.js');
      assertGlobMatch(p, r'\testing\foo.js');
      assertGlobMatch(p, r'C:\testing\foo.js');

      assertNoGlobMatch(p, 'foo.ts');
      assertNoGlobMatch(p, 'testing/foo.ts');
      assertNoGlobMatch(p, r'testing\foo.ts');
      assertNoGlobMatch(p, '/testing/foo.ts');
      assertNoGlobMatch(p, r'\testing\foo.ts');
      assertNoGlobMatch(p, r'C:\testing\foo.ts');

      assertNoGlobMatch(p, 'foo.js.txt');
      assertNoGlobMatch(p, 'testing/foo.js.txt');
      assertNoGlobMatch(p, r'testing\foo.js.txt');
      assertNoGlobMatch(p, '/testing/foo.js.txt');
      assertNoGlobMatch(p, r'\testing\foo.js.txt');
      assertNoGlobMatch(p, r'C:\testing\foo.js.txt');

      assertNoGlobMatch(p, 'testing.js/foo');
      assertNoGlobMatch(p, r'testing.js\foo');
      assertNoGlobMatch(p, '/testing.js/foo');
      assertNoGlobMatch(p, r'\testing.js\foo');
      assertNoGlobMatch(p, r'C:\testing.js\foo');

      // Run again and make sure the regex are properly reused

      assertGlobMatch(p, 'foo.js');
      assertGlobMatch(p, 'testing/foo.js');
      assertGlobMatch(p, r'testing\foo.js');
      assertGlobMatch(p, '/testing/foo.js');
      assertGlobMatch(p, r'\testing\foo.js');
      assertGlobMatch(p, r'C:\testing\foo.js');

      assertNoGlobMatch(p, 'foo.ts');
      assertNoGlobMatch(p, 'testing/foo.ts');
      assertNoGlobMatch(p, r'testing\foo.ts');
      assertNoGlobMatch(p, '/testing/foo.ts');
      assertNoGlobMatch(p, r'\testing\foo.ts');
      assertNoGlobMatch(p, r'C:\testing\foo.ts');

      assertNoGlobMatch(p, 'foo.js.txt');
      assertNoGlobMatch(p, 'testing/foo.js.txt');
      assertNoGlobMatch(p, r'testing\foo.js.txt');
      assertNoGlobMatch(p, '/testing/foo.js.txt');
      assertNoGlobMatch(p, r'\testing\foo.js.txt');
      assertNoGlobMatch(p, r'C:\testing\foo.js.txt');

      assertNoGlobMatch(p, 'testing.js/foo');
      assertNoGlobMatch(p, r'testing.js\foo');
      assertNoGlobMatch(p, '/testing.js/foo');
      assertNoGlobMatch(p, r'\testing.js\foo');
      assertNoGlobMatch(p, r'C:\testing.js\foo');
    });

    test('invalid glob', () {
      const p = '**/*(.js';

      assertNoGlobMatch(p, 'foo.js');
    });

    test('split glob aware', () {
      expect(splitGlobAware('foo,bar', ','), ['foo', 'bar']);
      expect(splitGlobAware('foo', ','), ['foo']);
      expect(splitGlobAware('{foo,bar}', ','), ['{foo,bar}']);
      expect(splitGlobAware('foo,bar,{foo,bar}', ','), [
        'foo',
        'bar',
        '{foo,bar}',
      ]);
      expect(splitGlobAware('{foo,bar},foo,bar,{foo,bar}', ','), [
        '{foo,bar}',
        'foo',
        'bar',
        '{foo,bar}',
      ]);

      expect(splitGlobAware('[foo,bar]', ','), ['[foo,bar]']);
      expect(splitGlobAware('foo,bar,[foo,bar]', ','), [
        'foo',
        'bar',
        '[foo,bar]',
      ]);
      expect(splitGlobAware('[foo,bar],foo,bar,[foo,bar]', ','), [
        '[foo,bar]',
        'foo',
        'bar',
        '[foo,bar]',
      ]);
    });

    test('expression with non-trivia glob (issue 144458)', () {
      const pattern = '**/p*';

      expect(GlobPattern(pattern).matches('foo/barp'), false);
      expect(GlobPattern(pattern).matches('foo/bar/ap'), false);
      expect(GlobPattern(pattern).matches('ap'), false);

      expect(GlobPattern(pattern).matches('foo/barp1'), false);
      expect(GlobPattern(pattern).matches('foo/bar/ap1'), false);
      expect(GlobPattern(pattern).matches('ap1'), false);

      expect(GlobPattern(pattern).matches('/foo/barp'), false);
      expect(GlobPattern(pattern).matches('/foo/bar/ap'), false);
      expect(GlobPattern(pattern).matches('/ap'), false);

      expect(GlobPattern(pattern).matches('/foo/barp1'), false);
      expect(GlobPattern(pattern).matches('/foo/bar/ap1'), false);
      expect(GlobPattern(pattern).matches('/ap1'), false);

      expect(GlobPattern(pattern).matches('foo/pbar'), true);
      expect(GlobPattern(pattern).matches('/foo/pbar'), true);
      expect(GlobPattern(pattern).matches('foo/bar/pa'), true);
      expect(GlobPattern(pattern).matches('/p'), true);
    });

    test('caseInsensitiveMatch', () {
      assertNoGlobMatch('PATH/FOO.js', 'path/foo.js');
      assertGlobMatch('PATH/FOO.js', 'path/foo.js', ignoreCase: true);
      // T1
      assertNoGlobMatch('**/*.JS', 'bar/foo.js');
      assertGlobMatch('**/*.JS', 'bar/foo.js', ignoreCase: true);
      // T2
      assertNoGlobMatch('**/package', 'bar/Package');
      assertGlobMatch('**/package', 'bar/Package', ignoreCase: true);
      // T3
      assertNoGlobMatch('{**/*.JS,**/*.TS}', 'bar/foo.ts');
      assertNoGlobMatch('{**/*.JS,**/*.TS}', 'bar/foo.js');
      assertGlobMatch('{**/*.JS,**/*.TS}', 'bar/foo.ts', ignoreCase: true);
      assertGlobMatch('{**/*.JS,**/*.TS}', 'bar/foo.js', ignoreCase: true);
      assertNoGlobMatch('{**/BAR,**/BAZ}', 'bar');
      assertGlobMatch('{**/BAR,**/BAZ}', 'bar', ignoreCase: true);
      // T4
      assertNoGlobMatch('**/FOO/Bar', 'bar/foo/bar');
      assertGlobMatch('**/FOO/Bar', 'bar/foo/bar', ignoreCase: true);
      // T5
      assertNoGlobMatch('FOO/Bar', 'foo/bar');
      assertGlobMatch('FOO/Bar', 'foo/bar', ignoreCase: true);
      // Other
      assertNoGlobMatch(
        'some/*/Random/*/Path.FILE',
        'some/very/random/unusual/path.file',
      );
      assertGlobMatch(
        'some/*/Random/*/Path.FILE',
        'some/very/random/unusual/path.file',
        ignoreCase: true,
      );
    });
    test('falsy expression/pattern', () {
      // The type does not allow null, which upstream tests too.
      expect(GlobPattern('').matches('foo'), isFalse);
    });

    test('falsy path', () {
      // The type does not allow null, which upstream tests too.
      expect(GlobPattern('foo').matches(''), isFalse);
      expect(GlobPattern('**/*.j?').matches(''), isFalse);
      expect(GlobPattern('**/*.foo').matches(''), isFalse);
      expect(GlobPattern('**/foo').matches(''), isFalse);
      expect(GlobPattern('{**/baz,**/foo}').matches(''), isFalse);
      expect(GlobPattern('{**/*.baz,**/*.foo}').matches(''), isFalse);
    });

    // Without the parameter `basename`, which no file in scope passes. The
    // expressions of this test are out of scope too.
    test('expression/pattern basename', () {
      expect(GlobPattern('**/foo').matches('bar/baz'), isFalse);
      expect(GlobPattern('**/foo').matches('bar/foo'), isTrue);

      expect(GlobPattern('{**/baz,**/foo}').matches('baz/bar'), isFalse);
      expect(GlobPattern('{**/baz,**/foo}').matches('baz/foo'), isTrue);
    });

    // Without the parameter `basename` and the option `trimForExclusions`,
    // which no file in scope passes.
    test('trailing slash', () {
      // Testing existing (more or less intuitive) behavior
      expect(GlobPattern('**/foo/').matches('bar/baz'), isFalse);
      expect(GlobPattern('**/foo/').matches('bar/foo'), isTrue);
      expect(GlobPattern('**/*.foo/').matches('bar/file.baz'), isFalse);
      expect(GlobPattern('**/*.foo/').matches('bar/file.foo'), isTrue);
      expect(GlobPattern('{**/foo/,**/abc/}').matches('bar/baz'), isFalse);
      expect(GlobPattern('{**/foo/,**/abc/}').matches('bar/foo'), isTrue);
      expect(GlobPattern('{**/foo/,**/abc/}').matches('bar/abc'), isTrue);
    });

    // Without the option `trimForExclusions`, see above.
    test('expression/pattern path', () {
      onEachSystem(() {
        void check(String pattern, String path, bool result) =>
            expect(GlobPattern(pattern).matches(nativeSep(path)), result);

        check('**/foo/bar', 'foo/baz', false);
        check('**/foo/bar', 'foo/bar', true);
        check('**/foo/bar', 'bar/foo/bar', true);
        check('**/foo/bar/**', 'bar/foo/bar', true);
        check('**/foo/bar/**', 'bar/foo/bar/baz', true);

        check('foo/bar', 'foo/baz', false);
        check('foo/bar', 'foo/bar', true);
        check('foo/bar/baz', 'foo/bar/baz', true); // #15424
        check('foo/bar', 'bar/foo/bar', false);
        check('foo/bar/**', 'foo/bar/baz', true);
      });
    });

    test('relative pattern - glob star', () {
      onEachSystem(() {
        if (isWindows) {
          final p = GlobPattern('**/*.cs', base: r'C:\DNXConsoleApp\foo');
          assertGlobMatch(p, r'C:\DNXConsoleApp\foo\Program.cs');
          assertGlobMatch(p, r'C:\DNXConsoleApp\foo\bar\Program.cs');
          assertNoGlobMatch(p, r'C:\DNXConsoleApp\foo\Program.ts');
          assertNoGlobMatch(p, r'C:\DNXConsoleApp\Program.cs');
          assertNoGlobMatch(p, r'C:\other\DNXConsoleApp\foo\Program.ts');
        } else {
          final p = GlobPattern('**/*.cs', base: '/DNXConsoleApp/foo');
          assertGlobMatch(p, '/DNXConsoleApp/foo/Program.cs');
          assertGlobMatch(p, '/DNXConsoleApp/foo/bar/Program.cs');
          assertNoGlobMatch(p, '/DNXConsoleApp/foo/Program.ts');
          assertNoGlobMatch(p, '/DNXConsoleApp/Program.cs');
          assertNoGlobMatch(p, '/other/DNXConsoleApp/foo/Program.ts');
        }
      });
    });

    test('relative pattern - single star', () {
      onEachSystem(() {
        if (isWindows) {
          final p = GlobPattern('*.cs', base: r'C:\DNXConsoleApp\foo');
          assertGlobMatch(p, r'C:\DNXConsoleApp\foo\Program.cs');
          assertNoGlobMatch(p, r'C:\DNXConsoleApp\foo\bar\Program.cs');
          assertNoGlobMatch(p, r'C:\DNXConsoleApp\foo\Program.ts');
          assertNoGlobMatch(p, r'C:\DNXConsoleApp\Program.cs');
          assertNoGlobMatch(p, r'C:\other\DNXConsoleApp\foo\Program.ts');
        } else {
          final p = GlobPattern('*.cs', base: '/DNXConsoleApp/foo');
          assertGlobMatch(p, '/DNXConsoleApp/foo/Program.cs');
          assertNoGlobMatch(p, '/DNXConsoleApp/foo/bar/Program.cs');
          assertNoGlobMatch(p, '/DNXConsoleApp/foo/Program.ts');
          assertNoGlobMatch(p, '/DNXConsoleApp/Program.cs');
          assertNoGlobMatch(p, '/other/DNXConsoleApp/foo/Program.ts');
        }
      });
    });

    test('relative pattern - single star with path', () {
      onEachSystem(() {
        if (isWindows) {
          final p = GlobPattern(
            'something/*.cs',
            base: r'C:\DNXConsoleApp\foo',
          );
          assertGlobMatch(p, r'C:\DNXConsoleApp\foo\something\Program.cs');
          assertNoGlobMatch(p, r'C:\DNXConsoleApp\foo\Program.cs');
        } else {
          final p = GlobPattern('something/*.cs', base: '/DNXConsoleApp/foo');
          assertGlobMatch(p, '/DNXConsoleApp/foo/something/Program.cs');
          assertNoGlobMatch(p, '/DNXConsoleApp/foo/Program.cs');
        }
      });
    });

    test('relative pattern - single star alone', () {
      onEachSystem(() {
        if (isWindows) {
          final p = GlobPattern(
            '*',
            base: r'C:\DNXConsoleApp\foo\something\Program.cs',
          );
          assertGlobMatch(p, r'C:\DNXConsoleApp\foo\something\Program.cs');
          assertNoGlobMatch(p, r'C:\DNXConsoleApp\foo\Program.cs');
        } else {
          final p = GlobPattern(
            '*',
            base: '/DNXConsoleApp/foo/something/Program.cs',
          );
          assertGlobMatch(p, '/DNXConsoleApp/foo/something/Program.cs');
          assertNoGlobMatch(p, '/DNXConsoleApp/foo/Program.cs');
        }
      });
    });

    test('relative pattern - ignores case on macOS/Windows', () {
      onEachSystem(() {
        const path = '/DNXConsoleApp/foo/something/Program.cs';
        switch (operatingSystem) {
          case .windows:
            final p = GlobPattern(
              'something/*.cs',
              base: r'C:\DNXConsoleApp\foo',
            );
            assertGlobMatch(
              p,
              r'C:\DNXConsoleApp\foo\something\Program.cs'.toLowerCase(),
            );
          case .macintosh:
            final p = GlobPattern('something/*.cs', base: '/DNXConsoleApp/foo');
            assertGlobMatch(p, path.toLowerCase());
          case .linux:
            final p = GlobPattern('something/*.cs', base: '/DNXConsoleApp/foo');
            assertNoGlobMatch(p, path.toLowerCase());
        }
      });
    });

    test('relative pattern - trailing slash / backslash (#162498)', () {
      onEachSystem(() {
        if (isWindows) {
          var p = GlobPattern('foo.cs', base: r'C:\');
          assertGlobMatch(p, r'C:\foo.cs');

          p = GlobPattern('foo.cs', base: r'C:\bar\');
          assertGlobMatch(p, r'C:\bar\foo.cs');
        } else {
          var p = GlobPattern('foo.cs', base: '/');
          assertGlobMatch(p, '/foo.cs');

          p = GlobPattern('foo.cs', base: '/bar/');
          assertGlobMatch(p, '/bar/foo.cs');
        }
      });
    });

    test('relative pattern - #57475', () {
      onEachSystem(() {
        if (isWindows) {
          final p = GlobPattern(
            'styles/style.css',
            base: r'C:\DNXConsoleApp\foo',
          );
          assertGlobMatch(p, r'C:\DNXConsoleApp\foo\styles\style.css');
          assertNoGlobMatch(p, r'C:\DNXConsoleApp\foo\Program.cs');
        } else {
          final p = GlobPattern('styles/style.css', base: '/DNXConsoleApp/foo');
          assertGlobMatch(p, '/DNXConsoleApp/foo/styles/style.css');
          assertNoGlobMatch(p, '/DNXConsoleApp/foo/Program.cs');
        }
      });
    });

    test('URI match', () {
      const p = 'scheme:/**/*.md';
      assertGlobMatch(
        p,
        ResourceUri.file('super/duper/long/some/file.md')
            .copyWith(scheme: 'scheme')
            .toString(),
      );
    });

    test('literal patterns without glob metacharacters', () {
      bool match(String pattern, String path, {bool? ignoreCase}) =>
          GlobPattern(pattern).matches(path, ignoreCase: ignoreCase);
      final longLiteral = '/users/userx/${'segment/' * 5000}file (1).go';
      expect(
        {
          'absPosix': match(
            '/users/userx/my app (1)/file.go',
            '/users/userx/my app (1)/file.go',
          ),
          'absBackslash': match(
            '/users/userx/my app (1)/file.go',
            r'\users\userx\my app (1)\file.go',
          ),
          'absMismatch': match(
            '/users/userx/my app (1)/file.go',
            '/users/userx/my app (1)/other.go',
          ),
          'trailingSlash': match('/users/userx/dir/', '/users/userx/dir'),
          'doubleTrailingSlash': match('a//', r'a\'),
          'rootSlashEmpty': match('/', ''),
          'rootSlashSelf': match('/', '/'),
          'backslashLiteral': match(r'a\b', r'a\b'),
          'backslashNoSlash': match(r'a\b', 'a/b'),
          'ignoreCaseAscii': match(
            '/Users/UserX/File (1).GO',
            '/users/userx/file (1).go',
            ignoreCase: true,
          ),
          'caseSensitiveAscii': match(
            '/Users/UserX/File (1).GO',
            '/users/userx/file (1).go',
            ignoreCase: false,
          ),
          'ignoreCaseUnicode': match(
            '/Users/CAFÉ/File.go',
            r'\users\café\file.go',
            ignoreCase: true,
          ),
          'ignoreCaseSigma': match(
            '/Σ/file.go',
            '/ς/file.go',
            ignoreCase: true,
          ),
          'ignoreCaseSigmaBackslash': match(
            '/Σ/file.go',
            r'\ς\file.go',
            ignoreCase: true,
          ),
          'ignoreCaseKelvin': match(
            '/\u212A/file.go',
            '/k/file.go',
            ignoreCase: true,
          ),
          'ignoreCaseLongS': match(
            '/\u017F/file.go',
            '/s/file.go',
            ignoreCase: true,
          ),
          'noSepIgnoreCaseAscii': match(
            'file (1).GO',
            'FILE (1).go',
            ignoreCase: true,
          ),
          'noSepIgnoreCaseSigma': match('Σ.go', 'ς.go', ignoreCase: true),
          'noSepIgnoreCaseKelvin': match('\u212A.go', 'k.go', ignoreCase: true),
          'noSepIgnoreCaseLongS': match('\u017F.go', 's.go', ignoreCase: true),
          'noSepCaseSensitiveSigma': match('Σ.go', 'ς.go', ignoreCase: false),
          'longLiteralSelf': match(longLiteral, longLiteral),
          'longLiteralOther': match(longLiteral, '/users/userx/some/file.go'),
        },
        {
          'absPosix': true,
          'absBackslash': true,
          'absMismatch': false,
          'trailingSlash': true,
          'doubleTrailingSlash': true,
          'rootSlashEmpty': true,
          'rootSlashSelf': false,
          'backslashLiteral': true,
          'backslashNoSlash': false,
          'ignoreCaseAscii': true,
          'caseSensitiveAscii': false,
          'ignoreCaseUnicode': true,
          'ignoreCaseSigma': true,
          'ignoreCaseSigmaBackslash': true,
          'ignoreCaseKelvin': false,
          'ignoreCaseLongS': false,
          'noSepIgnoreCaseAscii': true,
          'noSepIgnoreCaseSigma': true,
          'noSepIgnoreCaseKelvin': false,
          'noSepIgnoreCaseLongS': false,
          'noSepCaseSensitiveSigma': false,
          'longLiteralSelf': true,
          'longLiteralOther': false,
        },
      );

      // Upstream makes sure that its cache does not mix up two patterns.
      match('/k/cache-probe.go', '', ignoreCase: true);
      match('[µ-π]', '', ignoreCase: true);
      expect(
        {
          'kelvinAfterCachedK': match(
            '/\u212A/cache-probe.go',
            '/k/cache-probe.go',
            ignoreCase: true,
          ),
          'kelvinSelf': match(
            '/\u212A/cache-probe.go',
            '/\u212A/cache-probe.go',
            ignoreCase: true,
          ),
          'microRangeMatchesMultiply': match('[µ-π]', '×', ignoreCase: true),
          'muRangeRejectsMultiplyAfterMicro': match(
            '[Μ-Π]',
            '×',
            ignoreCase: true,
          ),
        },
        {
          'kelvinAfterCachedK': false,
          'kelvinSelf': true,
          'microRangeMatchesMultiply': true,
          'muRangeRejectsMultiplyAfterMicro': false,
        },
      );
    });

    test(
      'literal brace groups match large path lists without regex limits',
      () {
        bool match(String pattern, String path, {bool? ignoreCase}) =>
            GlobPattern(pattern).matches(path, ignoreCase: ignoreCase);
        final manyPaths = [
          for (var i = 0; i < 200; i++)
            'src/vs/workbench/contrib/chat/browser/tools/usagesFile$i.ts',
        ];
        final largeBracePattern = '{${manyPaths.join(',')}}';
        // Upstream has it in an expression, which is out of scope.
        final parsedLarge = GlobPattern(largeBracePattern).matches;

        expect(
          {
            'exceedsRegexCap': largeBracePattern.length > 8192,
            'firstMatch': parsedLarge(manyPaths.first),
            'lastMatch': parsedLarge(manyPaths.last),
            'backslashMatch': parsedLarge(manyPaths[42].replaceAll('/', r'\')),
            'miss': parsedLarge(
              'src/vs/workbench/contrib/chat/browser/tools/other.ts',
            ),
            'emptyBraceMatchesEmpty': match('{}', ''),
            'emptyBraceMissesChar': match('{}', 'a'),
            'trailingCommaDropsEmpty': match('{a,}', ''),
            'leadingCommaMatchesEmpty': match('{,a}', ''),
            'trailingSlashNormalized': match('{a/b/,c/d}', r'a\b'),
            'backslashExact': match(r'{a\b,c/d}', r'a\b'),
            'backslashNoSlash': match(r'{a\b,c/d}', 'a/b'),
            'ignoreCaseSigma': match(
              '{Σ/file.go,\u212A/file.go}',
              r'ς\file.go',
              ignoreCase: true,
            ),
            'ignoreCaseKelvin': match(
              '{Σ/file.go,\u212A/file.go}',
              'k/file.go',
              ignoreCase: true,
            ),
            'ignoreCaseBackslashSigma': match(
              '{Σ\\file.go,\u212A/file.go}',
              r'ς\file.go',
              ignoreCase: true,
            ),
            'ignoreCaseBackslashNoSlash': match(
              '{Σ\\file.go,\u212A/file.go}',
              'ς/file.go',
              ignoreCase: true,
            ),
            'asciiIgnoreCaseDifferentCase': match(
              '{src/App.ts,src/Index.ts}',
              r'SRC\app.ts',
              ignoreCase: true,
            ),
            'asciiIgnoreCaseRejectsLongS': match(
              '{s/file.go,i/file.go,k/file.go}',
              '\u017F/file.go',
              ignoreCase: true,
            ),
            'asciiIgnoreCaseRejectsDotlessI': match(
              '{s/file.go,i/file.go,k/file.go}',
              '\u0131/file.go',
              ignoreCase: true,
            ),
            'asciiIgnoreCaseRejectsKelvin': match(
              '{s/file.go,i/file.go,k/file.go}',
              '\u212A/file.go',
              ignoreCase: true,
            ),
            'asciiBackslashIgnoreCaseRejectsLongS': match(
              r'{s\file.go,i/file.go}',
              '\u017F\\file.go',
              ignoreCase: true,
            ),
            'asciiBackslashIgnoreCaseMatchesUpper': match(
              r'{s\file.go,i/file.go}',
              r'S\FILE.GO',
              ignoreCase: true,
            ),
          },
          {
            'exceedsRegexCap': true,
            'firstMatch': true,
            'lastMatch': true,
            'backslashMatch': true,
            'miss': false,
            'emptyBraceMatchesEmpty': true,
            'emptyBraceMissesChar': false,
            'trailingCommaDropsEmpty': false,
            'leadingCommaMatchesEmpty': true,
            'trailingSlashNormalized': true,
            'backslashExact': true,
            'backslashNoSlash': false,
            'ignoreCaseSigma': true,
            'ignoreCaseKelvin': false,
            'ignoreCaseBackslashSigma': true,
            'ignoreCaseBackslashNoSlash': false,
            'asciiIgnoreCaseDifferentCase': true,
            'asciiIgnoreCaseRejectsLongS': false,
            'asciiIgnoreCaseRejectsDotlessI': false,
            'asciiIgnoreCaseRejectsKelvin': false,
            'asciiBackslashIgnoreCaseRejectsLongS': false,
            'asciiBackslashIgnoreCaseMatchesUpper': true,
          },
        );
      },
    );

    // Without the exclude exceptions, which are out of scope, and
    // `isEmptyPattern`, which no file in scope calls.
    test('oversized wildcard patterns fail safe without throwing', () {
      // Pattern exceeds the limit directly
      final longWildcard = '${'a/' * 5000}*.go';
      final parsedLong = GlobPattern(longWildcard);

      // Pattern is under the limit (~3.6 KB) but expands past it (~11 KB)
      // because each '/' becomes '[/\\]'
      final expandedWildcard = '${'a/' * 1800}*.go';
      final parsedExpanded = GlobPattern(expandedWildcard);

      // Wildcard brace expansion under the limit (5,891 chars) pushing
      // compiled regex over limit (>8,192 chars)
      final longWildcardBraces =
          '{${[for (var i = 0; i < 500; i++) 'pkg$i/*.go'].join(',')}}';
      final parsedBraces = GlobPattern(longWildcardBraces);

      // Relative pattern with oversized wildcard
      final parsedRelative = GlobPattern(longWildcard, base: '/workspace');

      // Upstream has this one in an expression.
      final paddedKey = '${' ' * 9000}src/*.js';

      // Valid wildcard pattern well within limit still works
      final validWildcard = '${'a/' * 20}*.go';

      expect(
        {
          'longMatches': parsedLong.matches('${'a/' * 5000}main.go'),
          'expandedMatches': parsedExpanded.matches('${'a/' * 1800}main.go'),
          'bracesInputUnderLimit': longWildcardBraces.length <= 8192,
          'bracesMatches': parsedBraces.matches('pkg0/main.go'),
          'relativeMatches': parsedRelative.matches(
            '/workspace/${'a/' * 5000}main.go',
          ),
          'paddedExpressionMatches': GlobPattern(paddedKey)
              .matches('src/app.js'),
          'validMatches': GlobPattern(validWildcard)
              .matches('${'a/' * 20}main.go'),
        },
        {
          'longMatches': false,
          'expandedMatches': false,
          'bracesInputUnderLimit': true,
          'bracesMatches': false,
          'relativeMatches': false,
          'paddedExpressionMatches': true,
          'validMatches': true,
        },
      );
    });

    test('consecutive stars in a segment collapse without backtracking', () {
      bool match(String pattern, String path) =>
          GlobPattern(pattern).matches(path);
      final manyStars = 'a${'*' * 25}z';
      expect(
        {
          'matchesExact': match(manyStars, 'az'),
          'matchesMiddle': match(manyStars, 'a_middle_z'),
          'doesNotCrossSlash': match(manyStars, 'a/z'),
          'mismatchFast': match(manyStars, 'a' * 40),
          'starQuestion': match('a*?b', 'ab'),
          'starQuestionMatch': match('a*?b', 'axb'),
          'starBracketsStar': match('a*[*]*', 'a1*2'),
          'starBracketsNoStar': match('a*[*]*', 'a12'),
        },
        {
          'matchesExact': true,
          'matchesMiddle': true,
          'doesNotCrossSlash': false,
          'mismatchFast': false,
          'starQuestion': false,
          'starQuestionMatch': true,
          'starBracketsStar': true,
          'starBracketsNoStar': false,
        },
      );
    });
  });
}
