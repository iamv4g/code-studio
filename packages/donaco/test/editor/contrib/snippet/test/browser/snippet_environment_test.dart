import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

/// How the files and folders are written that a snippet names.
void main() {
  void useWindows() {
    final before = operatingSystem;
    operatingSystem = .windows;
    addTearDown(() => operatingSystem = before);
  }

  SnippetWorkspace folder(String uri) => .folder(ResourceUri.parse(uri));
  SnippetWorkspace file(String uri) => .file(ResourceUri.parse(uri));

  String label(
    String uri, {
    SnippetWorkspace? workspace,
    bool isRelative = true,
  }) =>
      _Opened(workspace)
          .labelOf(ResourceUri.parse(uri), isRelative: isRelative);

  test('a file from the folder on that is open', () {
    final foo = folder('file:///foo');
    expect(label('file:///foo/b/a', workspace: foo), 'b/a');
    expect(
      label('file:///foo/b/a', workspace: foo, isRelative: false),
      '/foo/b/a',
    );
    expect(label('file:///foobar/a', workspace: foo), '/foobar/a');
    expect(label('file:///foo/a', workspace: folder('file:///')), 'foo/a');
    expect(label('file:///foo/a'), '/foo/a');
    expect(
      label('file:///foo/b', workspace: file('file:///foo/a.code-workspace')),
      'b',
    );
  });

  test('the name', () {
    expect(folder('file:///foo/bar').name, 'bar');
    expect(folder('file:///foo/a.code-workspace').name, 'a.code-workspace');
    expect(file('file:///foo/a.code-workspace').name, 'a');
    expect(file('file:///foo/b.json').name, 'b.json');
  });

  test('the folder', () {
    expect(folder('file:///foo/bar').folder, '/foo/bar');
    expect(file('file:///foo/bar/a.code-workspace').folder, '/foo/bar');
    expect(file('file:///f/a').folder, '/f');
    expect(file('file:///a').folder, '/');
    expect(file('untitled:f/a').folder, 'f');
  });

  test('on Windows a drive has a capital', () {
    useWindows();
    expect(folder('file:///d:/a').folder, r'D:\a');
    expect(file('file:///d:/a/b').folder, r'D:\a');
    expect(label('file:///c:/a', isRelative: false), r'C:\a');
    expect(label('file:///c:/a/b', workspace: folder('file:///c:/a')), 'b');
    expect(label('file:///ab/c'), r'\ab\c');
    expect(label('untitled:c:'), 'C:');
    expect(label('untitled:'), '');
    expect(label('untitled:a'), 'a');
  });

  test('elsewhere a colon is a part of a name', () {
    expect(label('untitled:a:b'), 'a:b');
  });
}

class _Opened(@override final SnippetWorkspace? workspace)
    extends SnippetEnvironment;
