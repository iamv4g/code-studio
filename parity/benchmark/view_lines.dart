import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/view_layout/line_decorations.dart';
import 'package:donaco/src/editor/common/view_model/glyph_lanes_model.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/overview_zone_manager.dart';

import 'measure.dart';

/// The same work as in `view_lines.ts`: what a view of 50 lines asks for when
/// it scrolls, and what each position in a wrapped line costs.
void main() {
  _measureDecorations();
  _measureLineDecorations();
  _measureProjection();
  _measureMargins();
}

const _text = '  const tổng = tính(các, giá, trị); // số lượng dòng ở đây';

void _measureDecorations() {
  final model = createModel(
    List.filled(50, _text).join('\n'),
    Configurations(const LanguageConfiguration()),
  );
  for (final count in [0, 50, 1000]) {
    final decorations = [
      for (var i = 0; i < count; i++)
        ModelDecoration(
          id: 'a;$i',
          ownerId: 0,
          range: Range(1 + i % 50, 3 + i % 7, 1 + i % 50, 10 + i % 40),
          options: ModelDecorationOptions(
            description: 'test',
            isWholeLine: i % 4 == 0,
            inlineClassName: i % 4 == 0 ? null : 'inline',
            beforeContentClassName: i % 5 == 0 ? 'before' : null,
          ),
        ),
    ];
    final computer = InlineModelDecorationsComputer(
      (_, {required onlyMinimapDecorations}) => decorations,
      model,
      IdentityCoordinatesConverter(model),
    );
    final range = Range(1, 1, 50, _text.length + 1);
    var sum = 0;
    int run() {
      final result = computer.getDecorations(range);
      return result.decorations.length +
          result.inlineDecorations.fold(0, (sum, line) => sum + line.length);
    }

    final name = '50 lines with $count decorations: ';
    check(name, run());
    measure('${name}after a scroll', 50, (_) => sum += run());
    measure('${name}after an edit', 50, (_) {
      computer.reset();
      sum += run();
    });
    keep(sum);
  }
}

void _measureLineDecorations() {
  for (final count in [1, 8, 200]) {
    final decorations = [
      for (var i = 0; i < count; i++)
        InlineDecoration(
          Range(7, 1 + i * 13 % 50, 7, 3 + i * 13 % 50 + i % 9),
          'class${i % 5}',
          i % 10 == 9 ? .before : .regular,
        ),
    ];
    List<DecorationSegment> run() => normalizeLineDecorations(
      _text,
      LineDecoration.filter(
        decorations,
        lineNumber: 7,
        minLineColumn: 1,
        maxLineColumn: 60,
      )..sort(),
    );
    var sum = 0;
    final name = 'segments of a line with $count decorations';
    check(name, run().length);
    measure(name, 1, (_) => sum += run().length);
    keep(sum);
  }
}

void _measureProjection() {
  for (final (lines, injected) in [(3, 0), (3, 3), (2000, 0), (2000, 200)]) {
    final length = lines * 80;
    final data = ModelLineProjectionData(
      injections: [
        for (var i = 0; i < injected; i++)
          LineInjection(
            i * (length ~/ injected),
            const InjectedTextOptions(content: ': số', inlineClassName: 'a'),
          ),
      ],
      breakOffsets: [
        for (var i = 1; i <= lines; i++)
          i * 80 + (i == lines ? injected * 4 : 0),
      ],
      breakOffsetsVisibleColumn: const [],
      wrappedTextIndentLength: 4,
    );
    int run(int i) {
      var sum = 0;
      for (var j = 0; j < 100; j++) {
        final OutputPosition(:outputLineIndex, :outputOffset) = data
            .translateToOutputPosition((i + j) * 7919 % length, .left);
        final normalized = data.normalizeOutputPosition(
          outputLineIndex,
          outputOffset,
          .none,
        );
        sum +=
            data.translateToInputOffset(
              normalized.outputLineIndex,
              normalized.outputOffset,
            ) +
            outputLineIndex;
      }
      return sum;
    }

    final name = 'a line wrapped in $lines with $injected injected texts: ';
    check(name, run(0));
    var sum = 0;
    measure('${name}a position there and back', 100, (i) => sum += run(i));
    measure('${name}decorations of the injected texts', 1, (_) {
      sum += data.getInlineDecorations(1).length;
    });
    keep(sum);
  }
}

void _measureMargins() {
  final lanes = GlyphMarginLanesModel(100000);
  var sum = 0;
  int runLanes() {
    lanes.reset(100000);
    for (var i = 0; i < 100; i++) {
      final line = 500 + i % 50;
      lanes.push(GlyphMarginLane.values[i % 3], Range(line, 1, line + 1, 1));
    }
    var count = lanes.requiredLanes;
    for (var line = 500; line < 550; line++) {
      count += lanes.getLanesAtLine(line).length;
    }
    return count;
  }

  check('lanes', runLanes());
  measure('lanes of 50 lines in 100000', 1, (_) => sum += runLanes());

  List<OverviewRulerZone> zones() => [
    for (var i = 0; i < 1000; i++)
      OverviewRulerZone(
        i * 7919 % 100000,
        i * 7919 % 100000 + i % 3,
        0,
        '#00000${i % 5}',
      ),
  ];
  final manager = OverviewZoneManager((line) => line * 19)
    ..setDomWidth(14)
    ..setDomHeight(900)
    ..setLineHeight(19)
    ..setOuterHeight(1900000);
  int runZones() {
    manager.setZones(zones());
    return manager.resolveColorZones().fold(0, (sum, zone) => sum + zone.from);
  }

  check('zones', runZones());
  measure('1000 new zones', 1, (_) => sum += runZones());
  measure('1000 zones in another height', 1, (i) {
    manager.setDomHeight(900 + i % 2);
    sum += manager.resolveColorZones().length;
  });
  keep(sum);
}
