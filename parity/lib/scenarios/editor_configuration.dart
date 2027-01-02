import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/config/migrate_options.dart';
import 'package:donaco/src/editor/common/input_mode.dart';

import '../scenario.dart';
import 'cursor_configuration.dart';

/// Changes the settings and the surroundings of an editor in many ways, also
/// with settings of earlier versions and with wrong ones, and compares all
/// options and events after each change. The font is measured from given widths.
class EditorConfigurationScenario extends Scenario {
  const EditorConfigurationScenario();

  @override
  String get name => 'editorConfiguration';

  @override
  Object? generate(Rng rng) {
    final isMonospace = rng.below(2) == 0;
    return {
      'settings': _settings(rng, 3),
      'environment': _environment(rng),
      'simple': rng.below(4) == 0,
      'width': _width(rng),
      'widths': {
        for (var i = rng.below(isMonospace ? 3 : 8); i > 0; i--)
          _texts[rng.below(_texts.length)]:
              // Close to the width of the others, or far from it
              isMonospace ? 0.5 + (rng.below(5) - 2) / 4096 : _width(rng),
      },
      'calls': [for (var i = 2 + rng.below(8); i > 0; i--) _call(rng)],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    editorZoom.level = 0;
    tabFocus.isEnabled = false;
    globalInputMode.mode = .insert;
    var width = (input['width']! as num).toDouble();
    final widths = (input['widths']! as Map<String, Object?>)
        .cast<String, num>();
    // The page rounds the width of 256 characters, which these do not need.
    double measure(BareFontInfo font, CharWidthRequest request) {
      final CharWidthRequest(:text, :type) = request;
      // In a bold font the regular text is bold too.
      final name = switch (type) {
        .regular when font.fontWeight != 'bold' => text,
        .regular || .bold => '$text bold',
        .italic => '$text italic',
      };
      return (widths[name] ?? width * text.length).toDouble();
    }

    final fonts = FontMeasurements(
      (font, requests) => [
        for (final request in requests) measure(font, request) * font.fontSize,
      ],
    );
    final settings = input['settings']! as Map<String, Object?>;
    final configuration = EditorConfiguration(
      EditorOptions.fromJson(settings),
      fontMeasurements: fonts,
      environment: _readEnvironment(input['environment']),
      isSimpleWidget: input['simple']! as bool,
    );
    try {
      final results = <Object?>[
        migrateOptions(settings),
        _describe(configuration),
      ];
      var events = <Object?>[];
      configuration.onDidChangeFast.listen(
        (event) => events.add(['fast', _names(event)]),
      );
      configuration.onDidChange.listen(
        (event) => events.add(['all', _names(event)]),
      );
      for (final call in (input['calls']! as List).cast<List<Object?>>()) {
        events = [];
        switch (call) {
          case ['update', final Map<String, Object?> update]:
            configuration.updateOptions(.fromJson(update));
          case ['zoom', final num level]:
            editorZoom.level = level.toDouble();
          case ['tabFocus', final bool value]:
            tabFocus.isEnabled = value;
          case ['overtype', final bool value]:
            globalInputMode.mode = value ? .overtype : .insert;
          case ['environment', final environment]:
            configuration.environment = _readEnvironment(environment);
          case ['longLines', final bool value]:
            configuration.isDominatedByLongLines = value;
          case ['modelLines', final int count]:
            configuration.modelLineCount = count;
          case ['viewLines', final int count]:
            configuration.viewLineCount = count;
          case ['reserved', final num height]:
            configuration.reservedHeight = height.toDouble();
          case ['lanes', final int count]:
            configuration.glyphMarginDecorationLaneCount = count;
          case ['fonts', final num newWidth]:
            width = newWidth.toDouble();
            fonts.clearAllFontInfos();
          default:
            throw ArgumentError.value(call);
        }
        results.add([events, _describe(configuration)]);
      }
      return results
        ..add([editorZoom.level, tabFocus.isEnabled])
        ..add([
          for (final font in fonts.measuredFontInfos!)
            [font.fontSize, font.maxDigitWidth],
        ]);
    } finally {
      configuration.dispose();
      fonts.dispose();
      editorZoom.level = 0;
      tabFocus.isEnabled = false;
      globalInputMode.mode = .insert;
    }
  }

  static List<String> _names(ConfigurationChangedEvent event) => [
    for (final option in EditorOption.values)
      if (event.hasChanged(option))
        // Upstream has another name for these in its code.
        switch (option) {
          .allowVariableFonts => 'effectiveAllowVariableFonts',
          .cursorStyle => 'effectiveCursorStyle',
          .fullwidthCharacterWidth => 'effectiveFullwidthCharacterWidth',
          .unicodeHighlight => 'unicodeHighlighting',
          _ => option.name,
        },
  ];

  static Object? _describe(EditorConfiguration configuration) {
    final options = configuration.options;
    final font = options.get(.fontInfo);
    final layout = options.get(.layoutInfo);
    return [
      [
        for (final option in EditorOption.values)
          if (!option.isComputed) describeEditorOption(options, option),
      ],
      [
        font.pixelRatio,
        font.fontFamily,
        font.fontWeight,
        font.fontSize,
        font.fontFeatureSettings,
        font.fontVariationSettings,
        font.lineHeight,
        font.letterSpacing,
        font.isMonospace,
        font.typicalHalfwidthCharacterWidth,
        font.typicalFullwidthCharacterWidth,
        font.canUseHalfwidthRightwardsArrow,
        font.spaceWidth,
        font.middotWidth,
        font.wsmiddotWidth,
        font.maxDigitWidth,
        font.isTrusted,
      ],
      [
        layout.width,
        layout.height,
        layout.glyphMarginWidth,
        layout.lineNumbersWidth,
        layout.decorationsWidth,
        layout.contentWidth,
        layout.minimap.minimapWidth,
        layout.minimap.minimapLineHeight,
        layout.isWordWrapMinified,
        layout.isViewportWrapping,
        layout.wrappingColumn,
      ],
    ];
  }

  static EditorEnvironment _readEnvironment(Object? input) {
    input as Map<String, Object?>;
    double number(String name) => (input[name]! as num).toDouble();
    return EditorEnvironment(
      width: number('width'),
      height: number('height'),
      pixelRatio: number('pixelRatio'),
      accessibilitySupport: .of(
        AccessibilitySupport.values[input['detected']! as int],
        isScreenReaderOptimized: input['optimized']! as bool,
      ),
      emptySelectionClipboard: input['clipboard']! as bool,
    );
  }
}

/// What is measured of a font, with the style behind it.
const _texts = [
  ...['n', '\uff4d', ' ', '0', '7', '→', '￫', '·', '\u2e31', '|', 'i', 'm'],
  ...['i italic', 'm bold', '% bold', 'fi', '<=', '=>', '==='],
];

/// Of a character in a font of size 1. A multiple of 1/4096 keeps the sums exact.
double _width(Rng rng) =>
    rng.below(20) == 0 ? 1 / 16 : (1024 + rng.below(2048)) / 4096;

Map<String, Object?> _environment(Rng rng) => {
  // Upstream takes at least 5 pixels.
  'width': rng.below(20) == 0 ? rng.below(12) / 2 : 200 + rng.below(3000) / 2,
  'height': 100 + rng.below(1500) / 2,
  'pixelRatio': const [1, 1.5, 2][rng.below(3)],
  'detected': rng.below(3),
  'optimized': rng.below(4) == 0,
  'clipboard': rng.below(3) > 0,
};

List<Object?> _call(Rng rng) => switch (rng.below(13)) {
  0 => ['zoom', rng.below(70) / 2 - 10],
  1 => ['tabFocus', rng.below(2) == 0],
  2 => ['environment', _environment(rng)],
  3 => ['longLines', rng.below(2) == 0],
  4 => [
    'modelLines',
    const [0, 1, 9, 10, 99999, 100000, 4000000][rng.below(7)],
  ],
  5 => ['viewLines', 1 + rng.below(2000)],
  6 => ['reserved', rng.below(4) * 10],
  7 => ['lanes', 1 + rng.below(3)],
  8 => ['fonts', _width(rng)],
  9 => ['overtype', rng.below(2) == 0],
  _ => ['update', _settings(rng, 1)],
};

/// What a user can write in place of a value.
const _wrong = <Object?>[
  ...[null, '', 'x', 'true', 'false', '3px', ' 12', '1.5', '-1', '.5e1'],
  ...[-1, 0, 1, 1.5, 7.9, 8, 1e9, true, false, <Object?>[]],
  <String, Object?>{},
];

Object? _oneOf(Rng rng, List<Object?> values) =>
    values[rng.below(values.length)];

/// Whether upstream does something wrong with [value], see `port/notes/view.md`.
/// It throws if it has to write a part of the sticky scroll into something else
/// than an object, and if an update sets `unicodeHighlight` to null. For a hover
/// of `true` or `false` it uses the same object each time, and the updates of one
/// input change it for the next; `parameterHints` is left out for this reason.
bool _isFault(String name, Object? value) => switch ((name, value)) {
  ('stickyScroll', _) ||
  ('hover', bool()) ||
  ('unicodeHighlight', null) => true,
  _ => false,
};

/// Gives a value to [share] of eight settings.
Map<String, Object?> _settings(Rng rng, int share) {
  Object? boolean() => rng.below(2) == 0;
  Object? number(int maximum) => rng.below(maximum * 2) / 2;
  Map<String, Object?> parts(Map<String, Object? Function()> values) => {
    for (final MapEntry(key: name, :value) in values.entries)
      if (rng.below(3) == 0)
        name: rng.below(8) == 0 ? _oneOf(rng, _wrong) : value(),
  };
  final values = <String, Object? Function()>{
    'fontFamily': () => _oneOf(rng, ['Menlo', '"A B", c', 'monospace']),
    'fontLigatures': () => _oneOf(rng, [true, false, "'ss01'", '"liga" on']),
    'fontSize': () => number(120),
    'fontVariations': () => _oneOf(rng, [true, false, "'wdth' 80"]),
    'fontWeight': () => _oneOf(rng, ['normal', 'bold', '300', 700, 1001]),
    'letterSpacing': () => number(24),
    'lineHeight': () => _oneOf(rng, [0, 1.2, 1.5, 7.9, 8, 18, 20.5, 200]),
    'roundedSelection': boolean,
    'rulers': () => [
      for (var i = rng.below(4); i > 0; i--)
        rng.below(2) == 0
            ? number(200)
            : parts({
                'column': () => number(200),
                'color': () => _oneOf(rng, ['#123456', '#abcdef80']),
              }),
    ],
    'overviewRulerBorder': boolean,
    'overviewRulerLanes': () => number(5),
    'hideCursorInOverviewRuler': boolean,
    'hover': () => parts({
      'enabled': () => _oneOf(rng, ['on', 'off', 'onKeyboardModifier', true]),
      'delay': () => _oneOf(rng, [0, 100, 10001]),
      'hidingDelay': () => _oneOf(rng, [0, 100, 600001]),
      'sticky': boolean,
      'above': boolean,
      'showLongLineWarning': boolean,
    }),
    'comments': () =>
        parts({'insertSpace': boolean, 'ignoreEmptyLines': boolean}),
    'smartSelect': () => parts({
      'selectLeadingAndTrailingWhitespace': boolean,
      'selectSubwords': boolean,
    }),
    'find': () => parts({
      for (final name in const [
        'cursorMoveOnType',
        'findOnType',
        'globalFindClipboard',
        'addExtraSpaceOnTop',
        'loop',
        'closeOnResult',
      ])
        name: boolean,
      'seedSearchStringFromSelection': () =>
          _oneOf(rng, [true, false, 'never', 'always', 'selection']),
      'autoFindInSelection': () =>
          _oneOf(rng, [true, false, 'never', 'always', 'multiline']),
      for (final name in const ['history', 'replaceHistory'])
        name: () => _oneOf(rng, ['never', 'workspace']),
    }),
    'quickSuggestions': () => rng.below(3) == 0
        ? _oneOf(rng, [true, false, 'on', 'inline'])
        : parts({
            for (final name in const ['other', 'comments', 'strings'])
              name: () => _oneOf(rng, [true, false, 'on', 'inline', 'off']),
          }),
    'quickSuggestionsDelay': () => number(30),
    'acceptSuggestionOnCommitCharacter': boolean,
    'acceptSuggestionOnEnter': () => _oneOf(rng, ['on', 'smart', 'off', 'no']),
    'snippetSuggestions': () =>
        _oneOf(rng, ['top', 'bottom', 'inline', 'none']),
    'suggestFontSize': () => number(1002),
    'suggestLineHeight': () => number(1002),
    'suggestOnTriggerCharacters': boolean,
    'suggestSelection': () =>
        _oneOf(rng, ['first', 'recentlyUsed', 'recentlyUsedByPrefix']),
    'tabCompletion': () => _oneOf(rng, ['on', 'off', 'onlySnippets']),
    'suggest': () => <String, Object?>{
      // Without it upstream takes the value of another option.
      'snippetsPreventQuickSuggestions': boolean(),
      ...parts({
        'insertMode': () => _oneOf(rng, ['insert', 'replace', true]),
        'selectionMode': () => _oneOf(rng, [
          'always', 'never', 'whenQuickSuggestion', 'whenTriggerCharacter', //
        ]),
        'previewMode': () => _oneOf(rng, ['prefix', 'subword', 'subwordSmart']),
        for (final name in const [
          'filterGraceful',
          'localityBonus',
          'shareSuggestSelections',
          'reopenOnDelete',
          'showIcons',
          'showStatusBar',
          'preview',
          'showInlineDetails',
          'fitWidthToDetails',
          'showDeprecated',
          'matchOnWordStartOnly', //
          'showMethods',
          'showFunctions',
          'showConstructors',
          'showFields',
          'showVariables',
          'showClasses',
          'showStructs',
          'showInterfaces',
          'showModules',
          'showProperties',
          'showEvents',
          'showOperators',
          'showUnits',
          'showValues',
          'showConstants',
          'showEnums',
          'showEnumMembers',
          'showKeywords',
          'showWords',
          'showColors',
          'showFiles',
          'showReferences',
          'showFolders',
          'showTypeParameters',
          'showSnippets',
          'showUsers',
          'showIssues', //
        ])
          name: boolean,
      }),
    },
    'unicodeHighlight': () => parts({
      for (final name in const [
        'nonBasicASCII',
        'includeComments',
        'includeStrings',
      ])
        name: () => _oneOf(rng, [true, false, 'inUntrustedWorkspace']),
      'invisibleCharacters': boolean,
      'ambiguousCharacters': boolean,
      for (final name in const ['allowedCharacters', 'allowedLocales'])
        name: () => {
          for (final key in const ['a', 'é', '_os'])
            if (rng.below(2) == 0) key: _oneOf(rng, [true, true, false, 1]),
        },
    }),
    'tabFocusMode': boolean,
    'disableMonospaceOptimizations': boolean,
    'renderControlCharacters': boolean,
    // `visible` is of an earlier version.
    'cursorBlinking': () => _oneOf(rng, [
      ...['blink', 'smooth', 'phase', 'expand', 'solid'],
      ...['visible', 'hidden'],
    ]),
    'cursorHeight': () => _oneOf(rng, [0, 7, -1]),
    'cursorSmoothCaretAnimation': () =>
        _oneOf(rng, ['off', 'explicit', 'on', true, false]),
    for (final name in const ['cursorStyle', 'overtypeCursorStyle'])
      name: () => _oneOf(rng, [
        for (final style in CursorStyle.values) style.id,
        'lineThin',
      ]),
    'cursorWidth': () => _oneOf(rng, [0, 3, -1]),
    'renderFinalNewline': () => _oneOf(rng, ['off', 'on', 'dimmed', 'x']),
    'foldingStrategy': () => _oneOf(rng, ['auto', 'indentation', 'x']),
    'foldingHighlight': boolean,
    'foldingImportsByDefault': boolean,
    'foldingMaximumRegions': () => _oneOf(rng, [0, 10, 500, 70000]),
    'unfoldOnClickAfterEndOfLine': boolean,
    'matchBrackets': () =>
        _oneOf(rng, ['never', 'near', 'always', true, false, 'x']),
    'renderLineHighlight': () =>
        _oneOf(rng, ['none', 'gutter', 'line', 'all', 'x']),
    'renderLineHighlightOnlyWhenFocus': boolean,
    'renderWhitespace': () => _oneOf(rng, ['none', 'boundary', true, false]),
    'stopRenderingLineAfter': () => _oneOf(rng, [-1, -2, 0, 500]),
    'mouseWheelScrollSensitivity': () => _oneOf(rng, [0, -1, 0.5, '2x']),
    'fastScrollSensitivity': () => _oneOf(rng, [0, -1, 0.5, '2x']),
    'mouseStyle': () => _oneOf(rng, ['text', 'default', 'copy', 'arrow']),
    'mouseWheelZoom': boolean,
    'scrollPredominantAxis': boolean,
    'inertialScroll': boolean,
    'scrollbar': () => parts({
      'vertical': () => _oneOf(rng, ['visible', 'hidden', 'x']),
      'horizontal': () => _oneOf(rng, ['visible', 'hidden', 'x']),
      'useShadows': boolean,
      'verticalScrollbarSize': () => _oneOf(rng, [0, 10, 14]),
      'verticalSliderSize': () => _oneOf(rng, [0, 10, 14]),
    }),
    'readOnly': boolean,
    'multiCursorModifier': () => _oneOf(rng, ['alt', 'ctrlCmd']),
    'doubleClickSelectsBlock': boolean,
    'scrollOnMiddleClick': boolean,
    'selectionClipboard': boolean,
    'selectionHighlight': boolean,
    'selectionHighlightMaxLength': () =>
        _oneOf(rng, [-1, 0, 1, 200, '30', 'x']),
    'selectionHighlightMultiline': boolean,
    'occurrencesHighlight': () => _oneOf(rng, [
      ...['off', 'singleFile', 'multiFile', 'x', true, false],
    ]),
    'occurrencesHighlightDelay': () =>
        _oneOf(rng, [-1, 0, 1, 2000, 2001, '30', 'x']),
    'occurrencesHighlightFromAllProviders': boolean,
    'selectOnLineNumbers': boolean,
    'selectedTextMatchMode': () => _oneOf(rng, [
      ...['findOptions', 'caseSensitive', 'caseInsensitive', 'x'],
    ]),
    'minimap': () => parts({
      'enabled': boolean,
      'size': () => _oneOf(rng, ['fill', 'fit']),
      'autohide': boolean,
    }),
    // The settings of earlier versions
    'wordWrap': () => _oneOf(rng, [true, false, 'bounded']),
    'lineNumbers': () => _oneOf(rng, [true, false, 'relative']),
    'autoClosingBrackets': boolean,
    'autoSurround': () => 'quotes',
    'autoIndent': boolean,
    'renderIndentGuides': boolean,
    'highlightActiveIndentGuide': boolean,
    'experimental': () => {
      'stickyScroll': parts({
        'enabled': boolean,
        'maxLineCount': () => number(9),
      }),
    },
    'stickyScroll': () =>
        parts({'enabled': boolean, 'maxLineCount': () => number(9)}),
    'codeActionsOnSave': () => parts({'a': boolean, 'b': () => 'always'}),
    'lightbulb': () => parts({'enabled': boolean}),
  };
  return {
    for (final MapEntry(key: name, :value) in values.entries)
      if (rng.below(8) < share)
        name: switch (_oneOf(rng, _wrong)) {
          final wrong when rng.below(10) == 0 && !_isFault(name, wrong) =>
            wrong,
          _ => value(),
        },
    // Upstream throws if it has to write into something else.
    if (rng.below(4) == 0) ...{
      'guides': parts({
        'bracketPairs': () => _oneOf(rng, [true, false, 'active']),
        'bracketPairsHorizontal': () => _oneOf(rng, [true, false, 'active']),
        'highlightActiveBracketPair': boolean,
        'indentation': boolean,
        'highlightActiveIndentation': () =>
            _oneOf(rng, [true, false, 'always']),
      }),
      'suggest': {
        'filteredTypes': parts({
          for (final name in const ['method', 'text', 'x']) name: boolean,
        }),
      },
    },
  };
}
