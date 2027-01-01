import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';

import 'measure.dart';

/// The same work as in `folding.ts`: finds the regions of a text anew, which the port does
/// in parts, and after a letter and a line in its middle.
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
      model.dispose();
    }
  }
}
