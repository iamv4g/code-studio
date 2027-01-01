import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/languages.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers the options of `editorOptions.ts` that are ported, also with values
/// that are not valid, and `CursorConfiguration` of `cursorCommon.ts`.
///
/// It leaves out the options that the port does not have yet.
class CursorConfigurationScenario extends Scenario {
  const CursorConfigurationScenario();

  static final _settable = [
    for (final option in EditorOption.values)
      if (!option.isComputed) option.name,
  ];

  static const _values = <Object?>[
    ...[null, true, false, 0, 1, -1, 3.7, 99999, 100001, 1e12, ''],
    ...['true', 'false', '7', ' 12px', '-4', '0x10', '1e3', 'x', '.,;'],
    ...['always', 'languageDefined', 'beforeWhitespace', 'never', 'auto'],
    ...['quotes', 'brackets', 'none', 'keep', 'advanced', 'full', 'spread'],
    ...['always', 'never', 'brackets', 'keep', 'none', 'beforeWhitespace'],
    ...[
      'vi',
      'ja',
      <Object?>[],
      <Object?>['vi', 1, 'not a locale', 'ja'],
    ],
    <Object?>['ja'],
    ...[
      {'enabled': false, 'size': 'fit', 'maxColumn': 60},
      {'top': 7, 'horizontal': 'hidden', 'scale': 2},
      [
        80,
        {'column': 7.9, 'color': '#123456'},
        {'column': 80, 'color': '#abcdef80'},
        {'color': 'x'},
        'x',
        null,
        -3,
        10001,
      ],
      {'bracketPairs': 'active', 'bracketPairsHorizontal': true},
      {'bracketPairs': true, 'highlightActiveIndentation': 'always'},
      {'indentation': false, 'highlightActiveBracketPair': 'false'},
      {'ignoreHorizontalScrollbarInContentHeight': true},
      {'maxLineCount': 7, 'defaultModel': 'indentationModel'},
      {'maxLineCount': 21, 'scrollWithEditor': false},
      {'maxLineCount': 0, 'defaultModel': 'foldingProviderModel'},
      {'top': 'x', 'bottom': -1, 'verticalHasArrows': 'true', 'arrowSize': 4},
      {'vertical': 'visible', 'verticalSliderSize': 3, 'useShadows': false},
      {'horizontalSliderSize': 'x', 'horizontalScrollbarSize': 1001},
      {'handleMouseWheel': 0, 'alwaysConsumeMouseWheel': '', 'scrollByPage': 1},
      {'horizontalHasArrows': true, 'horizontalSliderSize': -1},
    ],
    ...['wordWrapColumn', 'bounded', 'inherit', 'off', 'on', 'relative', '2ch'],
    ...['editable', 'twoCells', 'same', 'indent', 'deepIndent'],
    ...['all', 'font', 'svg', 'boundary', 'selection', 'trailing', 'default'],
  ];

  static const _pairs = [
    ('(', ')'),
    ('{', '}'),
    ('"', '"'),
    ("'", "'"),
    ('begin', 'end'),
    ('😀', 'é'),
  ];

  static const _characters = [' ', '\t', ')', ';', 'a', '"', '😀', '', '}'];

  @override
  String get name => 'cursorConfiguration';

