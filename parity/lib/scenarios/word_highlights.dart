import 'dart:async';

import 'package:donaco/donaco.dart';

import '../scenario.dart';
import 'code_editor.dart';
import 'cursors.dart' show describeSelection;
import 'find_model.dart';

/// Covers the marks of the symbol at the cursor: two editors of one application, in one of
/// which the user is, and providers that answer at once, later or not at all.
class WordHighlightsScenario extends Scenario {
  const WordHighlightsScenario();

  @override
  String get name => 'wordHighlights';

  static const _modes = ['off', 'singleFile', 'singleFile', 'multiFile'];

  static List<int> _range(Rng rng) {
    final line = 1 + rng.below(3);
    final column = 1 + rng.below(9);
    return [line, column, line, column + 1 + rng.below(3)];
  }

  static List<int> _selection(Rng rng) {
    final [line, column, _, endColumn] = _range(rng);
    return switch (rng.below(8)) {
      0 => [line, column, line, endColumn],
      1 => [line, endColumn, line, column],
      2 => [line, column, 1 + rng.below(3), endColumn],
      _ => [line, column, line, column],
    };
  }

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    Map<String, Object?> newSettings() => {
      if (rng.below(3) > 0) 'occurrencesHighlight': pick(_modes),
      if (rng.below(3) == 0) 'occurrencesHighlightFromAllProviders': true,
    };
    final settings = newSettings();
    final isSame = rng.below(3) > 0;
    return {
      'texts': [
        for (var i = 0; i < 3; i++)
          [
            for (var lines = 1 + rng.below(4); lines > 0; lines--)
              [
                for (var words = rng.below(5); words > 0; words--)
                  pick(const ['a', 'ab', 'b', 'Ab', 'a', '-', ' ', 'é']),
              ].join(pick(const [' ', '.', ' '])),
          ].join('\n'),
      ],
      'settings': isSame ? [settings, settings] : [settings, newSettings()],
      'providers': [
        for (var i = rng.below(5) - 1; i > 0; i--)
          {
            'language': pick(const ['*', 'plaintext', 'other']),
            'answer': pick(const ['none', 'places', 'places', 'throw']),
            'places': [
              for (var i = rng.below(5); i > 0; i--)
                [_range(rng), rng.below(3)],
            ],
            'isLate': rng.below(2) == 0,
            'isMulti': rng.below(3) == 0,
          },
      ],
      'steps': [
        for (var i = 4 + rng.below(16); i > 0; i--)
          switch (rng.below(32)) {
            < 9 => [
              'select',
              [for (var i = 1 + rng.below(6) ~/ 5; i > 0; i--) _selection(rng)],
              pick(const ['api', 'hand', 'hand', 'other']),
            ],
            < 17 => ['wait'],
            < 19 => ['answer'],
            19 => [
              'edit',
              rng.below(3),
              _range(rng),
              pick(const ['', 'a', ' a\n']),
            ],
            20 => [
              'type',
              pick(const ['a', ' ', 'b\n']),
            ],
            21 || 22 => ['text', rng.below(5) == 0 ? null : rng.below(3)],
            < 26 => [
              'focus',
              rng.below(4) == 0 ? null : rng.below(2),
              rng.below(5) > 0,
              rng.below(2) == 0,
            ],
            26 || 27 => [
              'options',
              rng.below(3) == 0 ? rng.below(2) : null,
              {
                if (rng.below(3) > 0) 'occurrencesHighlight': pick(_modes),
                if (rng.below(2) == 0)
                  'occurrencesHighlightFromAllProviders': rng.below(2) == 0,
              },
            ],
            28 || 29 => ['next'],
            30 => ['prev'],
            _ => ['trigger'],
          },
      ],
    };
  }

  @override
  Object? run(Object? input) =>
      runWithTimers((work) => _Run(input! as Map<String, Object?>, work).run());
}

class _Run(final Map<String, Object?> _input, final PendingWork _work) {
  final _store = DisposableStore();
  late final EditorServices _services = _store.add(
    createEditorServices(
      _store,
      [],
      contributions: const [WordHighlighter.contribution],
    ),
  );
  late final List<ITextModel> _texts;
  late final List<CodeEditor> _editors;

  /// The late answers.
  List<void Function()> _waiting = [];
  int _active = 0;

  static Range _rangeOf(Object? json) {
    final [line, column, endLine, endColumn] = (json! as List).cast<int>();
    return Range(line, column, endLine, endColumn);
  }

  void _register(Map<String, Object?> provider) {
    List<DocumentHighlight> highlights() => [
      for (final place in provider['places']! as List<Object?>)
        if (place case [final Object range, final int kind])
          DocumentHighlight(
            _rangeOf(range),
            kind: DocumentHighlightKind.values[kind],
          ),
    ];
    FutureOr<T?> reply<T>(T Function() value) {
      T? now() => switch (provider['answer']) {
        'throw' => throw StateError('provider'),
        'none' => null,
        _ => value(),
      };
      if (!(provider['isLate']! as bool)) return now();
      final completer = Completer<void>();
      _waiting.add(completer.complete);
      return completer.future.then((_) => now());
    }

    final features = _services.languageFeatures;
    final selector = LanguageFilter(language: provider['language']! as String);
    if (provider['isMulti']! as bool) {
      features.multiDocumentHighlight.register(
        selector,
        _InAll(
          (texts) =>
              reply(() => {for (final text in texts) text.uri: highlights()}),
        ),
      );
    } else {
      features.documentHighlight.register(
        selector,
        _InOne(() => reply(highlights)),
      );
    }
  }

