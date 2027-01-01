import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

void main() {
  test('The commands are those of VS Code', () {
    expect(
      [for (final command in FoldingCommands.all) command.id],
      [
        'editor.unfold',
        'editor.unfoldRecursively',
        'editor.fold',
        'editor.foldRecursively',
        'editor.toggleFoldRecursively',
        'editor.foldAll',
        'editor.unfoldAll',
        'editor.foldAllBlockComments',
        'editor.foldAllMarkerRegions',
        'editor.unfoldAllMarkerRegions',
        'editor.foldAllExcept',
        'editor.unfoldAllExcept',
        'editor.toggleFold',
        'editor.gotoParentFold',
        'editor.gotoPreviousFold',
        'editor.gotoNextFold',
        'editor.createFoldingRangeFromSelection',
        'editor.removeManualFoldingRanges',
        'editor.toggleImportFold',
        for (var level = 1; level <= 7; level++) 'editor.foldLevel$level',
      ],
    );
  });

  test('The keys are those of VS Code', () {
    const ctrlCmdK = KeyPress(.keyK, ctrlCmd: true);
    const bindings = FoldingCommands.keyBindings;
    expect(EditorServices.defaultKeyBindings, containsAll(bindings));
    expect(
      {
        for (final KeyBinding(:command, :keys, :mac, :linux, :weight)
            in bindings)
          command.id: [
            keys,
            mac,
            linux,
            weight == KeyBindingWeight.editorContrib,
          ],
      },
      {
        for (final (id, keys, mac) in const [
          (
            'unfold',
            [KeyPress(.bracketRight, ctrlCmd: true, shift: true)],
            [KeyPress(.bracketRight, ctrlCmd: true, alt: true)],
          ),
          (
            'fold',
            [KeyPress(.bracketLeft, ctrlCmd: true, shift: true)],
            [KeyPress(.bracketLeft, ctrlCmd: true, alt: true)],
          ),
        ])
          'editor.$id': [keys, mac, null, true],
        for (final (id, key) in const [
          ('unfoldRecursively', KeyPress(.bracketRight, ctrlCmd: true)),
          ('foldRecursively', KeyPress(.bracketLeft, ctrlCmd: true)),
          ('toggleFold', KeyPress(.keyL, ctrlCmd: true)),
          (
            'toggleFoldRecursively',
            KeyPress(.keyL, ctrlCmd: true, shift: true),
          ),
          ('foldAllBlockComments', KeyPress(.slash, ctrlCmd: true)),
          ('foldAllMarkerRegions', KeyPress(.digit8, ctrlCmd: true)),
          ('unfoldAllMarkerRegions', KeyPress(.digit9, ctrlCmd: true)),
          ('foldAllExcept', KeyPress(.minus, ctrlCmd: true)),
          ('unfoldAllExcept', KeyPress(.equal, ctrlCmd: true)),
          ('foldAll', KeyPress(.digit0, ctrlCmd: true)),
          ('unfoldAll', KeyPress(.keyJ, ctrlCmd: true)),
          ('createFoldingRangeFromSelection', KeyPress(.comma, ctrlCmd: true)),
          ('removeManualFoldingRanges', KeyPress(.period, ctrlCmd: true)),
          ('foldLevel1', KeyPress(.digit1, ctrlCmd: true)),
          ('foldLevel2', KeyPress(.digit2, ctrlCmd: true)),
          ('foldLevel3', KeyPress(.digit3, ctrlCmd: true)),
          ('foldLevel4', KeyPress(.digit4, ctrlCmd: true)),
          ('foldLevel5', KeyPress(.digit5, ctrlCmd: true)),
          ('foldLevel6', KeyPress(.digit6, ctrlCmd: true)),
          ('foldLevel7', KeyPress(.digit7, ctrlCmd: true)),
        ])
          'editor.$id': [
            [ctrlCmdK, key],
            null,
            null,
            true,
          ],
      },
    );
  });
}
