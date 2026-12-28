/// What the scenarios of the cursor stand on. `parity/upstream/cursorSetup.ts`
/// has the same.
library;

import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

/// The [selections] in the order of their starts, with one in place of those
/// that overlap.
///
/// `cut` of upstream compares a start with an end. For other lists the result
/// depends on the version of V8.
List<Selection> mergeOverlapping(List<Selection> selections) {
  final sorted = [...selections]..sort(Range.compareRangesUsingStarts);
  final merged = <Selection>[];
  for (final next in sorted) {
    if (merged.lastOrNull case final last?
        when next.startPosition.isBefore(last.endPosition)) {
      merged.last = .fromPositions(
        last.startPosition,
        last.plusRange(next).endPosition,
      );
    } else {
      merged.add(next);
    }
  }
  return merged;
}

/// Creates a model in the first of [languages], whose numbers in the tokens start
/// at 1.
TextModel createModel(
  String text,
  ILanguageConfigurationService configurations, {
  int tabSize = 4,
  int? indentSize,
  bool insertSpaces = true,
  List<String> languages = const ['plaintext'],
}) {
  final services = _Services(languages);
  return TextModel(
    source: createTextBufferFactory(text),
    languageId: languages.first,
    creationOptions: TextModelCreationOptions(
      tabSize: tabSize,
      indentSize: indentSize == null ? .tabSize : .new(indentSize),
      insertSpaces: insertSpaces,
      detectIndentation: false,
      trimAutoWhitespace: true,
      defaultEol: .lf,
      isForSimpleWidget: false,
      largeFileOptimizations: true,
      bracketPairColorizationOptions: const (
        enabled: false,
        independentColorPoolPerBracketType: false,
      ),
    ),
    undoRedoService: UndoRedoService(services, services),
    languageService: services,
    languageConfigurationService: configurations,
  );
}

FontInfo createFontInfo(
  int lineHeight, {
  String family = 'mockFont',
  String weight = 'normal',
  double size = 14,
}) => FontInfo(
  pixelRatio: 1,
  fontFamily: family,
  fontWeight: weight,
  fontSize: size,
  fontFeatureSettings: '"liga" off, "calt" off',
  fontVariationSettings: 'normal',
  lineHeight: lineHeight,
  letterSpacing: 1.5,
  isMonospace: true,
  typicalHalfwidthCharacterWidth: 10,
  typicalFullwidthCharacterWidth: 20,
  canUseHalfwidthRightwardsArrow: true,
  spaceWidth: 10,
  middotWidth: 10,
  wsmiddotWidth: 10,
  maxDigitWidth: 10,
  isTrusted: true,
);

ComputedEditorOptions computeOptions(
  Map<String, Object?> settings, {
  double height = 100,
  int lineHeight = 19,
  bool emptySelectionClipboard = true,
  FontInfo? fontInfo,
}) => EditorOptions.fromJson(settings).validate().compute(
  EnvironmentalOptions(
    outerWidth: 100,
    outerHeight: height,
    fontInfo: fontInfo ?? createFontInfo(lineHeight),
    emptySelectionClipboard: emptySelectionClipboard,
  ),
);

