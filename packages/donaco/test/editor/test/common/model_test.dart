import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages/supports/language_brackets_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart';
import 'package:donaco/src/editor/common/model/decoration_provider.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/text_model_part.dart';
import 'package:donaco/src/editor/common/text_model_bracket_pairs.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../../../base/test/common/utils.dart';

// No upstream test covers these types on their own. The tests of the text
// model use them.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  TextModelResolvedOptions options({
    int tabSize = 4,
    IndentSize indentSize = .tabSize,
    bool insertSpaces = true,
    DefaultEndOfLine defaultEol = .lf,
    bool trimAutoWhitespace = true,
    bool brackets = true,
  }) => TextModelResolvedOptions(
    tabSize: tabSize,
    indentSize: indentSize,
    insertSpaces: insertSpaces,
    defaultEol: defaultEol,
    trimAutoWhitespace: trimAutoWhitespace,
    bracketPairColorizationOptions: (
      enabled: brackets,
      independentColorPoolPerBracketType: false,
    ),
  );

  test('OverviewRulerLane has a bit for each lane, as upstream', () {
    expect(OverviewRulerLane.left.value, 1);
    expect(OverviewRulerLane.center.value, 2);
    expect(OverviewRulerLane.right.value, 4);
    expect(OverviewRulerLane.full.value, 7);
  });

  test('kFirstLineDetectionLengthLimit is that of upstream', () {
    expect(kFirstLineDetectionLengthLimit, 1000);
  });

  test('TextModelResolvedOptions makes sizes at least 1', () {
    expect(options(tabSize: 0).tabSize, 1);
    expect(options(tabSize: 0).indentSize, 1);
    expect(options(indentSize: const IndentSize(-3)).indentSize, 1);
    expect(options(indentSize: const IndentSize(2)).indentSize, 2);
    expect(options(tabSize: 3).indentSize, 3);
    expect(options(tabSize: 3).originalIndentSize, IndentSize.tabSize);
    expect('${IndentSize.tabSize} ${const IndentSize(2)}', 'tabSize 2');
  });

  test('TextModelResolvedOptions is a value', () {
    expect(options(), options());
    expect(options().hashCode, options().hashCode);
    for (final other in [
      options(tabSize: 3),
      // The same size, which does not follow the tab
      options(indentSize: const IndentSize(4)),
      options(insertSpaces: false),
      options(defaultEol: .crlf),
      options(trimAutoWhitespace: false),
      options(brackets: false),
    ]) {
      expect(other, isNot(options()));
    }
    final event = options().createChangeEvent(
      options(indentSize: const IndentSize(4), insertSpaces: false),
    );
    expect(event.tabSize, isFalse);
    expect(event.indentSize, isFalse);
    expect(event.insertSpaces, isTrue);
    expect(event.trimAutoWhitespace, isFalse);
  });

  test('ModelDecorationOptions without options', () {
    final options = ModelDecorationOptions.empty;
    expect(
      options.stickiness,
      TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
    );
    expect([
      options.shouldFillLineOnLineBreak,
      options.blockIsAfterEnd,
      options.blockDoesNotCollapse,
      options.isWholeLine,
      options.showIfCollapsed,
      options.collapseOnReplaceEdit,
      options.affectsFont,
      options.inlineClassNameAffectsLetterSpacing,
      options.hideInCommentTokens,
      options.hideInStringTokens,
    ], everyElement(isFalse));
    expect(options.zIndex, 0);
    expect([
      options.glyphMargin,
      options.lineHeight,
      options.textDirection,
    ], everyElement(isNull));
  });

  test('affectsFont can be given without an option of a font', () {
    ModelDecorationOptions options({bool affectsFont = false, String? size}) =>
        ModelDecorationOptions(
          description: 'test',
          inlineClassName: 'font',
          affectsFont: affectsFont,
          fontSize: size,
        );
    expect(options().affectsFont, isFalse);
    expect(options(affectsFont: true).affectsFont, isTrue);
    expect(options(size: '2em').affectsFont, isTrue);
  });

  test('ModelDecorationOptions keeps what it does not change', () {
    final tokens = TokenArray([]);
    const message = [MarkdownString('a')];
    const color = ThemeDecorationColor(ThemeColor('red'));
    const overviewRuler = ModelDecorationOverviewRulerOptions(color: color);
    const minimap = ModelDecorationMinimapOptions(
      color: color,
      position: .gutter,
    );
    final options = ModelDecorationOptions(
      description: 'test',
      blockPadding: (top: 1, right: 2, bottom: 3, left: 4),
      hoverMessage: message,
      hoverMessageCopyContent: 'copy',
      glyphMarginHoverMessage: message,
      lineNumberHoverMessage: message,
      overviewRuler: overviewRuler,
      minimap: minimap,
      // Upstream encodes it for HTML, which is the task of a view here.
      linesDecorationsTooltip: '<b>',
      after: InjectedTextOptions(
        content: 'x',
        tokens: tokens,
        attachedData: message,
        widthInEm: .nan,
      ),
      before: const InjectedTextOptions(content: '', widthInEm: .infinity),
    );
    expect(options.description, 'test');
    expect(options.blockPadding, (top: 1, right: 2, bottom: 3, left: 4));
    expect(options.hoverMessage, message);
    expect(options.hoverMessageCopyContent, 'copy');
    expect(options.glyphMarginHoverMessage, message);
    expect(options.lineNumberHoverMessage, message);
    expect(options.overviewRuler, overviewRuler);
    expect(overviewRuler.position, OverviewRulerLane.center);
    expect(options.minimap, minimap);
    expect(options.linesDecorationsTooltip, '<b>');
    expect(options.after!.attachedData, message);
    expect(options.after!.tokens, same(tokens));
    expect(options.after!.widthInEm, isNull);
    expect(options.after!.inlineClassNameAffectsLetterSpacing, isFalse);
    expect(options.before!.widthInEm, isNull);
  });

  test('DecorationColor is a value', () {
    const theme = ThemeDecorationColor(ThemeColor('red'));
    final fixed = FixedDecorationColor(EditorColor.red);
    expect(theme, ThemeDecorationColor(ThemeColor(['r', 'ed'].join())));
    expect(
      theme.hashCode,
      ThemeDecorationColor(ThemeColor(['r', 'ed'].join())).hashCode,
    );
    expect(theme, isNot(const ThemeDecorationColor(ThemeColor('blue'))));
    expect(fixed, FixedDecorationColor(EditorColor(EditorColor.red.rgba)));
    expect(
      fixed.hashCode,
      FixedDecorationColor(EditorColor(EditorColor.red.rgba)).hashCode,
    );
    expect(fixed, isNot(FixedDecorationColor(EditorColor.blue)));
    expect(fixed, isNot(theme));
  });

  test('shouldSynchronizeModel', () {
    bool check({bool isLarge = false, bool isSimple = false}) =>
        shouldSynchronizeModel(_Model(isLarge: isLarge, isSimple: isSimple));
    expect(check(), isTrue);
    expect(check(isLarge: true), isFalse);
    expect(check(isSimple: true), isFalse);
  });

  test('the changes of a line by one decoration have one key', () {
    LineHeightChangingDecoration change(double? height, {int line = 1}) =>
        LineHeightChangingDecoration(
          ownerId: 1,
          decorationId: 'a',
          lineNumber: line,
          lineHeight: height,
        );
    expect(change(2).key, change(null).key);
    expect(change(2).key, isNot(change(2, line: 2).key));
    expect(
      const LineFontChangingDecoration(
        ownerId: 1,
        decorationId: 'a',
        lineNumber: 1,
      ).key,
      change(2).key,
    );
  });

  test('TextModelPart cannot be used after it was disposed', () {
    final part = _Part()..check();
    part.dispose();
    expect(part.check, throwsStateError);
  });

  test('BracketPairInfo gives the kinds of its brackets', () {
    final brackets = LanguageBracketsConfiguration(
      'test',
      const .new(brackets: [(open: '{', close: '}')]),
    );
    BracketAstNode node(BracketKind? kind) =>
        BracketAstNode(const .new(0, 1), kind!, .empty);
    BracketPairInfo info({required bool isClosed}) => BracketPairInfo(
      range: const Range(1, 1, 1, 3),
      openingBracketRange: const Range(1, 1, 1, 2),
      closingBracketRange: null,
      nestingLevel: 0,
      nestingLevelOfEqualBracketType: 0,
      bracketPairNode: PairAstNode(
        node(brackets.getOpeningBracketInfo('{')),
        null,
        isClosed ? node(brackets.getClosingBracketInfo('}')) : null,
      ),
    );
    expect(info(isClosed: true).openingBracketInfo.bracketText, '{');
    expect(info(isClosed: true).closingBracketInfo!.bracketText, '}');
    expect(info(isClosed: false).closingBracketInfo, isNull);
  });
}

class _Model({required final bool isLarge, required final bool isSimple})
    implements ITextModel {
  @override
  bool get isTooLargeForSyncing => isLarge;

  @override
  bool get isForSimpleWidget => isSimple;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Part() extends TextModelPart {
  void check() => assertNotDisposed();
}
