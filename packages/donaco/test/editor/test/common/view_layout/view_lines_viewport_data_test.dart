import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_layout/view_lines_viewport_data.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';
import 'package:test/test.dart';

import '../../browser/view_model/test_view_model.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';

void main() {
  ViewportData createData(ViewModel viewModel) => ViewportData(
    selections: viewModel.selections,
    lines: viewModel.viewLayout.getLinesViewportData(),
    whitespaces: viewModel.viewLayout.getWhitespaceViewportData(),
    viewModel: viewModel,
  );

  test('has the lines that can be seen, and what is drawn of them', () {
    final configurations = TestLanguageConfigurationService();
    addTearDown(configurations.dispose);
    addTearDown(
      configurations
          .register(
            kPlaintextLanguageId,
            const LanguageConfiguration(
              brackets: [(open: '(', close: ')')],
              colorizedBracketPairs: [(open: '(', close: ')')],
            ),
          )
          .dispose,
    );
    final model = createTextModel(
      [for (var i = 1; i <= 20; i++) i == 3 ? '  line (3)' : '  line $i']
          .join('\n'),
      languageConfigurationService: configurations,
    );
    addTearDown(model.dispose);
    model.updateOptions(
      bracketColorizationOptions: (
        enabled: true,
        independentColorPoolPerBracketType: false,
      ),
    );
    testViewModelOfModel(
      model,
      EditorOptions(
        wordWrap: .wordWrapColumn,
        wordWrapColumn: 6,
        wrappingIndent: .same,
      ),
      (viewModel, _, _) {
        model.deltaDecorations(const [], [
          for (final line in [1, 3, 20])
            ModelDeltaDecoration(
              range: Range(line, 1, line, 3),
              options: ModelDecorationOptions(
                description: '$line',
                className: 'c',
                inlineClassName: 'i$line',
              ),
            ),
        ]);
        viewModel
          ..setSelections('test', const [Selection(2, 1, 2, 2)])
          ..changeWhitespace(
            (accessor) => accessor.insertWhitespace(
              3,
              ordinal: 0,
              height: 10,
              minWidth: 0,
            ),
          )
          // The first line and a part of the second are above the view.
          ..viewLayout.setScrollPosition(.immediate, scrollTop: 20);
        final data = createData(viewModel);
        expect(data.startLineNumber, 2);
        expect(data.endLineNumber, 6);
        // The second line of a wrapped one starts behind its indentation.
        expect(data.visibleRange, const Range(2, 3, 6, 7));
        expect(data.lines.relativeVerticalOffset.first, 19);
        expect(data.selections, viewModel.selections);
        expect(data.whitespaces.single.afterLineNumber, 3);
        for (var line = 2; line <= 6; line++) {
          expect(
            data.getViewLineRenderingData(line).line.content,
            viewModel.getLineContent(line),
          );
        }
        // The brackets of the last line are drawn in their colors.
        expect(
          [
            for (final decoration
                in data.getViewLineRenderingData(6).inlineDecorations)
              decoration.range,
          ],
          const [Range(6, 4, 6, 5), Range(6, 6, 6, 7)],
        );
        expect(
          data.getDecorationsInViewport().where(
            (decoration) =>
                decoration.options.description == 'BracketPairColorization',
          ),
          hasLength(2),
        );
        // Each line of the text has two in the view.
        expect(
          [
            for (var line = 2; line <= 6; line++)
              data.getViewLineContinuesWithWrappedLine(line),
          ],
          [false, true, false, true, false],
        );
        expect(
          [
            for (final decoration in data.getDecorationsInViewport())
              if (decoration.options.className != null)
                decoration.options.description,
          ],
          // Those of the whole text of each line, but not of line 20
          ['1', '3'],
        );
      },
    );
  });
}
