// Upstream: src/vs/base/test/common/path.test.ts
import 'package:donaco/src/base/common/path.dart';
import 'package:donaco/src/base/common/platform.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('Paths (Node Implementation)', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('join', () {
      const joinTests = <(List<String>, String)>[
        // arguments, result
        (['.', 'x/b', '..', '/b/c.js'], 'x/b/c.js'),
        ([], '.'),
        (['/.', 'x/b', '..', '/b/c.js'], '/x/b/c.js'),
        (['/foo', '../../../bar'], '/bar'),
        (['foo', '../../../bar'], '../../bar'),
        (['foo/', '../../../bar'], '../../bar'),
        (['foo/x', '../../../bar'], '../bar'),
        (['foo/x', './bar'], 'foo/x/bar'),
        (['foo/x/', './bar'], 'foo/x/bar'),
        (['foo/x/', '.', 'bar'], 'foo/x/bar'),
        (['./'], './'),
        (['.', './'], './'),
        (['.', '.', '.'], '.'),
        (['.', './', '.'], '.'),
        (['.', '/./', '.'], '.'),
        (['.', '/////./', '.'], '.'),
        (['.'], '.'),
        (['', '.'], '.'),
        (['', 'foo'], 'foo'),
        (['foo', '/bar'], 'foo/bar'),
        (['', '/foo'], '/foo'),
        (['', '', '/foo'], '/foo'),
        (['', '', 'foo'], 'foo'),
        (['foo', ''], 'foo'),
        (['foo/', ''], 'foo/'),
        (['foo', '', '/bar'], 'foo/bar'),
        (['./', '..', '/foo'], '../foo'),
        (['./', '..', '..', '/foo'], '../../foo'),
        (['.', '..', '..', '/foo'], '../../foo'),
        (['', '..', '..', '/foo'], '../../foo'),
        (['/'], '/'),
        (['/', '.'], '/'),
        (['/', '..'], '/'),
        (['/', '..', '..'], '/'),
        ([''], '.'),
        (['', ''], '.'),
        ([' /foo'], ' /foo'),
        ([' ', 'foo'], ' /foo'),
        ([' ', '.'], ' '),
        ([' ', '/'], ' /'),
        ([' ', ''], ' '),
        (['/', 'foo'], '/foo'),
        (['/', '/foo'], '/foo'),
        (['/', '//foo'], '/foo'),
        (['/', '', '/foo'], '/foo'),
        (['', '/', 'foo'], '/foo'),
        (['', '/', '/foo'], '/foo'),
      ];
      // Windows-specific join tests
      const win32JoinTests = <(List<String>, String)>[
        // arguments                     result
        // UNC path expected
        (['//foo/bar'], '\\\\foo\\bar\\'),
        (['\\/foo/bar'], '\\\\foo\\bar\\'),
        (['\\\\foo/bar'], '\\\\foo\\bar\\'),
        // UNC path expected - server and share separate
        (['//foo', 'bar'], '\\\\foo\\bar\\'),
        (['//foo/', 'bar'], '\\\\foo\\bar\\'),
        (['//foo', '/bar'], '\\\\foo\\bar\\'),
        // UNC path expected - questionable
        (['//foo', '', 'bar'], '\\\\foo\\bar\\'),
        (['//foo/', '', 'bar'], '\\\\foo\\bar\\'),
        (['//foo/', '', '/bar'], '\\\\foo\\bar\\'),
        // UNC path expected - even more questionable
        (['', '//foo', 'bar'], '\\\\foo\\bar\\'),
        (['', '//foo/', 'bar'], '\\\\foo\\bar\\'),
        (['', '//foo/', '/bar'], '\\\\foo\\bar\\'),
        // No UNC path expected (no double slash in first component)
        (['\\', 'foo/bar'], '\\foo\\bar'),
        (['\\', '/foo/bar'], '\\foo\\bar'),
        (['', '/', '/foo/bar'], '\\foo\\bar'),
        // No UNC path expected (no non-slashes in first component -
        // questionable)
        (['//', 'foo/bar'], '\\foo\\bar'),
        (['//', '/foo/bar'], '\\foo\\bar'),
        (['\\\\', '/', '/foo/bar'], '\\foo\\bar'),
        (['//'], '\\'),
        // No UNC path expected (share name missing - questionable).
        (['//foo'], '\\foo'),
        (['//foo/'], '\\foo\\'),
        (['//foo', '/'], '\\foo\\'),
        (['//foo', '', '/'], '\\foo\\'),
        // No UNC path expected (too many leading slashes - questionable)
        (['///foo/bar'], '\\foo\\bar'),
        (['////foo', 'bar'], '\\foo\\bar'),
        (['\\\\\\/foo/bar'], '\\foo\\bar'),
        // Drive-relative vs drive-absolute paths. This merely describes the
        // status quo, rather than being obviously right
        (['c:'], 'c:.'),
        (['c:.'], 'c:.'),
        (['c:', ''], 'c:.'),
        (['', 'c:'], 'c:.'),
        (['c:.', '/'], 'c:.\\'),
        (['c:.', 'file'], 'c:file'),
        (['c:', '/'], 'c:\\'),
        (['c:', 'file'], 'c:\\file'),
      ];
      for (final (arguments, expected) in joinTests) {
        expect(PathStyle.posix.join(arguments), expected, reason: '$arguments');
        expect(
          PathStyle.win32.join(arguments).replaceAll(r'\', '/'),
          expected,
          reason: '$arguments',
        );
      }
      for (final (arguments, expected) in win32JoinTests) {
        expect(PathStyle.win32.join(arguments), expected, reason: '$arguments');
      }
    });

    test('normalize', () {
      expect(
        PathStyle.win32.normalize('./fixtures///b/../b/c.js'),
        'fixtures\\b\\c.js',
      );
      expect(PathStyle.win32.normalize('/foo/../../../bar'), '\\bar');
      expect(PathStyle.win32.normalize('a//b//../b'), 'a\\b');
      expect(PathStyle.win32.normalize('a//b//./c'), 'a\\b\\c');
      expect(PathStyle.win32.normalize('a//b//.'), 'a\\b');
      expect(
        PathStyle.win32.normalize('//server/share/dir/file.ext'),
        '\\\\server\\share\\dir\\file.ext',
      );
      expect(PathStyle.win32.normalize('/a/b/c/../../../x/y/z'), '\\x\\y\\z');
      expect(PathStyle.win32.normalize('C:'), 'C:.');
      expect(PathStyle.win32.normalize('C:..\\abc'), 'C:..\\abc');
      expect(
        PathStyle.win32.normalize('C:..\\..\\abc\\..\\def'),
        'C:..\\..\\def',
      );
      expect(PathStyle.win32.normalize('C:\\.'), 'C:\\');
      expect(PathStyle.win32.normalize('file:stream'), 'file:stream');
      expect(PathStyle.win32.normalize('bar\\foo..\\..\\'), 'bar\\');
      expect(PathStyle.win32.normalize('bar\\foo..\\..'), 'bar');
      expect(PathStyle.win32.normalize('bar\\foo..\\..\\baz'), 'bar\\baz');
      expect(PathStyle.win32.normalize('bar\\foo..\\'), 'bar\\foo..\\');
      expect(PathStyle.win32.normalize('bar\\foo..'), 'bar\\foo..');
      expect(
        PathStyle.win32.normalize('..\\foo..\\..\\..\\bar'),
        '..\\..\\bar',
      );
      expect(
        PathStyle.win32.normalize('..\\...\\..\\.\\...\\..\\..\\bar'),
        '..\\..\\bar',
      );
      expect(
        PathStyle.win32.normalize('../../../foo/../../../bar'),
        '..\\..\\..\\..\\..\\bar',
      );
      expect(
        PathStyle.win32.normalize('../../../foo/../../../bar/../../'),
        '..\\..\\..\\..\\..\\..\\',
      );
      expect(
        PathStyle.win32.normalize('../foobar/barfoo/foo/../../../bar/../../'),
        '..\\..\\',
      );
      expect(
        PathStyle.win32.normalize('../.../../foobar/../../../bar/../../baz'),
        '..\\..\\..\\..\\baz',
      );
      expect(PathStyle.win32.normalize('foo/bar\\baz'), 'foo\\bar\\baz');

      expect(
        PathStyle.posix.normalize('./fixtures///b/../b/c.js'),
        'fixtures/b/c.js',
      );
      expect(PathStyle.posix.normalize('/foo/../../../bar'), '/bar');
      expect(PathStyle.posix.normalize('a//b//../b'), 'a/b');
      expect(PathStyle.posix.normalize('a//b//./c'), 'a/b/c');
      expect(PathStyle.posix.normalize('a//b//.'), 'a/b');
      expect(PathStyle.posix.normalize('/a/b/c/../../../x/y/z'), '/x/y/z');
      expect(PathStyle.posix.normalize('///..//./foo/.//bar'), '/foo/bar');
      expect(PathStyle.posix.normalize('bar/foo../../'), 'bar/');
      expect(PathStyle.posix.normalize('bar/foo../..'), 'bar');
      expect(PathStyle.posix.normalize('bar/foo../../baz'), 'bar/baz');
      expect(PathStyle.posix.normalize('bar/foo../'), 'bar/foo../');
      expect(PathStyle.posix.normalize('bar/foo..'), 'bar/foo..');
      expect(PathStyle.posix.normalize('../foo../../../bar'), '../../bar');
      expect(
        PathStyle.posix.normalize('../.../.././.../../../bar'),
        '../../bar',
      );
      expect(
        PathStyle.posix.normalize('../../../foo/../../../bar'),
        '../../../../../bar',
      );
      expect(
        PathStyle.posix.normalize('../../../foo/../../../bar/../../'),
        '../../../../../../',
      );
      expect(
        PathStyle.posix.normalize('../foobar/barfoo/foo/../../../bar/../../'),
        '../../',
      );
      expect(
        PathStyle.posix.normalize('../.../../foobar/../../../bar/../../baz'),
        '../../../../baz',
      );
      expect(PathStyle.posix.normalize('foo/bar\\baz'), 'foo/bar\\baz');
    });
  });

  // The tests below are our own.

  test('platform is the style of the system', () {
    addTearDown(() => operatingSystem = .linux);
    expect(PathStyle.platform, PathStyle.posix);
    operatingSystem = .windows;
    expect(PathStyle.platform, PathStyle.win32);
  });

  test('every letter can be a drive', () {
    for (final letter in ['A', 'M', 'Z', 'a', 'm', 'z']) {
      expect(PathStyle.win32.normalize('$letter:/x/../..'), '$letter:\\');
    }
    for (final other in ['@', '[', '`', '{']) {
      expect(PathStyle.win32.normalize('$other:/x/../..'), r'.\.');
    }
  });

  test('normalizes what is short or empty', () {
    for (final (path, posix, win32) in [
      ('', '.', '.'),
      ('/', '/', r'\'),
      (r'\', r'\', r'\'),
      ('a', 'a', 'a'),
      ('a/..', '.', '.'),
      ('a/../', './', r'.\'),
      ('/..', '/', r'\'),
      ('C:', 'C:', 'C:.'),
      ('1:', '1:', r'.\1:'),
      ('c:/', 'c:/', r'c:\'),
      ('//a/b/c', '/a/b/c', r'\\a\b\c'),
      ('./c:/a', 'c:/a', r'.\c:\a'),
      ('a/../b:c', 'b:c', r'.\b:c'),
      ('ab:cd/e:/f', 'ab:cd/e:/f', r'.\ab:cd\e:\f'),
    ]) {
      expect(PathStyle.posix.normalize(path), posix, reason: path);
      expect(PathStyle.win32.normalize(path), win32, reason: path);
    }
  });
}
