import 'package:test/test.dart';

import 'find.dart';

// What is expected here is what the wasm of `vscode-oniguruma` does.
void main() {
  test('expressions that begin with any number of characters', () {
    expectMatches(const [
      ('.*b', 'ab\ncb', [(0, 2)]),
      ('.*x', 'ab\nxc', [(3, 4)]),
      ('.*x', 'ab', null),
      ('(?<=a).*', 'ba', null),
      ('(?<=a).*', 'bab', null),
      ('(?<=a).*', 'b\na', null),
      ('(?!a).*b', 'abb', null),
      ('(?!a).*b', 'a\nb', [(2, 3)]),
      ('(?:.*)b', 'ab', [(0, 2)]),
      ('.*?b', 'ab', [(0, 2)]),
      ('.+b', 'ab', [(0, 2)]),
      ('(?:.*|x)b', 'ab', [(0, 2)]),
      ('(?:.*|.*)b', 'ab', [(0, 2)]),
      ('(.*)b', 'ab', [(0, 2), (0, 1)]),
      (r'(?!a)(.*)b\1', 'aba', [(1, 2), (1, 1)]),
      ('(?!a)(.*)b', 'ab', null),
      ('(?!a)(.*)b', 'a\nb', [(2, 3), (2, 2)]),
      (r'(?!a)\N*b', 'abb', null),
      (r'(?!a)[^\n]*b', 'abb', [(1, 3)]),
      ('(?!a)(?>.*)b', 'abb', null),
      ('(?!a)(?:.*){2}b', 'abb', null),
      ('(?!a)(?:.*){0}b', 'abb', [(1, 2)]),
      ('(?!a)(?:.*x)?b', 'abb', [(1, 2)]),
      (r'(?!a)\g<1>b(.*){0}', 'abb', null),
      ('(?!a)(?~|x).*', 'ab', [(1, 2)]),
      ('(?!a)a?.*b', 'abb', [(1, 3)]),
      ('^.*b', 'ab\ncb', [(0, 2)]),
      ('(?!a).*', 'a\n', [(2, 2)]),
      ('(?!a).*', 'a', null),
      ('(?!a).*', 'a\nb', [(2, 3)]),
    ]);
    expect(find('.*b', 'ab\ncb', start: 1), [(1, 2)], reason: '.*b');
    expect(find('.*b', 'aab', start: 1), [(1, 3)], reason: '.*b');
    expect(find('(?<=a).*', 'ab', start: 1), [(1, 2)], reason: '(?<=a).*');
    expect(find('(?:.*)b', 'acb\nb', start: 1), [(1, 3)], reason: '(?:.*)b');
    expect(find('.*?b', 'b\nab', start: 1), [(2, 4)], reason: '.*?b');
    expect(find('(?:.*|.*)b', 'ab\ncb', start: 2), [
      (3, 5),
    ], reason: '(?:.*|.*)b');
  });
}
