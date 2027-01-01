import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/hidden_range_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';

import 'measure.dart';

/// The same work as in `folding.ts`: finds the regions of a text anew, which the port does
/// in parts, and after a letter and a line in its middle. Then the same with the model that
/// shows them, and folding all of them and one.
void main() {
  for (final hasMarkers in const [false, true]) {
    final configuration = LanguageConfiguration(
      folding: FoldingRules(
        markers: hasMarkers
            ? FoldingMarkers(
                start: RegExp(r'^\s*//\s*#?region\b'),
                end: RegExp(r'^\s*//\s*#?endregion\b'),
              )
            : null,
      ),
    );
    final service = TwoLanguages([configuration, configuration]);
    for (final lines in const [1000, 100000]) {
      final model = createModel(
        [
          for (var i = 0; i < lines; i += 10) ...[
            'class Name$i {',
            '    method$i(a, b) {',
            '        if (a > $i) {',
            '            const someValue$i = compute_it(${i * 7919 % 10007});',
            '        }',
            '        return "some text that is a bit longer $i";',
            '    }',
            '',
            '    field$i = 1;',
            '}',
          ],
        ].join('\n'),
        service,
        languages: TwoLanguages.names,
      );
      final limit = FoldingLimit(() => 5000);
      final name = '$lines lines${hasMarkers ? ' with markers' : ''}';
      measure('$name: anew', 1, (_) {
        computeRanges(
          model,
          offSide: false,
          markers: configuration.folding!.markers,
          limit: limit,
        );
      });
      final provider = IndentRangeProvider(model, service, limit);
      while (provider.compute(CancellationToken.none) is Future) {}
      final line = lines ~/ 2 + 4;
      void edit(Range range, String text) {
        model.applyEdits([SingleEditOperation(range: range, text: text)]);
        provider.compute(CancellationToken.none);
      }

      measure('$name: after a letter', 2, (_) {
        edit(Range(line, 20, line, 20), 'x');
        edit(Range(line, 20, line, 21), '');
      });
      measure('$name: after a line', 2, (_) {
        edit(Range(line, 1, line, 1), '\n');
        edit(Range(line, 1, line + 1, 1), '');
      });
      final regions =
          provider.compute(CancellationToken.none)! as FoldingRegions;
      check('regions in $name', regions.length);
      check('the last one in $name', regions.toFoldRange(regions.length - 1));
      provider.dispose();
      if (!hasMarkers) {
        for (final most in [5000, if (lines > 5000) 65000]) {
          _measureModel('$lines lines, at most $most', model, service, most);
        }
      }
      model.dispose();
    }
  }
}

void _measureModel(
  String name,
  ITextModel text,
  ILanguageConfigurationService service,
  int most,
) {
  final provider = IndentRangeProvider(text, service, FoldingLimit(() => most));
  while (provider.compute(CancellationToken.none) is Future) {}
  final model = FoldingModel(text, _Decorations(text));
  final hidden = HiddenRangeModel(model);
  text.onDidChangeContent.listen(hidden.follow);
  final line = text.lineCount ~/ 2 + 4;
  void update(Range range, String inserted) {
    text.applyEdits([SingleEditOperation(range: range, text: inserted)]);
    model.update(
      provider.compute(CancellationToken.none)! as FoldingRegions,
      SelectedLines([Selection(line, 1, line, 1)]),
    );
  }

  void measureEdits(String state) {
    measure('$name$state: update after a letter', 2, (_) {
      update(Range(line, 20, line, 20), 'x');
      update(Range(line, 20, line, 21), '');
    });
    measure('$name$state: update after a line', 2, (_) {
      update(Range(line, 1, line, 1), '\n');
      update(Range(line, 1, line + 1, 1), '');
    });
  }

  update(Range(line, 1, line, 1), '');
  measureEdits('');
  measure('$name: fold all and unfold', 2, (_) {
    model
      ..setCollapsedDown(isCollapsed: true)
      ..setCollapsedDown(isCollapsed: false);
  });
  measure('$name: fold one and unfold', 2, (_) {
    model
      ..toggleAtLines([line])
      ..toggleAtLines([line]);
  });
  model.setCollapsedDown(isCollapsed: true);
  measureEdits(', all folded');
  check('hidden in $name', hidden.hiddenRanges.length);
  hidden.dispose();
  model.dispose();
  provider.dispose();
}

class _Decorations(final ITextModel _text)
    implements IFoldingDecorationProvider {
  static ModelDecorationOptions _options() => ModelDecorationOptions(
    description: 'folding',
    isWholeLine: true,
    firstLineDecorationClassName: 'folding',
    stickiness: .neverGrowsWhenTypingAtEdges,
  );

  static final _hidden = _options();
  static final _collapsed = _options();
  static final _expanded = _options();

  @override
  ModelDecorationOptions getDecorationOptions({
    required bool isCollapsed,
    required bool isHidden,
    required bool isManual,
  }) {
    if (isHidden) return _hidden;
    return isCollapsed ? _collapsed : _expanded;
  }

  @override
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor accessor) change,
  ) => _text.changeDecorations(change);
}
