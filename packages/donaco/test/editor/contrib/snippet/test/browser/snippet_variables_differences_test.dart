import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_parser.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_variables.dart';
import 'package:test/test.dart';

import '../../../../test/common/modes/test_language_configuration_service.dart';
import '../../../../test/common/test_text_model.dart';

void main() {
  /// The text of the variable [name], or null if nobody has one.
  String? valueOf(IVariableResolver resolver, String name) =>
      resolver.resolve(Variable(name));

  void useWindows() {
    final before = operatingSystem;
    operatingSystem = .windows;
    addTearDown(() => operatingSystem = before);
  }

  group('the lines of a selection', () {
    String insert(String snippet, String text, Selection selection) {
      final model = createTextModel(text);
      addTearDown(model.dispose);
      return (SnippetParser().parse(snippet)..resolveVariables(
            SelectionBasedVariableResolver(model, selection, 0),
          ))
          .text;
    }

    const text = '  a {\n  }';
    final selection = const Selection(1, 3, 2, 4);

    test('stand as deep as the line of the variable', () {
      expect(
        insert('b\n  \t\$SELECTION', text, selection),
        'b\n  \ta {\n\t  }',
      );
      expect(insert('b\n\t\$SELECTION', text, selection), 'b\n\ta {\n\t  }');
      expect(insert(r'b $SELECTION', text, selection), 'b a {\n  }');
      expect(insert(r'  $SELECTION', text, selection), '  a {\n    }');
    });

    test('also when it begins inside of an indentation', () {
      // Only what stands before the selection is there already.
      expect(
        insert(
          'b\n      \$SELECTION',
          '      a\n      b',
          const .new(1, 3, 2, 8),
        ),
        'b\n          a\n          b',
      );
    });

    test('also when something else stands before the variable there', () {
      expect(
        insert('b\n    // \$1 \$SELECTION', text, selection),
        'b\n    //  a {\n    }',
      );
      expect(
        insert('b\n  \${1:  }\$2\$SELECTION', text, selection),
        'b\n    a {\n    }',
      );
      expect(
        insert('b\${1|\n    ,c|}x \$SELECTION', text, selection),
        'b\n    x a {\n    }',
      );
    });

    test('of a text over which the user has typed', () {
      final model = createTextModel('  x');
      addTearDown(model.dispose);
      String? value(OvertypedText? overtyped) => valueOf(
        SelectionBasedVariableResolver(
          model,
          const Selection(1, 4, 1, 4),
          3,
          overtyped: (index) => index == 3 ? overtyped : null,
        ),
        'SELECTION',
      );
      expect(value(null), isNull);
      expect(value((text: '', isMultiline: false)), isNull);
      expect(value((text: 'a', isMultiline: false)), 'a');
      expect(value((text: 'a\nb', isMultiline: true)), 'a\nb');
    });
  });

  test('the comments of the language', () {
    final service = TestLanguageConfigurationService();
    addTearDown(service.dispose);
    service.register(
      'a',
      const LanguageConfiguration(
        comments: CommentRule(
          lineComment: LineCommentConfig(comment: '//'),
          blockComment: (open: '/*', close: '*/'),
        ),
      ),
    );
    service.register(
      'b',
      const LanguageConfiguration(
        comments: CommentRule(lineComment: LineCommentConfig(comment: '')),
      ),
    );
    IVariableResolver forLanguage(String id) {
      final model = createTextModel(
        'x',
        languageId: id,
        languageConfigurationService: service,
      );
      addTearDown(model.dispose);
      return CommentBasedVariableResolver(
        model,
        const Selection(1, 1, 1, 1),
        service,
      );
    }

    expect(valueOf(forLanguage('a'), 'LINE_COMMENT'), '//');
    expect(valueOf(forLanguage('a'), 'BLOCK_COMMENT_START'), '/*');
    expect(valueOf(forLanguage('a'), 'BLOCK_COMMENT_END'), '*/');
    expect(valueOf(forLanguage('a'), 'COMMENT'), isNull);
    expect(valueOf(forLanguage('b'), 'LINE_COMMENT'), isNull);
    expect(valueOf(forLanguage('b'), 'BLOCK_COMMENT_START'), isNull);
    expect(valueOf(forLanguage('c'), 'LINE_COMMENT'), isNull);
  });

  test('the time', () {
    final resolver = TimeBasedVariableResolver(
      _System(time: DateTime(2009, 5, 3, 4, 5, 6, 78), zone: 'Asia/Tokyo'),
    );
    expect(valueOf(resolver, 'CURRENT_YEAR'), '2009');
    expect(valueOf(resolver, 'CURRENT_YEAR_SHORT'), '09');
    expect(valueOf(resolver, 'CURRENT_DAY_NAME'), 'Sunday');
    expect(valueOf(resolver, 'CURRENT_DAY_NAME_SHORT'), 'Sun');
    expect(valueOf(resolver, 'CURRENT_MONTH_NAME'), 'May');
    expect(valueOf(resolver, 'CURRENT_MONTH_NAME_SHORT'), 'May');
    expect(valueOf(resolver, 'CURRENT_TIMEZONE_NAME'), 'Asia/Tokyo');
    final early = TimeBasedVariableResolver(
      _System(time: DateTime.fromMillisecondsSinceEpoch(-1)),
    );
    expect(valueOf(early, 'CURRENT_SECONDS_UNIX'), '-1');
    expect(valueOf(early, 'CURRENT_TIMEZONE_NAME'), isNull);
    final monday = TimeBasedVariableResolver(
      _System(time: DateTime(2026, 12, 28)),
    );
    expect(valueOf(monday, 'CURRENT_DAY_NAME'), 'Monday');
    expect(valueOf(monday, 'CURRENT_MONTH_NAME'), 'December');
    expect(valueOf(monday, 'CURRENT_MONTH_NAME_SHORT'), 'Dec');
  });

  test('the distance to UTC', () {
    String? offset(Duration offset) => valueOf(
      TimeBasedVariableResolver(_System(time: _Shifted(offset))),
      'CURRENT_TIMEZONE_OFFSET',
    );
    expect(offset(.zero), '+00:00');
    expect(offset(const Duration(hours: 7)), '+07:00');
    expect(offset(const Duration(hours: 5, minutes: 45)), '+05:45');
    expect(offset(-const Duration(hours: 9, minutes: 30)), '-09:30');
    expect(offset(const Duration(hours: 12)), '+12:00');
  });

  test('random texts', () {
    final resolver = RandomBasedVariableResolver(_System());
    expect(valueOf(resolver, 'RANDOM'), '000007');
    expect(valueOf(resolver, 'RANDOM_HEX'), '00000a');
    final system = RandomBasedVariableResolver(SnippetEnvironment());
    expect(valueOf(system, 'RANDOM'), matches(r'^\d{6}$'));
    expect(valueOf(system, 'RANDOM_HEX'), matches(r'^[\da-f]{6}$'));
    expect(
      valueOf(system, 'UUID'),
      matches(r'^[\da-f]{8}(-[\da-f]{4}){3}-[\da-f]{12}$'),
    );
    expect(valueOf(system, 'UUID'), isNot(valueOf(system, 'UUID')));
    expect(valueOf(system, 'RANDOM_'), isNull);
    final largest = RandomBasedVariableResolver(_Largest());
    expect(valueOf(largest, 'RANDOM'), '999999');
    expect(valueOf(largest, 'RANDOM_HEX'), 'ffffff');
  });

  group('the file', () {
    IVariableResolver forFile(String uri, [SnippetWorkspace? workspace]) {
      final model = createTextModel('', uri: ResourceUri.parse(uri));
      addTearDown(model.dispose);
      return ModelBasedVariableResolver(_System(workspace: workspace), model);
    }

    test('in the root of the disk', () {
      final resolver = forFile('file:///a.b.c');
      expect(valueOf(resolver, 'TM_DIRECTORY'), '/');
      expect(valueOf(resolver, 'TM_DIRECTORY_BASE'), '');
      expect(valueOf(resolver, 'TM_FILENAME_BASE'), 'a.b');
      expect(valueOf(resolver, 'RELATIVE_FILEPATH'), '/a.b.c');
    });

    test('with a short name', () {
      expect(valueOf(forFile('file:///a.b'), 'TM_FILENAME_BASE'), 'a');
      expect(valueOf(forFile('file:///.b'), 'TM_FILENAME_BASE'), '.b');
    });

    test('on Windows', () {
      useWindows();
      final resolver = forFile(
        'file:///c:/foo/files/text.txt',
        .folder(ResourceUri.parse('file:///c:/foo')),
      );
      expect(valueOf(resolver, 'TM_FILENAME'), 'text.txt');
      expect(valueOf(resolver, 'TM_DIRECTORY'), r'C:\foo\files');
      expect(valueOf(resolver, 'TM_DIRECTORY_BASE'), 'files');
      expect(valueOf(resolver, 'TM_FILEPATH'), r'C:\foo\files\text.txt');
      expect(valueOf(resolver, 'RELATIVE_FILEPATH'), r'files\text.txt');
      final inRoot = forFile('file:///c:/a');
      expect(valueOf(inRoot, 'TM_DIRECTORY'), r'C:\');
      expect(valueOf(inRoot, 'TM_DIRECTORY_BASE'), '');
    });

    test('beside the folder that is open', () {
      final folder = SnippetWorkspace.folder(ResourceUri.parse('file:///foo'));
      expect(
        valueOf(forFile('file:///foobar/a', folder), 'RELATIVE_FILEPATH'),
        '/foobar/a',
      );
      expect(
        valueOf(forFile('file:///foo/b/a', folder), 'RELATIVE_FILEPATH'),
        'b/a',
      );
      final root = SnippetWorkspace.folder(ResourceUri.parse('file:///'));
      expect(
        valueOf(forFile('file:///foo/a', root), 'RELATIVE_FILEPATH'),
        'foo/a',
      );
    });

    test('of VS Code for several folders', () {
      final workspace = SnippetWorkspace.file(
        ResourceUri.parse('file:///foo/bar/a.code-workspace'),
      );
      expect(workspace.name, 'a');
      expect(workspace.folder, '/foo/bar');
      final other = SnippetWorkspace.file(
        ResourceUri.parse('file:///a/b.json'),
      );
      expect(other.name, 'b.json');
      expect(other.folder, '/a');
      useWindows();
      final there = SnippetWorkspace.folder(ResourceUri.parse('file:///d:/a'));
      expect(there.folder, r'D:\a');
    });
  });

  test('each known name has a text, and nobody knows another one', () {
    final model = createTextModel('a b');
    addTearDown(model.dispose);
    final environment = _System(
      zone: 'x',
      workspace: .folder(ResourceUri.parse('file:///foo')),
    );
    final resolver = CompositeSnippetVariableResolver([
      ModelBasedVariableResolver(environment, model),
      ClipboardBasedVariableResolver(
        SnippetClipboard('c', selectionCount: 1, isSpread: true),
        0,
      ),
      SelectionBasedVariableResolver(model, const Selection(1, 1, 1, 2), 0),
      TimeBasedVariableResolver(environment),
      WorkspaceBasedVariableResolver(environment),
      RandomBasedVariableResolver(environment),
    ]);
    for (final name in kKnownSnippetVariableNames) {
      expect(
        valueOf(resolver, name),
        name.contains('COMMENT') ? isNull : isNotNull,
        reason: name,
      );
      expect(valueOf(resolver, '_$name'), isNull);
    }
    expect(kKnownSnippetVariableNames, hasLength(39));
  });

  test('a text whose name has no path has no directory', () {
    for (final uri in ['inmemory://model1', 'untitled:', 'untitled:a']) {
      final model = createTextModel('', uri: ResourceUri.parse(uri));
      addTearDown(model.dispose);
      final resolver = ModelBasedVariableResolver(SnippetEnvironment(), model);
      expect(valueOf(resolver, 'TM_DIRECTORY'), '', reason: uri);
      expect(valueOf(resolver, 'TM_DIRECTORY_BASE'), '', reason: uri);
    }
  });
}

class _System({
  final DateTime? _time,
  final String? _zone,
  @override final SnippetWorkspace? workspace,
}) extends SnippetEnvironment {
  @override
  DateTime now() => _time ?? DateTime(2020);

  @override
  String? get timeZoneName => _zone;

  @override
  int randomBelow(int max) => max == 1000000 ? 7 : 10;
}

class _Largest() extends SnippetEnvironment {
  @override
  int randomBelow(int max) => max - 1;
}

/// A time in another place.
class _Shifted(@override final Duration timeZoneOffset) implements DateTime {
  @override
  Object? noSuchMethod(Invocation invocation) => null;
}