  @override
  Object? generate(Rng rng) {
    Map<String, Object?> settings(int from) => {
      for (final name in _settable)
        if (rng.below(from) == 0) name: _values[rng.below(_values.length)],
    };
    List<Object?>? pairs() => rng.below(3) == 0
        ? null
        : [
            for (final (open, close) in _pairs)
              if (rng.below(2) == 0) [open, close],
          ];
    return {
      'before': settings(3),
      'after': settings(12),
      'heights': [
        for (var i = 0, height = rng.below(300); i < 2; i++)
          height + rng.below(3) * rng.below(20) / 10,
      ],
      'lineHeights': [
        for (var i = 0; i < 2; i++) rng.below(6) == 0 ? 8 + rng.below(30) : 19,
      ],
      'clipboard': rng.below(4) > 0,
      'tabSize': 1 + rng.below(8),
      'indentSize': rng.below(2) == 0 ? null : 1 + rng.below(8),
      'insertSpaces': rng.below(2) == 0,
      'brackets': pairs(),
      'surrounding': pairs(),
      'autoCloseBefore': rng.below(2) == 0 ? null : ' a;',
      'blockComment': rng.below(2) == 0,
      'indentation': [
        for (var i = rng.below(6); i > 0; i--)
          const [' ', '  ', '\t', 'a'][rng.below(4)],
      ].join(),
      'line': [
        for (var i = 1 + rng.below(8); i > 0; i--)
          const ['(', ')', '{', '}', 'end', 'begin', ' ', 'x'][rng.below(8)],
      ].join(),
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<(String, String)>? pairs(String name) => [
      for (final pair in input[name] as List<Object?>? ?? const [])
        if (pair case [final String open, final String close]) (open, close),
    ];
    final previous = WordCharacterClassifier.createSegmenter;
    // Upstream asks `Intl.Segmenter`, which knows these two.
    WordCharacterClassifier.createSegmenter = (locales) =>
        const ['vi', 'ja'].contains(locales.single) ? (_) => const [] : null;
    try {
      ComputedEditorOptions compute(Map<String, Object?> settings, int i) =>
          computeOptions(
            settings,
            height: ((input['heights']! as List<Object?>)[i]! as num)
                .toDouble(),
            lineHeight: (input['lineHeights']! as List<Object?>)[i]! as int,
            emptySelectionClipboard: input['clipboard']! as bool,
          );
      final before = input['before']! as Map<String, Object?>;
      final options = compute(before, 0);
      final changed = compute({
        ...before,
        ...input['after']! as Map<String, Object?>,
      }, 1);
      final event = changed.changesFrom(options);

      final configurations = Configurations(
        LanguageConfiguration(
          comments: input['blockComment']! as bool
              ? const CommentRule(blockComment: (open: '/*', close: '*/'))
              : null,
          brackets: input['brackets'] == null
              ? null
              : [
                  for (final (open, close) in pairs('brackets')!)
                    (open: open, close: close),
                ],
          surroundingPairs: input['surrounding'] == null
              ? null
              : [
                  for (final (open, close) in pairs('surrounding')!)
                    AutoClosingPair(open: open, close: close),
                ],
          autoCloseBefore: input['autoCloseBefore'] as String?,
        ),
      );
      final model = createModel(
        input['line']! as String,
        configurations,
        tabSize: input['tabSize']! as int,
        indentSize: input['indentSize'] as int?,
        insertSpaces: input['insertSpaces']! as bool,
      );
      final config = CursorConfiguration(
        'plaintext',
        model.options,
        options,
        configurations,
      );
      final tokens = model.tokenization.getLineTokens(1);
      final layout = options.get(.layoutInfo);
      final font = options.get(.fontInfo);
      final result = [
        [
          for (final option in EditorOption.values)
            if (!option.isComputed) describeEditorOption(options, option),
        ],
        [layout.width, layout.height, font.lineHeight, font.fontFamily],
        [
          for (final option in EditorOption.values)
            event != null && event.hasChanged(option),
        ],
        event != null && CursorConfiguration.shouldRecreate(event),
        [
          for (final value in [
            config.readOnly,
            config.tabSize,
            config.indentSize,
            config.insertSpaces,
            config.stickyTabStops,
            config.pageSize,
            config.lineHeight,
            config.typicalHalfwidthCharacterWidth,
            config.useTabStops,
            config.trimWhitespaceOnDelete,
            config.wordSeparators,
            config.emptySelectionClipboard,
            config.multiCursorMergeOverlapping,
            config.multiCursorPaste,
            config.multiCursorLimit,
            config.autoClosingBrackets,
            config.autoClosingComments,
            config.autoClosingQuotes,
            config.autoClosingDelete,
            config.autoClosingOvertype,
            config.autoSurround,
            config.autoIndent,
            config.wordSegmenterLocales,
            config.overtypeOnPaste,
            config.blockCommentStartToken,
          ])
            _describe(value),
        ],
        [
          for (final MapEntry(:key, :value) in config.surroundingPairs.entries)
            [key, value],
        ],
        config.electricChars.toList(),
        [
          for (final character in _characters)
            [
              config.shouldAutoCloseBefore.quote(character),
              config.shouldAutoCloseBefore.bracket(character),
              config.shouldAutoCloseBefore.comment(character),
            ],
        ],
        config.normalizeIndentation(input['indentation']! as String),
        [
          for (final character in const [')', '}', 'd', 'x'])
            for (var column = 1; column <= model.getLineMaxColumn(1); column++)
              config
                  .onElectricCharacter(character, tokens, column)
                  ?.matchOpenBracket,
        ],
        for (final character in const ["'", '"', '`', 'a', '', "''"])
          isQuote(character),
      ];
      model.dispose();
      return result;
    } finally {
      WordCharacterClassifier.createSegmenter = previous;
    }
  }

  static Object? _describe(Object? value) => value is Enum ? value.name : value;
}

/// The value of an option as JSON. Of an object it has these parts.
Object? describeEditorOption(
  ComputedEditorOptions options,
  EditorOption<Object?> option,
) => switch (options.get(option)) {
  final LineDecorationsWidth width => width.toPixels(options.get(.fontInfo)),
  final EditorMinimapOptions minimap => [
    minimap.enabled,
    minimap.side.name,
    minimap.size.name,
    minimap.showSlider.name,
    minimap.renderCharacters,
    minimap.maxColumn,
    minimap.scale,
  ],
  final EditorGuidesOptions guides => [
    for (final pairs in [guides.bracketPairs, guides.bracketPairsHorizontal])
      switch (pairs) {
        .none => false,
        .active => 'active',
        .all => true,
      },
    guides.highlightActiveBracketPair,
    guides.indentation,
    switch (guides.highlightActiveIndentation) {
      .off => false,
      .on => true,
      .always => 'always',
    },
  ],
  final EditorHoverOptions hover => [
    hover.enabled.name,
    hover.delay,
    hover.hidingDelay,
    hover.sticky,
    hover.above,
    hover.showLongLineWarning,
  ],
  EditorCommentsOptions(:final insertSpace, :final ignoreEmptyLines) => [
    insertSpace,
    ignoreEmptyLines,
  ],
  EditorSmartSelectOptions(
    :final selectLeadingAndTrailingWhitespace,
    :final selectSubwords,
  ) =>
    [selectLeadingAndTrailingWhitespace, selectSubwords],
  final EditorFindOptions find => [
    find.cursorMoveOnType,
    find.findOnType,
    find.seedSearchStringFromSelection.name,
    find.autoFindInSelection.name,
    find.globalFindClipboard,
    find.addExtraSpaceOnTop,
    find.loop,
    find.closeOnResult,
    find.history.name,
    find.replaceHistory.name,
  ],
  EditorQuickSuggestionsOptions(
    :final other,
    :final comments,
    :final strings,
  ) =>
    [other.name, comments.name, strings.name],
  final EditorSuggestOptions suggest => [
    suggest.insertMode.name,
    suggest.filterGraceful,
    suggest.snippetsPreventQuickSuggestions,
    suggest.localityBonus,
    suggest.shareSuggestSelections,
    suggest.selectionMode.name,
    suggest.reopenOnDelete,
    suggest.showIcons,
    suggest.showStatusBar,
    suggest.preview,
    suggest.previewMode.name,
    suggest.showInlineDetails,
    suggest.fitWidthToDetails,
    for (final kind in const <CompletionItemKind>[
      .method,
      .function,
      .constructor,
    ])
      !suggest.hiddenKinds.contains(kind),
    suggest.showDeprecated,
    suggest.matchOnWordStartOnly,
    for (final kind in const <CompletionItemKind>[
      .field,
      .variable,
      .classType,
      .struct,
      .interface,
      .module,
      .property,
      .event,
      .operator,
      .unit,
      .value,
      .constant,
      .enumType,
      .enumMember,
      .keyword,
      .text,
      .color,
      .file,
      .reference,
      .folder,
      .typeParameter,
      .snippet,
      .user,
      .issue,
    ])
      !suggest.hiddenKinds.contains(kind),
  ],
  final EditorUnicodeHighlightOptions unicode => [
    _describeScope(unicode.nonBasicAscii),
    unicode.invisibleCharacters,
    unicode.ambiguousCharacters,
    _describeScope(unicode.includeComments),
    _describeScope(unicode.includeStrings),
    unicode.allowedCharacters.toList(),
    unicode.allowedLocales.toList(),
  ],
  EditorFontLigatures(:final settings) => settings,
  EditorFontVariations(:final settings) => settings,
  EditorPadding(:final top, :final bottom) => [top, bottom],
  final EditorScrollbarOptions scrollbar => [
    scrollbar.vertical.name,
    scrollbar.horizontal.name,
    scrollbar.ignoreHorizontalScrollbarInContentHeight,
    scrollbar.arrowSize,
    scrollbar.verticalHasArrows,
    scrollbar.horizontalHasArrows,
    scrollbar.horizontalScrollbarSize,
    scrollbar.verticalScrollbarSize,
    scrollbar.horizontalSliderSize,
    scrollbar.verticalSliderSize,
    scrollbar.useShadows,
    scrollbar.handleMouseWheel,
    scrollbar.alwaysConsumeMouseWheel,
    scrollbar.scrollByPage,
  ],
  final EditorStickyScrollOptions stickyScroll => [
    stickyScroll.enabled,
    stickyScroll.maxLineCount,
    stickyScroll.defaultModel.name,
    stickyScroll.scrollWithEditor,
  ],
  CursorSurroundingLinesStyle.exceptMouse => 'default',
  final EditorLineNumbers numbers => '$numbers'.split('.').last,
  final List<EditorRuler> rulers => [
    for (final EditorRuler(:column, :color) in rulers)
      [column, color?.formatHexA()],
  ],
  final value => value is Enum ? value.name : value,
};

Object _describeScope(UnicodeHighlightScope scope) => switch (scope) {
  .always => true,
  .never => false,
  .inUntrustedWorkspace => 'inUntrustedWorkspace',
};
