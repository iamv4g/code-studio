import 'dart:async';
import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart' show Command;
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_model.dart';

import '../scenario.dart';
import 'code_editor.dart';
import 'find_model.dart';

/// Covers `suggestModel.ts`: when the providers are asked while the user types, deletes,
/// composes and moves the cursor, what the list has then, and when it closes.
class SuggestModelScenario extends Scenario {
  const SuggestModelScenario();

  @override
  String get name => 'suggestModel';

  @override
  Object? generate(Rng rng) => generateSuggestSession(rng, (rng) {
    return switch (rng.below(12)) {
      0 => ['trigger', rng.below(2) == 0],
      1 => rng.below(2) == 0 ? ['cancel'] : ['register'],
      _ => null,
    };
  });

  @override
  Object? run(Object? input) =>
      runWithTimers((work) => _Run(input! as Map<String, Object?>, work).run());
}

T _oneOf<T>(Rng rng, List<T> values) => values[rng.below(values.length)];

/// An editor with providers, and what the user does in it. A step comes from [other] if
/// that gives one.
Map<String, Object?> generateSuggestSession(
  Rng rng,
  List<Object?>? Function(Rng rng) other, {
  bool isRich = false,
}) {
  const letters = ['f', 'o', 'b', 'a', 'r', 'fo', 'ba'];
  const signs = ['.', ' ', '-', '1', '@', '\n', '😀'];
  const labels = [
    'foo',
    'fob',
    'bar',
    'baz',
    'foo.bar',
    'Foobar',
    'a b',
    'fo-o',
    'rob',
    '1a', //
  ];
  String typed() => _oneOf(rng, rng.below(4) == 0 ? signs : letters);
  Map<String, Object?> settings() => {
    if (rng.below(3) == 0)
      'quickSuggestions': _oneOf(rng, [true, false, 'off', 'inline']),
    if (rng.below(4) == 0)
      'snippetSuggestions': _oneOf(rng, ['top', 'bottom', 'none']),
    if (rng.below(8) == 0) 'suggestOnTriggerCharacters': false,
    'suggest': {
      'snippetsPreventQuickSuggestions': false,
      'reopenOnDelete': rng.below(2) == 0,
      'filterGraceful': rng.below(4) > 0,
      'matchOnWordStartOnly': rng.below(4) > 0,
      'showMethods': rng.below(12) > 0,
    },
  };

  final text = _oneOf(rng, ['', '', 'fo', 'foo.', 'foo bar', ' f', 'a\nfoo']);
  return {
    'text': text,
    'column': 1 + rng.below(text.split('\n').first.length + 1),
    if (isRich) 'isRich': true,
    'settings': settings(),
    'providers': [
      for (var i = 1 + rng.below(3); i >= 0; i--)
        {
          'characters': rng.below(2) == 0
              ? const <String>[]
              : [
                  _oneOf(rng, ['.', '@', ' ', 'o', '-', '😀']),
                ],
          'labels': [
            for (var i = rng.below(5); i > 0; i--) _oneOf(rng, labels),
          ],
          'isFromLineStart': rng.below(3) == 0,
          'isIncomplete': rng.below(3) == 0,
          'answer': _oneOf(rng, [
            'now', 'now', 'now', 'now', 'late', 'late', 'none', 'throw', //
          ]),
          'isSnippets': false,
          'isPlain': rng.below(3) == 0,
        },
      if (rng.below(4) == 0)
        {
          'characters': const <String>[],
          'labels': const ['for', 'foo'],
          'isFromLineStart': false,
          'isIncomplete': rng.below(3) == 0,
          'answer': _oneOf(rng, ['now', 'late', 'none']),
          'isSnippets': true,
          'isPlain': false,
        },
    ],
    'steps': [
      for (var i = 3 + rng.below(12); i >= 0; i--) ...[
        other(rng) ??
            switch (rng.below(20)) {
              < 9 => ['type', typed()],
              < 12 => ['deleteLeft'],
              12 => ['left'],
              13 => ['right'],
              14 => ['undo'],
              15 => ['cursor', 1 + rng.below(6)],
              16 => ['edit', typed()],
              17 || 18 => [
                'compose',
                [
                  ['o', 0],
                  if (rng.below(2) == 0) ['oo', 1],
                  if (rng.below(2) == 0) ['ô', 1],
                ],
              ],
              _ => ['options', settings()],
            },
        // Mostly the user waits.
        if (rng.below(4) > 0) ['wait'],
        if (rng.below(4) == 0) ['answer'],
      ],
    ],
  };
}