  Object? run() {
    _store.add(
      _services.languages.registerLanguage(
        const LanguageExtensionPoint(id: 'other'),
      ),
    );
    _texts = [
      for (final (i, text) in (_input['texts']! as List<Object?>).indexed)
        _services.createText(
          text! as String,
          language: i == 1 ? 'other' : kPlaintextLanguageId,
          options: editorTextOptions,
          uri: ResourceUri.parse('${i == 2 ? 'output' : 'test'}:$i'),
        ),
    ];
    for (final provider in _input['providers']! as List<Object?>) {
      _register(provider! as Map<String, Object?>);
    }
    _editors = [
      for (var i = 0; i < 2; i++)
        CodeEditor(
          _services,
          text: _texts[i],
          options: .fromJson(
            (_input['settings']! as List<Object?>)[i]! as Map<String, Object?>,
          ),
        ),
    ];
    _focus(0, isInText: true, isAtOnce: false);
    final onError = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) {};
    try {
      return [
        for (final step in _input['steps']! as List<Object?>)
          () {
            _step(step! as List<Object?>);
            _work.runMicrotasks();
            return [
              for (final editor in _editors)
                [
                  if (editor.hasOpenText) describeSelection(editor.selection),
                  ...{
                    if (editor.hasOpenText)
                      for (final ModelDecoration(:options, :range)
                          in editor.text.getAllDecorations(ownerId: editor.id))
                        if (options.description.startsWith('word-highlight'))
                          '$range ${options.className}',
                  }.toList()..sort(),
                ],
            ];
          }(),
      ];
    } finally {
      errorHandler.unexpectedErrorHandler = onError;
      for (final editor in _editors) {
        editor.dispose();
      }
      for (final text in _texts) {
        text.dispose();
      }
      _store.dispose();
    }
  }

  void _focus(int? index, {required bool isInText, required bool isAtOnce}) {
    void leave() {
      for (final (i, editor) in _editors.indexed) {
        if (i != index) {
          editor.viewModel
            ..hasFocus = false
            ..hasWidgetFocus = false;
        }
      }
    }

    final isOther = index != _active;
    if (!isAtOnce || !isOther) leave();
    if (index != null) {
      _active = index;
      _editors[index].viewModel
        ..hasWidgetFocus = true
        ..hasFocus = isInText;
    }
    if (isAtOnce && isOther) leave();
  }

  void _step(List<Object?> step) {
    final editor = _editors[_active];
    final commands = _services.commands;
    const command = 'editor.action.wordHighlight';
    switch (step) {
      case ['select', final List<Object?> selections, final String how]:
        if (!editor.hasOpenText) return;
        editor.viewModel.setSelections(how == 'api' ? 'api' : 'keyboard', [
          for (final selection in selections)
            if ((selection! as List).cast<int>() case [
              final line,
              final column,
              final endLine,
              final endColumn,
            ])
              Selection(line, column, endLine, endColumn),
        ], how == 'hand' ? .explicit : .notSet);
      case ['edit', final int index, final Object range, final String text]:
        _texts[index].applyEdits([
          SingleEditOperation(range: _rangeOf(range), text: text),
        ]);
      case ['type', final String text]:
        if (editor.hasOpenText && editor.hasTextFocus) editor.type(text);
      case ['text', final int? index]:
        editor.setText(index == null ? null : _texts[index]);
      case [
        'focus',
        final int? index,
        final bool isInText,
        final bool isAtOnce,
      ]:
        _focus(index, isInText: isInText, isAtOnce: isAtOnce);
      case ['options', final int? index, final Map<String, Object?> options]:
        for (final (i, editor) in _editors.indexed) {
          if (index == null || index == i) {
            editor.updateOptions(.fromJson(options));
          }
        }
      case [final String name && ('next' || 'prev' || 'trigger')]:
        commands.execute('$command.$name', editor);
      case ['wait']:
        _work.runAllTimers();
      case ['answer']:
        final waiting = _waiting;
        _waiting = [];
        for (final answer in waiting) {
          answer();
        }
      default:
        throw ArgumentError.value(step, 'step');
    }
  }
}

class const _InOne(final FutureOr<List<DocumentHighlight>?> Function() _answer)
    implements IDocumentHighlightProvider {
  @override
  FutureOr<List<DocumentHighlight>?> provideDocumentHighlights(
    ITextModel model,
    Position position,
    CancellationToken token,
  ) => _answer();
}

class const _InAll(
  final FutureOr<Map<ResourceUri, List<DocumentHighlight>>?> Function(
    List<ITextModel> texts,
  )
  _answer,
) implements IMultiDocumentHighlightProvider {
  @override
  LanguageSelector get selector => const LanguageFilter(language: '*');

  @override
  FutureOr<Map<ResourceUri, List<DocumentHighlight>>?>
  provideMultiDocumentHighlights(
    ITextModel primaryModel,
    Position position,
    List<ITextModel> otherModels,
    CancellationToken token,
  ) => _answer([primaryModel, ...otherModels]);
}
