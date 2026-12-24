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
/// types starts with a new model after 10000 characters, on all sides alike.
void main() {
  for (final lines in [100, 10000]) {
    _measure(lines);
  }
}

void _measure(int lines) {
  const services = _Services();
  final configurations = _Configurations();
  final source = createTextBufferFactory(
    [
      for (var i = 0; i < lines; i++)
        '  const value$i = compute(${i * 7919 % 10007}, "text");',
    ].join('\n'),
  );
  var sum = 0;
  TextModel create() => TextModel(
    source: source,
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

  void type(int count) {
    var column = 10;
    for (var i = 0; i < count; i++) {
      final before = Selection(middle, column, middle, column);
      model.pushEditOperations(
        [before],
        [
          SingleEditOperation(
            range: Range(middle, column, middle, column),
            text: 'x',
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
      column++;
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
  measure('$name: type among 1000 decorations and read 50 lines', 100, (i) {
    if (i % 100 == 0) {
      model = create()..deltaDecorations(const [], some);
    }
    for (var i = 0; i < 100; i++) {
      type(1);
      sum += model.getLinesDecorations(middle - 25, middle + 24).length;
    }
    model
      ..pushStackElement()
      ..undo();
  });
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