/// What [generateSuggestSession] says.
class SuggestSession(
  final Map<String, Object?> _input,
  final PendingWork _work, {
  required final List<EditorContribution<IDisposable>> _contributions,
}) {
  final store = DisposableStore();
  final List<Object?> log = [];
  late final EditorServices services = store.add(
    createEditorServices(
      store,
      [],
      contributions: _contributions,
      // The editor of the other side has no words of the open texts.
      configuration: const FixedConfiguration({
        'editor.wordBasedSuggestions': 'off',
      }),
    ),
  );
  late final ITextModel text = services.createText(
    _input['text']! as String,
    options: editorTextOptions,
  );
  late final CodeEditor editor = CodeEditor(
    services,
    text: text,
    options: .fromJson(_input['settings']! as Map<String, Object?>),
  );
  late final List<Map<String, Object?>> _providers =
      (_input['providers']! as List<Object?>).cast();
  List<void Function()> _waiting = [];

  this {
    text.setEol(.lf);
    for (var i = 0; i < math.max(1, _providers.length - 1); i++) {
      _register(i);
    }
    editor.viewModel
      ..hasFocus = true
      ..hasWidgetFocus = true;
    editor.position = Position(1, _input['column']! as int);
  }

  final Set<int> _registered = {};

  void _register(int i) {
    if (!_registered.add(i)) return;
    final json = _providers[i];
    final provider = _Provider(json, i, this);
    if (json['isSnippets'] == true) {
      services.languageFeatures.snippetCompletion = provider;
    } else {
      services.languageFeatures.completion.register(
        LanguageFilter(language: json['isPlain'] == true ? 'plaintext' : '*'),
        provider,
      );
    }
  }

  /// Runs all steps, with [other] for those that do not only need the editor.
  Object? run(
    void Function(List<Object?> step) other, {
    List<Object?> Function()? more,
  }) {
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) {};
    try {
      final result = [
        for (final step in _input['steps']! as List<Object?>)
          () {
            _do(step! as List<Object?>, other);
            final events = [...log];
            log.clear();
            final Position(:lineNumber, :column) = editor.position;
            return [
              events,
              text.getValue(),
              lineNumber,
              column,
              ...?more?.call(),
            ];
          }(),
      ];
      editor.dispose();
      text.dispose();
      store.dispose();
      _work.finish();
      return result;
    } finally {
      errorHandler.unexpectedErrorHandler = previous;
    }
  }

  void _do(List<Object?> step, void Function(List<Object?> step) other) {
    switch (step) {
      case ['type', final String text]:
        editor.type(text);
      case ['deleteLeft']:
        editor.runCommand('deleteLeft');
      case ['left']:
        editor.runCommand('cursorLeft', source: 'keyboard');
      case ['right']:
        editor.runCommand('cursorRight', source: 'keyboard');
      case ['undo']:
        editor.runCommand('undo');
      case ['cursor', final int column]:
        editor.position = text.validatePosition(Position(1, column));
      case ['edit', final String text]:
        final Position(:lineNumber, :column) = editor.position;
        editor.executeEdits('test', [
          .replace(
            Range(lineNumber, math.max(1, column - 1), lineNumber, column),
            text,
          ),
        ]);
      case ['compose', final List<Object?> parts]:
        editor.startComposition();
        for (final part in parts) {
          final [text as String, before as int] = part! as List<Object?>;
          editor.compositionType(
            text,
            replacePrevCharCount: before,
            replaceNextCharCount: 0,
            positionDelta: 0,
          );
        }
        editor.endComposition();
      case ['options', final Map<String, Object?> options]:
        editor.updateOptions(.fromJson(options));
      case ['register']:
        _register(_providers.length - 1);
      case ['wait']:
        _work.finish();
      case ['answer']:
        _work.runMicrotasks();
        final waiting = _waiting;
        _waiting = [];
        for (final answer in waiting) {
          answer();
        }
        _work.runMicrotasks();
      default:
        other(step);
    }
  }
}

