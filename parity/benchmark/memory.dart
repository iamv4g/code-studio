import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import 'editor.dart';
import 'heap_vm.dart' if (dart.library.js_interop) 'heap_web.dart';
import 'measure.dart';

/// The same work as in `memory.ts`: the bytes that a text model holds after what
/// a user does. The arguments are the number of lines, the text of the comments
/// and how many such models are open at once. `parity/bin/memory.dart` starts a
/// process for each file.
Future<void> main(List<String> arguments) async {
  final [lines, comment, models] = arguments;
  // The VM counts the code too, which is compiled when it runs first.
  await _measure(1000, comment, 1);
  final (:bytes, :results) = await _measure(
    int.parse(lines),
    comment,
    int.parse(models),
  );
  // Only now, because what the first line needs to be printed would count too.
  for (final (label, value) in bytes) {
    print('$label\t$value');
  }
  results.forEach(check);
  await close();
}

/// Waits until the heap does not get smaller any more: a timer can hold a model
/// for a while after it was closed.
Future<int> _settle() async {
  var last = await collect();
  for (var same = 0; same < 4;) {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final now = await collect();
    same = now < last - 20000 ? 0 : same + 1;
    last = now;
  }
  return last;
}

/// Ten lines with two functions of brackets inside each other.
List<String> _block(int i, String comment) => [
  '/** $comment $i. */',
  'function f$i(a, b) {',
  '    if (a[0] > $i) {',
  '        const value$i = compute(${i * 7919 % 10007}, "text");',
  '        call({ x: [1, value$i], y: b }, 3); // $comment',
  '',
  '        return value$i * 2;',
  '    }',
  '    return b(a);',
  '}',
];

/// Gives the text in parts of about 64 KB, as a file is read.
TextModel _open(int lines, String comment) {
  final builder = PieceTreeTextBufferBuilder();
  final part = StringBuffer();
  for (var i = 0; i < lines; i += 10) {
    if (i > 0) part.write('\n');
    part.write(_block(i, comment).take(lines).join('\n'));
    if (part.length > 65536) {
      builder.acceptChunk(part.toString());
      part.clear();
    }
  }
  builder.acceptChunk(part.toString());
  return createCodeModel(builder.finish());
}

final _options = ModelDecorationOptions(
  description: 'match',
  className: 'match',
);

/// Gives the bytes in use after each step, and what all models hold together.
Future<({List<(String, int)> bytes, Map<String, int> results})> _measure(
  int lines,
  String comment,
  int models,
) async {
  final before = await _settle();
  // In an object, so that no variable of this function holds a part of it.
  final language = _Language();
  final works = [
    for (var i = 0; i < models; i++) _Work(language, lines, comment),
  ];
  final bytes = <(String, int)>[];
  for (final (index, (label, _)) in works.first.steps.indexed) {
    for (final work in works) {
      work.steps[index].$2();
    }
    if (label == 'closed') language.close();
    final now = label == 'closed' ? await _settle() : await collect();
    bytes.add((label, now - before));
  }
  return (
    bytes: bytes,
    results: {
      for (final name in works.first.results.keys)
        name: works.fold<int>(0, (sum, work) => sum + work.results[name]!),
    },
  );
}

/// The language of all models. It is registered once, before the first of them,
/// because each registration resets the tokens of the models that are open.
class _Language() {
  this {
    _registration = tokenizationRegistry.register('code', _tokenizer!);
  }

  /// It holds the tokens of its last model.
  Tokenizer? _tokenizer = Tokenizer();
  IDisposable? _registration;

  /// Opens a model with [open], and returns it with the store of its tokens.
  (TextModel, IBackgroundTokenizationStore) use(TextModel Function() open) =>
      (open(), _tokenizer!.store);

  void close() {
    _registration!.dispose();
    _registration = _tokenizer = null;
  }
}

/// What a user does, and the model that it needs.
class _Work(final _Language _language, final int lines, final String comment) {
  /// Where the background says that the model has all its tokens.
  IBackgroundTokenizationStore? _store;
  TextModel? _model;
  Editor? _editor;
  var _ids = const <String>[];
  final results = <String, int>{};

  late final steps = [
    ('opened, with the start shown', _start),
    ('all lines have tokens', _tokenize),
    ('decorations', _decorate),
    ('without them again', _undecorate),
    ('after typing', _type),
    ('closed', _close),
  ];

  void _start() {
    final (model, store) = _language.use(() => _open(lines, comment));
    _model = model;
    _store = store;
    keep(readView(model, const Position(1, 1), all: true));
  }

  void _tokenize() {
    final model = _model!;
    model.tokenization.forceTokenization(lines);
    _store!.backgroundTokenizationFinished();
    keep(readView(model, const Position(1, 1), all: true));
  }

  void _decorate() {
    final count = math.min(10000, lines);
    _ids = _model!.deltaDecorations(_ids, [
      for (var i = 0; i < count; i++)
        if (1 + i * (lines ~/ count) case final line)
          ModelDeltaDecoration(
            range: Range(line, 1, line, 5),
            options: _options,
          ),
    ]);
    results['decorations'] = _ids.length;
  }

  void _undecorate() => _ids = _model!.deltaDecorations(_ids, const []);

  void _type() {
    final editor = _editor = Editor(_model!);
    final places = (lines ~/ 10).clamp(1, 1000);
    for (var i = 0; i < places; i++) {
      final position = Position(1 + i * (lines ~/ places), 1);
      editor.select(Selection.fromPositions(position));
      'let x = f(1);\n'.split('').forEach(editor.type);
    }
    keep(editor.show());
  }

  void _close() {
    final model = _model!;
    // Here, because to ask for them may leave something in the model.
    var tokens = 0;
    for (var line = 1; line <= model.lineCount; line++) {
      tokens += model.tokenization.getLineTokens(line).count;
    }
    results.addAll({
      'lines': model.lineCount,
      'characters': model.getValueLength(),
      'tokens': tokens,
      'models with all tokens':
          model.tokenization.backgroundTokenizationState == .completed ? 1 : 0,
      'brackets': model.bracketPairs
          .getBracketPairsInRange(model.fullModelRange)
          .toList()
          .length,
    });
    _editor!.cursors.dispose();
    model.dispose();
    _editor = _model = _store = null;
  }
}
