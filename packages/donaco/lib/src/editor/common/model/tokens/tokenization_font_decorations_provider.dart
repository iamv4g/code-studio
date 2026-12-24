import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../core/position.dart';
import '../../core/range.dart';
import '../../core/ranges/offset_range.dart';
import '../../languages/supports/tokenization.dart';
import '../../model.dart';
import '../../text_model_events.dart';
import '../decoration_provider.dart';
import '../text_model.dart';
import '../text_model_string_edit.dart';
import 'annotations.dart';
import 'tokenization_text_model_part.dart';

/// The font of a token as a decoration.
class _FontTokenAnnotation({
  required final String decorationId,
  required final FontTokenOption _font,
}) {
  final bool affectsFont =
      (_font.fontFamily ?? '').isNotEmpty ||
      (_font.fontSizeMultiplier ?? 0) != 0;

  late final options = ModelDecorationOptions(
    description: 'FontOptionDecoration',
    inlineClassName: classNameForFontTokenDecorations(
      _font.fontFamily ?? '',
      _font.fontSizeMultiplier ?? 0,
    ),
    lineHeight: _font.lineHeightMultiplier,
    affectsFont: affectsFont,
  );
}

/// Turns the fonts that the tokenizer gives to tokens into decorations.
class TokenizationFontDecorationProvider(
  final ITextModel _textModel,
  TokenizationTextModelPart tokenization,
) extends Disposable implements IDecorationProvider {
  this {
    registerDisposable(_onDidChangeLineHeight);
    registerDisposable(_onDidChangeFont);
    registerDisposable(
      tokenization.onDidChangeFontTokens.listen(
        (event) => _handleDidChangeFontTokens(event.changes),
      ),
    );
  }

  static int _decorationCount = 0;

  final _onDidChangeLineHeight = Emitter<List<LineHeightChangingDecoration>>();
  Event<List<LineHeightChangingDecoration>> get onDidChangeLineHeight =>
      _onDidChangeLineHeight.event;

  final _onDidChangeFont = Emitter<List<LineFontChangingDecoration>>();
  Event<List<LineFontChangingDecoration>> get onDidChangeFont =>
      _onDidChangeFont.event;

  final _fonts = AnnotatedString<_FontTokenAnnotation>();

  void _handleDidChangeFontTokens(FontTokensUpdate changes) {
    final linesChanged = <int>{};
    final annotations = <Annotation<_FontTokenAnnotation?>>[];
    final lineHeights = <LineHeightChangingDecoration>[];
    final lineFonts = <LineFontChangingDecoration>[];

    for (final Annotation(:range, annotation: font) in changes.annotations) {
      final lineNumber = _textModel.getPositionAt(range.start).lineNumber;

      if (font == null) {
        annotations.add(Annotation(range, null));
      } else {
        final decorationId = 'tokenization-font-decoration-$_decorationCount';
        _decorationCount++;
        annotations.add(
          Annotation(
            range,
            _FontTokenAnnotation(decorationId: decorationId, font: font),
          ),
        );
        if (font.lineHeightMultiplier case final height? when height != 0) {
          lineHeights.add(_lineHeight(decorationId, lineNumber, height));
        }
        lineFonts.add(_lineFont(decorationId, lineNumber));
      }

      if (linesChanged.add(lineNumber)) {
        // Signal the removal of the font tokenization decorations on the line
        // number
        final line = OffsetRange(
          _textModel.getOffsetAt(Position(lineNumber, 1)),
          _textModel.getOffsetAt(
            Position(lineNumber, _textModel.getLineMaxColumn(lineNumber)),
          ),
        );
        for (final Annotation(annotation: _FontTokenAnnotation(:decorationId))
            in _fonts.getAnnotationsIntersecting(line)) {
          lineHeights.add(_lineHeight(decorationId, lineNumber, null));
          lineFonts.add(_lineFont(decorationId, lineNumber));
        }
      }
    }

    _fonts.setAnnotations(AnnotationsUpdate(annotations));
    _onDidChangeLineHeight.fire(lineHeights);
    _onDidChangeFont.fire(lineFonts);
  }

  void handleDidChangeContent(ModelContentChangedEvent event) {
    if (_fonts.isEmpty) {
      return;
    }
    final deleted = _fonts.applyEdit(event.changes.toStringEdit());
    if (deleted.isEmpty) {
      return;
    }
    // We should fire line and font change events if decorations have been added
    // or removed
    // No decorations are added on edit, but they can be removed
    final decorations = [
      for (final Annotation(:range, :annotation) in deleted)
        (
          annotation.decorationId,
          _textModel.getPositionAt(range.start).lineNumber,
        ),
    ];
    _onDidChangeLineHeight.fire([
      for (final (id, lineNumber) in decorations)
        _lineHeight(id, lineNumber, null),
    ]);
    _onDidChangeFont.fire([
      for (final (id, lineNumber) in decorations) _lineFont(id, lineNumber),
    ]);
  }

  static LineHeightChangingDecoration _lineHeight(
    String decorationId,
    int lineNumber,
    double? lineHeight,
  ) => LineHeightChangingDecoration(
    ownerId: 0,
    decorationId: decorationId,
    lineNumber: lineNumber,
    lineHeight: lineHeight,
  );

  static LineFontChangingDecoration _lineFont(
    String decorationId,
    int lineNumber,
  ) => LineFontChangingDecoration(
    ownerId: 0,
    decorationId: decorationId,
    lineNumber: lineNumber,
  );

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
  }) {
    if (_fonts.isEmpty) {
      return const [];
    }
    final offsets = OffsetRange(
      _textModel.getOffsetAt(range.startPosition),
      _textModel.getOffsetAt(range.endPosition),
    );
    return [
      for (final Annotation(:range, :annotation)
          in _fonts.getAnnotationsIntersecting(offsets))
        if (!(annotation.affectsFont && filterFontDecorations))
          ModelDecoration(
            id: annotation.decorationId,
            ownerId: 0,
            range: Range.fromPositions(
              _textModel.getPositionAt(range.start),
              _textModel.getPositionAt(range.endExclusive),
            ),
            options: annotation.options,
          ),
    ];
  }

  @override
  List<ModelDecoration> getAllDecorations({
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  }) => _fonts.isEmpty
      ? const []
      : getDecorationsInRange(
          _textModel.fullModelRange,
          filterFontDecorations: filterFontDecorations,
        );
}