class _Provider(
  final Map<String, Object?> _json,
  final int _index,
  final SuggestSession _session,
) with CompletionItemProviderDefaults {
  CompletionItem _itemOf(String label, ITextModel text, Position position) {
    final isRich = _session._input['isRich'] == true;
    final word = text.getWordAtPosition(position);
    return CompletionItem(
      label: label,
      kind: _json['isSnippets'] == true ? .snippet : .method,
      insertText: isRich && label == 'bar' ? r'bar(${1:x}, $2)$0' : label,
      insertAsSnippet: isRich && label == 'bar',
      // Upstream has equal items in the order in which the providers answer.
      sortText: isRich ? '$label$_index' : null,
      commitCharacters: isRich && label.startsWith('fo')
          ? ['.', 'x']
          : const [],
      additionalTextEdits: !isRich
          ? null
          : switch (label) {
              'baz' => const [TextReplacement(Range(1, 1, 1, 1), 'z;')],
              '1a' => const [],
              _ => null,
            },
      command: !isRich
          ? null
          : switch (label) {
              'fob' => const Command(
                id: 'editor.action.triggerSuggest',
                title: '',
              ),
              'fo-o' => const Command(id: 'cursorLeft', title: ''),
              _ => null,
            },
      insertRange: isRich && label == 'Foobar' && word != null
          ? Range(
              position.lineNumber,
              word.startColumn,
              position.lineNumber,
              position.column,
            )
          : null,
      range: isRich && label == 'Foobar' && word != null
          ? Range(
              position.lineNumber,
              word.startColumn,
              position.lineNumber,
              word.endColumn,
            )
          : _json['isFromLineStart'] == true
          ? Range(position.lineNumber, 1, position.lineNumber, position.column)
          : null,
    );
  }

  /// The other edits of `rob` come late.
  @override
  ProviderResult<CompletionItem> Function(CompletionItem, CancellationToken)?
  get resolveCompletionItem => _session._input['isRich'] != true || _index > 0
      ? null
      : (item, _) {
          if (item.label != 'rob') return item;
          final completer = Completer<void>();
          _session._waiting.add(completer.complete);
          return completer.future.then(
            (_) => CompletionItem(
              label: item.label,
              kind: item.kind,
              insertText: item.insertText,
              range: item.range,
              additionalTextEdits: const [
                TextReplacement(Range(1, 1, 1, 1), 'late;'),
              ],
            ),
          );
        };

  @override
  String get debugDisplayName => 'test';

  @override
  List<String> get triggerCharacters =>
      (_json['characters']! as List<Object?>).cast();

  @override
  ProviderResult<CompletionList> provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  ) {
    _session.log.add([
      'ask',
      _index,
      context.triggerKind.index,
      context.triggerCharacter,
      position.column,
    ]);
    CompletionList? answer() => _json['answer'] == 'none'
        ? null
        : CompletionList([
            for (final label
                in (_json['labels']! as List<Object?>).cast<String>())
              _itemOf(label, model, position),
          ], isIncomplete: _json['isIncomplete']! as bool);
    if (_json['answer'] == 'throw') throw StateError('provider');
    if (_json['answer'] != 'late') return answer();
    final completer = Completer<void>();
    _session._waiting.add(completer.complete);
    return completer.future.then((_) => answer());
  }
}

class _Run(final Map<String, Object?> _input, final PendingWork _work) {
  Object? run() {
    final session = SuggestSession(_input, _work, contributions: const []);
    final log = session.log;
    final model = SuggestModel(session.editor);
    model
      ..onDidTrigger.listen((event) => log.add(['trigger', event.isAuto]))
      ..onDidCancel.listen((event) => log.add(['cancel', event.isRetrigger]))
      ..onDidSuggest.listen((event) {
        final (:list, :trigger, :isFrozen) = event;
        log.add([
          'suggest',
          [for (final item in list.items) item.completion.label],
          isFrozen,
          trigger.isAuto,
          trigger.isRefilter,
          trigger.kind.index,
          trigger.character,
        ]);
      });
    session.store.add(model);
    return session.run((step) {
      switch (step) {
        case ['trigger', final bool isAuto]:
          model.trigger(SuggestTrigger(isAuto: isAuto));
        case ['cancel']:
          model.cancel();
        default:
          throw ArgumentError.value(step, 'step');
      }
    });
  }
}
