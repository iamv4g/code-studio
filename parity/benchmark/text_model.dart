import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import 'measure.dart';

/// The same work as in `text_model.ts`: a text of statements without a language,
/// with one listener for its changes.
///
/// Upstream needs more for each character the more was typed before. So what
/// types starts with a new model after 100 rounds, on all sides alike.
void main() {
  for (final lines in [100, 10000]) {
    _measure(lines);
  }
}

void _measure(int lines) {
  const services = _Services();
  final configurations = _Configurations();
  ITextBufferFactory createSource(String Function(int i) line) =>
      createTextBufferFactory(
        [for (var i = 0; i < lines; i++) line(i)].join('\n'),
      );
  final source = createSource(
    (i) => '  const value$i = compute(${i * 7919 % 10007}, "text");',
  );
  final vietnamese = createSource(
    (i) => i % 10 == 0
        ? '  // Tính tổng các giá trị ở đây, dòng $i'
        : '  const value$i = compute(${i * 7919 % 10007}, "text");',
  );
  var sum = 0;
  TextModel create([ITextBufferFactory? other]) => TextModel(
    source: other ?? source,
    languageId: 'plaintext',
    creationOptions: const TextModelCreationOptions(
      tabSize: 4,
      indentSize: .tabSize,
      insertSpaces: true,
      detectIndentation: false,
      trimAutoWhitespace: true,
      defaultEol: .lf,
      isForSimpleWidget: false,
      largeFileOptimizations: true,
      // Their unit is not ported yet.
      bracketPairColorizationOptions: (
        enabled: false,
        independentColorPoolPerBracketType: false,
      ),
    ),
    undoRedoService: UndoRedoService(services, services),
    languageService: services,
    languageConfigurationService: configurations,
  )..onDidChangeContent.listen((event) => sum += event.changes.length);

  var model = create();
  final middle = lines ~/ 2;
  final name = '$lines lines';

  /// Types one of [texts] after the other. With an input method each second one
  /// takes the place of the one before.
  void type(
    int count, {
    List<String> texts = const ['x'],
    bool withInputMethod = false,
  }) {
    var column = 10;
    for (var i = 0; i < count; i++) {
      final before = Selection(middle, column, middle, column);
      final replaced = withInputMethod && i.isOdd ? 1 : 0;
      model.pushEditOperations(
        [before],
        [
          SingleEditOperation(
            range: Range(middle, column - replaced, middle, column),
            text: texts[i % texts.length],
            forceMoveMarkers: true,
          ),
        ],
        (inverse) => [
          for (final ValidEditOperation(:range) in inverse)
            Selection(
              range.endLineNumber,
              range.endColumn,
              range.endLineNumber,
              range.endColumn,
            ),
        ],
      );
      column += 1 - replaced;
    }
  }

  measure('$name: type 100 characters and undo them', 100, (i) {
    if (i % 100 == 0) {
      model = create();
    }
    type(100);
    model
      ..pushStackElement()
      ..undo();
  });
  final letters = 'Tiếng Việt đẹp và dễ đọc. '.split('');
  measure('$name: type 100 characters among Vietnamese and undo', 100, (i) {
    if (i % 100 == 0) {
      model = create(vietnamese);
    }
    type(100);
    model
      ..pushStackElement()
      ..undo();
  });
  measure('$name: type 100 Vietnamese characters and undo', 100, (i) {
    if (i % 100 == 0) {
      model = create(vietnamese);
    }
    type(100, texts: letters);
    model
      ..pushStackElement()
      ..undo();
  });
  measure('$name: type with an input method 100 times and undo', 100, (i) {
    if (i % 100 == 0) {
      model = create(vietnamese);
    }
    type(100, texts: const ['e', 'ê', 'o', 'ộ'], withInputMethod: true);
    model
      ..pushStackElement()
      ..undo();
  });
  model = create();
  type(7, texts: const ['e', 'ê', 'o', 'ộ'], withInputMethod: true);
  check('$name: typed line', model.getLineContent(middle));
  final everywhere = [
    for (var line = 1; line <= lines; line += lines ~/ 100)
      SingleEditOperation(range: Range(line, 3, line, 8), text: 'final'),
  ];
  final back = [
    for (final edit in everywhere)
      SingleEditOperation(range: edit.range, text: 'const'),
  ];
  measure('$name: edit in 100 places at once', 200, (i) {
    if (i % 100 == 0) {
      model = create();
    }
    model
      ..applyEdits(everywhere)
      ..applyEdits(back);
  });
  model = create();
  measure('$name: word at a position', 1000, (i) {
    for (var j = 0; j < 1000; j++) {
      final line = (i + j * 7919) % lines + 1;
      sum += model.getWordAtPosition(Position(line, 10))!.endColumn;
    }
  });

  final searches = [
    ('a text', 'compute', false, false, null),
    ('a text, with the case', 'compute', false, true, null),
    ('a text that is not there', 'zzz', false, true, null),
    ('a whole word', 'const', false, true, ' ().,;="'),
    (r'\bvalue\d+\b', r'\bvalue\d+\b', true, true, null),
    (r'compute\(\d+', r'compute\(\d+', true, true, null),
    (r'"[^"]*"', '"[^"]*"', true, true, null),
    (r'[a-z]+Q', '[a-z]+Q', true, true, null),
    (r';\n\s+const', r';\n\s+const', true, true, null),
  ];
  for (final (label, text, isRegex, matchCase, separators) in searches) {
    int find() => model
        .findMatches(
          text,
          isRegex: isRegex,
          matchCase: matchCase,
          wordSeparators: separators,
          captureMatches: false,
          limitResultCount: 1 << 30,
        )
        .length;
    measure('$name: find $label, for each line', lines, (_) => sum += find());
    check('$name: find $label', find());
  }
  measure('$name: find the next match', 100, (i) {
    for (var j = 0; j < 100; j++) {
      final line = (i + j * 7919) % (lines - 1) + 1;
      final match = model.findNextMatch(
        'compute',
        Position(line, 30),
        isRegex: false,
        matchCase: true,
        wordSeparators: null,
        captureMatches: false,
      );
      sum += match!.range.startLineNumber;
    }
  });

  final options = ModelDecorationOptions(description: 'test');
  final decorations = [
    for (var line = 1; line <= lines; line++)
      ModelDeltaDecoration(range: Range(line, 9, line, 14), options: options),
  ];
  var ids = model.deltaDecorations(const [], decorations);
  measure('$name: replace all decorations', lines, (_) {
    ids = model.deltaDecorations(ids, decorations);
  });
  measure('$name: type and replace all decorations', lines, (i) {
    model.applyEdits([
      if (i.isEven)
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x')
      else
        const SingleEditOperation(range: Range(1, 1, 1, 2), text: ''),
    ]);
    ids = model.deltaDecorations(ids, decorations);
  });
  measure('$name: decorations of a line', 1000, (i) {
    for (var j = 0; j < 1000; j++) {
      final line = (i + j * 7919) % lines + 1;
      sum += model.getLineDecorations(line).length;
    }
  });
  check('$name: decorations', '${model.getDecorationRange(ids.last)}');
  final some = decorations.skip(max(0, middle - 500)).take(1000).toList();
  for (final (amount, among) in [('1000', some), ('all', decorations)]) {
    measure('$name: type among $amount decorations and read 50 lines', 100, (
      i,
    ) {
      if (i % 100 == 0) {
        model = create()..deltaDecorations(const [], among);
      }
      for (var i = 0; i < 100; i++) {
        type(1);
        sum += model.getLinesDecorations(middle - 25, middle + 24).length;
      }
      model
        ..pushStackElement()
        ..undo();
    });
  }
  check('$name: text', model.getValue().length);
  keep(sum);
}

class const _Services()
    implements
        IDialogService,
        INotificationService,
        ILanguageService,
        ILanguageIdCodec {
  @override
  ILanguageIdCodec get languageIdCodec => this;

  @override
  LanguageId encodeLanguageId(String languageId) => LanguageId(1);

  @override
  String decodeLanguageId(LanguageId languageId) => 'plaintext';

  @override
  void requestRichLanguageFeatures(String languageId) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Configurations() implements ILanguageConfigurationService {
  final _configuration = ResolvedLanguageConfiguration(
    'plaintext',
    const .new(),
  );

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => .none;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _configuration;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
