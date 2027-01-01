import 'package:donaco/donaco.dart';

import '../scenario.dart';
import 'code_editor.dart' show createEditorServices, editorTextOptions;
import 'snippet_session.dart';

/// Covers the controller of `contrib/snippet`: when a snippet begins and ends, and what
/// one undo takes back.
///
/// `parity/upstream/snippetController.ts` leaves out the list of the choices.
class SnippetControllerScenario extends Scenario {
  const SnippetControllerScenario();

  @override
  String get name => 'snippetController';

  @override
  Object? generate(Rng rng) {
    List<List<int>> places(int max) => [
      for (var i = rng.below(max); i >= 0; i--)
        switch ((1 + rng.below(3), 1 + rng.below(8))) {
          (final line, final column) => [
            line,
            column,
            line,
            column + (rng.below(3) == 0 ? 1 + rng.below(3) : 0),
          ],
        },
    ];
    Map<String, Object?> options() => {
      if (rng.below(4) == 0) 'undoStopBefore': false,
      if (rng.below(4) == 0) 'undoStopAfter': false,
    };
    List<Object?> insert() => [
      'insert',
      // Most have a place to go to.
      '${rng.below(4) > 0 ? r'${1:a}' : ''}'
          '${SnippetSessionScenario.template(rng, rng.below(3), 1)}',
      options(),
    ];
    return {
      'text': const ['', 'a\nbcd\n  e', '    \n\tx'][rng.below(3)],
      'steps': [
        ['select', places(2)],
        insert(),
        for (var i = 3 + rng.below(10); i > 0; i--)
          switch (rng.below(20)) {
            0 || 1 || 2 || 3 || 4 => ['next'],
            5 || 6 => ['previous'],
            7 || 8 || 9 => [
              'type',
              const ['x', 'foo', '\n'][rng.below(3)],
            ],
            10 => ['cut'],
            11 || 12 || 13 => ['undo'],
            14 => ['redo'],
            15 =>
              rng.below(4) == 0 ? ['setValue', 'b\nc'] : ['select', places(2)],
            16 => [rng.below(2) == 0 ? 'leave' : 'accept'],
            17 => [
              'apply',
              [
                for (var line = 1; line < 4; line++)
                  if (rng.below(2) == 0 || line == 3)
                    [line, '\${1:a}b\$${1 + rng.below(3)}'],
              ],
              options(),
            ],
            _ => insert(),
          },
        // Back before the snippet, and into it again.
        if (rng.below(3) == 0) ...[
          for (var i = rng.below(4); i >= 0; i--) ['undo'],
          for (var i = rng.below(5); i > 0; i--) ['redo'],
          for (var i = 1 + rng.below(3); i > 0; i--)
            switch (rng.below(6)) {
              0 => ['type', 'y'],
              1 => ['previous'],
              2 => ['undo'],
              3 => ['redo'],
              _ => ['next'],
            },
        ],
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final store = DisposableStore();
    final services = store.add(createEditorServices(store, []));
    final text = services.createText(
      input['text']! as String,
      options: editorTextOptions,
      uri: ResourceUri.file('/foo/bar.baz.txt'),
    );
    final editor = CodeEditor(services, text: text);
    editor.viewModel.hasFocus = true;
    final controller = editor.getContribution(SnippetController.contribution)!;
    bool stop(Object? options, String name) =>
        (options! as Map<String, Object?>)[name] as bool? ?? true;
    try {
      return [
        for (final step in input['steps']! as List<Object?>)
          () {
            switch (step! as List<Object?>) {
              case ['select', final List<Object?> selections]:
                editor.selections = [
                  for (final selection in selections)
                    if ((selection! as List).cast<int>() case [
                      final line,
                      final column,
                      final endLine,
                      final endColumn,
                    ])
                      Selection(line, column, endLine, endColumn),
                ];
              case ['type', final String typed]:
                editor.type(typed);
              case ['cut']:
                editor.cut();
              case ['undo']:
                text.undo();
              case ['redo']:
                text.redo();
              case ['setValue', final String value]:
                text.setValue(value);
              case ['insert', final String template, final options]:
                controller.insert(
                  template,
                  undoStopBefore: stop(options, 'undoStopBefore'),
                  undoStopAfter: stop(options, 'undoStopAfter'),
                );
              case ['apply', final List<Object?> edits, final options]:
                controller.apply(
                  [
                    for (final edit in edits)
                      if (edit! as List<Object?> case [
                        final int line,
                        final String template,
                      ])
                        SnippetEdit(
                          text.validateRange(Range(line, 2, line, 2)),
                          template,
                        ),
                  ],
                  undoStopBefore: stop(options, 'undoStopBefore'),
                  undoStopAfter: stop(options, 'undoStopAfter'),
                );
              case [final String name]:
                services.commands.execute(
                  switch (name) {
                    'next' => SnippetCommands.nextPlaceholder,
                    'previous' => SnippetCommands.previousPlaceholder,
                    'leave' => SnippetCommands.leaveSnippet,
                    _ => SnippetCommands.acceptSnippet,
                  }.id,
                  editor,
                  null,
                );
            }
            final isInSnippet = controller.isInSnippet.get();
            return [
              text.getValue(),
              [for (final selection in editor.selections) '$selection'],
              [
                for (final decoration in text.getAllDecorations())
                  if (decoration.options.description.startsWith('snippet'))
                    decoration,
              ].length,
              isInSnippet,
              isInSnippet,
              controller.hasNextTabstop,
              controller.hasPreviousTabstop,
              controller.choice.get() != null,
              '${isInSnippet ? controller.enclosingRange : null}',
            ];
          }(),
      ];
    } finally {
      editor.dispose();
      text.dispose();
      store.dispose();
    }
  }
}