class _Services(final List<String> _languages)
    implements
        IDialogService,
        INotificationService,
        ILanguageService,
        ILanguageIdCodec {
  @override
  ILanguageIdCodec get languageIdCodec => this;

  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(_languages.indexOf(languageId) + 1);

  @override
  String decodeLanguageId(LanguageId languageId) =>
      languageId.value == 0 ? 'null' : _languages[languageId.value - 1];

  @override
  void requestRichLanguageFeatures(String languageId) {}

  @override
  void error(Object error) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Gives all languages the same configuration.
class Configurations(LanguageConfiguration configuration)
    implements ILanguageConfigurationService {
  final _resolved = ResolvedLanguageConfiguration('plaintext', configuration);

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => .none;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _resolved;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Shows at most [width] characters of the text in a line, and indents the
/// lines that go on by [_indent] columns, which belong to no position.
///
/// With [_hasInjectedText] some places behave as text that is not in the model:
/// a position in it moves to its start or its end, and one near the start of
/// some lines to the line before. No text is there, only [normalizePosition]
/// knows of it.
class WrappedView(
  final ITextModel _model,
  var int width,
  final int _indent, {
  final bool _hasInjectedText = false,
}) implements ICursorSimpleModel, ICoordinatesConverter {
  /// The line of the text and the offsets in it of each line of the view.
  List<(int, int, int)> _lines = [];

  this {
    update();
  }

  /// Has to be called after each edit.
  void update() {
    _lines = [];
    for (var line = 1; line <= _model.lineCount; line++) {
      final text = _model.getLineContent(line);
      var start = 0;
      do {
        var end = math.min(text.length, start + width);
        // Keeps the two halves of a character together.
        if (end < text.length && (text.codeUnitAt(end) & 0xfc00) == 0xdc00) {
          end++;
        }
        _lines.add((line, start, end));
        start = end;
      } while (start < text.length);
    }
  }

  int _indentOf(int lineNumber) => _lines[lineNumber - 1].$2 == 0 ? 0 : _indent;

  bool _continues(int lineNumber) =>
      lineNumber < _lines.length &&
      _lines[lineNumber].$1 == _lines[lineNumber - 1].$1;

  @override
  int get lineCount => _lines.length;

  @override
  String getLineContent(int lineNumber) {
    final (line, start, end) = _lines[lineNumber - 1];
    return ' ' * _indentOf(lineNumber) +
        _model.getLineContent(line).substring(start, end);
  }

  @override
  int getLineMinColumn(int lineNumber) => _indentOf(lineNumber) + 1;

  @override
  int getLineMaxColumn(int lineNumber) => getLineContent(lineNumber).length + 1;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      getLineContent(lineNumber).indexOf(RegExp(r'[^ \t]')) + 1;

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) {
    final text = getLineContent(lineNumber);
    final last = text.lastIndexOf(RegExp(r'[^ \t]'));
    return last == -1 ? 0 : last + 2;
  }

  Position _clip(Position position) {
    final line = position.lineNumber.clamp(1, _lines.length);
    return Position(
      line,
      position.column.clamp(getLineMinColumn(line), getLineMaxColumn(line)),
    );
  }

  @override
  Position normalizePosition(Position position, PositionAffinity affinity) {
    final Position(lineNumber: line, :column) = position;
    if (_hasInjectedText && line <= _lines.length) {
      final toRight = affinity == .right || affinity == .rightOfInjectedText;
      final end = getLineMaxColumn(line);
      if (line % 5 == 4 && column <= 3) {
        return toRight
            ? Position(line, math.min(3, end))
            : Position(line - 1, getLineMaxColumn(line - 1));
      }
      final from = 1 + (line * 5 + 1) % 4;
      final to = from + 1 + line % 3;
      if (to <= end && column >= from && column <= to) {
        final stays = affinity == .none && column == to;
        return Position(line, toRight || stays ? to : from);
      }
    }
    if (affinity == .left &&
        _indentOf(line) + 1 == column &&
        _lines[line - 1].$2 > 0) {
      return Position(line - 1, getLineMaxColumn(line - 1));
    }
    if (affinity == .right &&
        column == getLineMaxColumn(line) &&
        _continues(line)) {
      return Position(line + 1, getLineMinColumn(line + 1));
    }
    return position;
  }

  @override
  int getLineIndentColumn(int lineNumber) => _lines[lineNumber - 1].$2 == 0
      ? _model.getLineIndentColumn(_lines[lineNumber - 1].$1)
      : 0;

  @override
  Position convertViewPositionToModelPosition(Position viewPosition) {
    final position = _clip(viewPosition);
    final (line, start, _) = _lines[position.lineNumber - 1];
    return _model.validatePosition(
      Position(line, start + position.column - _indentOf(position.lineNumber)),
    );
  }

  @override
  Range convertViewRangeToModelRange(Range viewRange) => Range.fromPositions(
    convertViewPositionToModelPosition(viewRange.startPosition),
    convertViewPositionToModelPosition(viewRange.endPosition),
  );

  @override
  Position validateViewPosition(
    Position viewPosition,
    Position expectedModelPosition,
  ) {
    final position = _clip(viewPosition);
    return convertViewPositionToModelPosition(position) == expectedModelPosition
        ? position
        : convertModelPositionToViewPosition(expectedModelPosition);
  }

  @override
  Range validateViewRange(Range viewRange, Range expectedModelRange) =>
      Range.fromPositions(
        validateViewPosition(
          viewRange.startPosition,
          expectedModelRange.startPosition,
        ),
        validateViewPosition(
          viewRange.endPosition,
          expectedModelRange.endPosition,
        ),
      );

  @override
  Position convertModelPositionToViewPosition(
    Position modelPosition, {
    PositionAffinity? affinity,
    bool allowZeroLineNumber = false,
    bool belowHiddenRanges = false,
  }) {
    final position = _model.validatePosition(modelPosition);
    final offset = position.column - 1;
    var i = _lines.indexWhere(((int, int, int) line) {
      return line.$1 == position.lineNumber;
    });
    while (_continues(i + 1) &&
        (offset > _lines[i].$3 ||
            offset == _lines[i].$3 && affinity != .left)) {
      i++;
    }
    return Position(i + 1, offset - _lines[i].$2 + _indentOf(i + 1) + 1);
  }

  @override
  Range convertModelRangeToViewRange(
    Range modelRange, {
    PositionAffinity? affinity,
  }) => Range.fromPositions(
    convertModelPositionToViewPosition(modelRange.startPosition),
    convertModelPositionToViewPosition(modelRange.endPosition),
  );

  @override
  bool modelPositionIsVisible(Position modelPosition) => true;

  @override
  int getModelLineViewLineCount(int modelLineNumber) =>
      _lines.where((line) => line.$1 == modelLineNumber).length;

  @override
  int getViewLineNumberOfModelPosition(int modelLineNumber, int modelColumn) =>
      convertModelPositionToViewPosition(Position(modelLineNumber, modelColumn))
          .lineNumber;
}

/// An editor whose options do not change, and which nobody sees.
ViewContext createViewContext(
  TextModel model,
  Map<String, Object?> settings,
  ILanguageConfigurationService configurations, {
  double height = 100,
  FontInfo? fontInfo,
}) => createViewContextWith(
  model,
  _Configuration(computeOptions(settings, height: height, fontInfo: fontInfo)),
  configurations,
);

/// The same for options that can change.
ViewContext createViewContextWith(
  TextModel model,
  IEditorConfiguration configuration,
  ILanguageConfigurationService configurations,
) {
  final lineBreaks = MonospaceLineBreaksComputerFactory.fromOptions(
    configuration.options,
  );
  return ViewContext(
    configuration,
    const _Theme(),
    ViewModel(
      editorId: 1,
      configuration: configuration,
      model: model,
      advancedLineBreaksComputerFactory: lineBreaks,
      simpleLineBreaksComputerFactory: lineBreaks,
      scheduleAtNextAnimationFrame: (_) => throw StateError('No animation'),
      languageConfigurationService: configurations,
      themeService: const _Theme(),
      attachedView: const _AttachedView(),
    ),
  );
}

class const _Configuration(@override final ComputedEditorOptions options)
    implements IEditorConfiguration {
  @override
  Event<ConfigurationChangedEvent> get onDidChangeFast => .none;
  @override
  Event<ConfigurationChangedEvent> get onDidChange => .none;
  @override
  set modelLineCount(int value) {}
  @override
  set viewLineCount(int value) {}
  @override
  set glyphMarginDecorationLaneCount(int value) {}
  @override
  void dispose() {}
}

class const _Theme() implements IColorTheme, IThemeService {
  @override
  EditorColorScheme get type => .dark;
  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) => null;
  @override
  bool defines(ThemeColor color) => false;
  @override
  IColorTheme get colorTheme => this;
  @override
  Event<IColorTheme> get onDidColorThemeChange => .none;
}

class const _AttachedView() implements IAttachedView {
  @override
  void setVisibleLines(
    List<({int startLineNumber, int endLineNumber})> visibleLines, {
    required bool stabilized,
  }) {}
}
