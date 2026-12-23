import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/mirror_text_model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_edit_source.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

// No upstream test covers these files on its own. The tests of the text model
// and of the line breaks use them.
void main() {
  group('LineInjectedText', () {
    LineInjectedText injected(int column, String content, {double? width}) =>
        LineInjectedText(
          ownerId: 0,
          lineNumber: 1,
          column: column,
          options: InjectedTextOptions(content: content, widthInEm: width),
          order: 0,
        );

    test('applyInjectedText', () {
      expect(LineInjectedText.applyInjectedText('abc', null), 'abc');
      expect(LineInjectedText.applyInjectedText('abc', []), 'abc');
      expect(
        LineInjectedText.applyInjectedText('abc', [
          injected(1, '<'),
          injected(2, 'x'),
          injected(2, 'y'),
          injected(4, '>'),
        ]),
        '<axybc>',
      );
      expect(
        LineInjectedText.applyInjectedText('abc', [injected(9, 'x')]),
        'abcx',
      );
    });

    test('getFixedWidthInjectedTextRanges', () {
      final ranges = LineInjectedText.getFixedWidthInjectedTextRanges([
        injected(1, 'ab'),
        injected(3, '', width: 0.5),
        injected(3, 'c', width: 2),
      ]);
      expect(ranges.map((r) => (r.startOffset, r.endOffset, r.widthInEm)), [
        (4, 4, 0.5),
        (4, 5, 2.0),
      ]);
      expect(LineInjectedText.getFixedWidthInjectedTextRanges(null), isEmpty);
    });

    test('fromDecorations sorts and keeps the order of equal ones', () {
      ModelDecoration decoration(int id, Range range, {bool isAfter = false}) {
        final text = InjectedTextOptions(content: '$id');
        return ModelDecoration(
          id: '$id',
          ownerId: id,
          range: range,
          options: ModelDecorationOptions(
            description: 'test',
            before: isAfter ? null : text,
            after: isAfter ? text : null,
          ),
        );
      }

      // Enough for List.sort to change the order of equal ones
      final many = [
        for (var i = 10; i < 60; i++) decoration(i, const Range(3, 1, 3, 1)),
      ];
      final result = LineInjectedText.fromDecorations([
        ...many,
        decoration(1, const Range(1, 1, 1, 2), isAfter: true),
        decoration(2, const Range(1, 2, 1, 2)),
        decoration(3, const Range(1, 1, 2, 1)),
      ]);
      expect(result.map((text) => text.ownerId), [
        3,
        2,
        1,
        for (var i = 10; i < 60; i++) i,
      ]);
    });

    test('withText keeps the other options', () {
      const marker = 'marker';
      final tokens = TokenArray([]);
      final changed = LineInjectedText(
        ownerId: 1,
        lineNumber: 2,
        column: 3,
        options: InjectedTextOptions(
          content: 'a',
          tokens: tokens,
          inlineClassName: 'b',
          inlineClassNameAffectsLetterSpacing: true,
          widthInEm: 4,
          attachedData: marker,
          cursorStops: .left,
        ),
        order: 1,
      ).withText('new');
      expect(changed.ownerId, 1);
      expect(changed.lineNumber, 2);
      expect(changed.column, 3);
      expect(changed.order, 1);
      expect(changed.options.content, 'new');
      expect(changed.options.tokens, same(tokens));
      expect(changed.options.inlineClassName, 'b');
      expect(changed.options.inlineClassNameAffectsLetterSpacing, isTrue);
      expect(changed.options.widthInEm, 4);
      expect(changed.options.attachedData, marker);
      expect(changed.options.cursorStops, InjectedTextCursorStops.left);
    });
  });

  test('InternalModelContentChangeEvent.merge', () {
    InternalModelContentChangeEvent event(
      int versionId, {
      bool flag = false,
      bool isEolChange = false,
    }) => InternalModelContentChangeEvent(
      ModelRawContentChangedEvent(
        changes: [
          ModelRawLineChanged(
            lineNumber: versionId,
            lineNumberPostEdit: versionId,
          ),
        ],
        versionId: versionId,
        isUndoing: flag,
        isRedoing: flag,
      )..resultingSelection = [const Selection(1, 1, 1, 1)],
      ModelContentChangedEvent(
        changes: [
          ModelContentChange(
            range: const Range(1, 1, 1, 1),
            rangeOffset: versionId,
            rangeLength: 0,
            text: '',
          ),
        ],
        eol: '$versionId',
        versionId: versionId,
        isUndoing: flag,
        isRedoing: flag,
        isFlush: flag,
        isEolChange: isEolChange,
        detailedReasons: [TextModelEditSource.setValue],
        detailedReasonsChangeLengths: [versionId],
      ),
    );

    final merged = event(1, flag: true, isEolChange: true).merge(event(2));
    final raw = merged.rawContentChangedEvent;
    expect(raw.changes, hasLength(2));
    expect(raw.versionId, 2);
    expect(raw.isUndoing && raw.isRedoing, isTrue);
    expect(raw.resultingSelection, isNull);
    expect(raw.containsEvent<ModelRawLineChanged>(), isTrue);
    expect(raw.containsEvent<ModelRawFlush>(), isFalse);

    final change = merged.contentChangedEvent;
    expect(change.changes.map((change) => change.rangeOffset), [1, 2]);
    expect(change.eol, '2');
    expect(change.versionId, 2);
    expect(change.isUndoing && change.isRedoing && change.isFlush, isTrue);
    // Only if both are
    expect(change.isEolChange, isFalse);
    expect(change.detailedReasons, hasLength(2));
    expect(change.detailedReasonsChangeLengths, [1, 2]);

    final eol = event(1, isEolChange: true).merge(event(2, isEolChange: true));
    expect(eol.contentChangedEvent.isEolChange, isTrue);
    expect(eol.contentChangedEvent.isFlush, isFalse);
  });

  test('ModelRawLinesInserted', () {
    const inserted = ModelRawLinesInserted(
      fromLineNumber: 3,
      fromLineNumberPostEdit: 5,
      count: 2,
    );
    expect(inserted.toLineNumber, 4);
    expect(inserted.toLineNumberPostEdit, 6);
  });

  test('ModelLineHeightChangedEvent.affects', () {
    const event = ModelLineHeightChangedEvent([
      ModelLineHeightChanged(
        ownerId: 0,
        decorationId: '',
        lineNumber: 3,
        lineHeightMultiplier: 2,
      ),
    ]);
    expect(event.affects(const Range(1, 1, 2, 1)), isFalse);
    expect(event.affects(const Range(1, 1, 3, 1)), isTrue);
    expect(event.affects(const Range(3, 1, 4, 1)), isTrue);
    expect(event.affects(const Range(4, 1, 5, 1)), isFalse);
  });
}
