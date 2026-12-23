import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/decoration_provider.dart';
import 'package:donaco/src/editor/common/model/mirror_text_model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_edit_source.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';

import '../scenario.dart';
import 'string_edit.dart';

String? _name(Rng rng) =>
    const [null, null, '', 'a', 'my-Class_1', 'a.b c:é', 'x/y/z'][rng.below(7)];

double? _number(Rng rng) =>
    const [null, null, 0.0, -1.0, 0.5, 1.0, 400.0][rng.below(7)];

/// Covers `textModelEvents.ts`.
class TextModelEventsScenario extends Scenario {
  const TextModelEventsScenario();

  @override
  String get name => 'textModelEvents';

  static Object? _injected(Rng rng) => rng.below(3) == 0
      ? null
      : {'content': StringEditScenario.text(rng, 4), 'widthInEm': _number(rng)};

  static Object? _event(Rng rng) => {
    'changes': [
      for (var i = rng.below(4); i > 0; i--)
        [rng.below(5), 1 + rng.below(9), 1 + rng.below(9), rng.below(4)],
    ],
    'versionId': rng.below(100),
    'flags': rng.below(16),
  };

  @override
  Object? generate(Rng rng) => {
    'text': StringEditScenario.text(rng, 9),
    'decorations': [
      for (var i = rng.below(6); i > 0; i--)
        {
          'range': [
            1 + rng.below(2),
            1 + rng.below(5),
            1 + rng.below(2),
            1 + rng.below(5),
          ],
          'before': _injected(rng),
          'after': _injected(rng),
        },
    ],
    'events': [_event(rng), _event(rng)],
    'lines': [for (var i = rng.below(4); i > 0; i--) rng.below(9)],
    'range': [rng.below(9), rng.below(4)],
  };

  static InjectedTextOptions? _toInjected(Object? raw) => switch (raw) {
    {'content': final String content, 'widthInEm': final num? width} =>
      InjectedTextOptions(content: content, widthInEm: width?.toDouble()),
    _ => null,
  };

  static InternalModelContentChangeEvent _toEvent(Object? raw) {
    final {
      'changes': changes as List<Object?>,
      'versionId': versionId as int,
      'flags': flags as int,
    } = raw! as Map<String, Object?>;
    return InternalModelContentChangeEvent(
      ModelRawContentChangedEvent(
        changes: [
          for (final change in changes)
            if (change case [
              final int kind,
              final int a,
              final int b,
              final int count,
            ])
              switch (kind) {
                0 => const ModelRawFlush(),
                1 => ModelRawLineChanged(lineNumber: a, lineNumberPostEdit: b),
                2 => ModelRawLinesDeleted(
                  fromLineNumber: a,
                  toLineNumber: b,
                  lastUntouchedLinePostEdit: count,
                ),
                3 => ModelRawLinesInserted(
                  fromLineNumber: a,
                  fromLineNumberPostEdit: b,
                  count: count,
                ),
                _ => const ModelRawEolChanged(),
              },
        ],
        versionId: versionId,
        isUndoing: flags & 1 != 0,
        isRedoing: flags & 2 != 0,
      )..resultingSelection = [],
      ModelContentChangedEvent(
        changes: [
          for (final (i, _) in changes.indexed)
            ModelContentChange(
              range: const Range(1, 1, 1, 1),
              rangeOffset: i,
              rangeLength: 0,
              text: '$versionId',
            ),
        ],
        eol: flags & 1 != 0 ? '\n' : '\r\n',
        versionId: versionId,
        isUndoing: flags & 1 != 0,
        isRedoing: flags & 2 != 0,
        isFlush: flags & 4 != 0,
        isEolChange: flags & 8 != 0,
        detailedReasons: [TextModelEditSource.unknown(name: '$versionId')],
        detailedReasonsChangeLengths: [changes.length],
      ),
    );
  }

  static Object? _showChange(ModelRawChange change) => switch (change) {
    ModelRawFlush() => 1,
    ModelRawLineChanged(:final lineNumber, :final lineNumberPostEdit) => [
      2,
      lineNumber,
      lineNumberPostEdit,
    ],
    ModelRawLinesDeleted(
      :final fromLineNumber,
      :final toLineNumber,
      :final lastUntouchedLinePostEdit,
    ) =>
      [3, fromLineNumber, toLineNumber, lastUntouchedLinePostEdit],
    ModelRawLinesInserted(
      :final fromLineNumber,
      :final fromLineNumberPostEdit,
      :final count,
      :final toLineNumber,
      :final toLineNumberPostEdit,
    ) =>
      [
        4,
        fromLineNumber,
        fromLineNumberPostEdit,
        count,
        toLineNumber,
        toLineNumberPostEdit,
      ],
    ModelRawEolChanged() => 5,
  };

  static List<Object?> _showEvent(InternalModelContentChangeEvent event) {
    final raw = event.rawContentChangedEvent;
    final change = event.contentChangedEvent;
    return [
      [for (final change in raw.changes) _showChange(change)],
      raw.versionId,
      raw.isUndoing,
      raw.isRedoing,
      raw.resultingSelection == null,
      [
        raw.containsEvent<ModelRawFlush>(),
        raw.containsEvent<ModelRawLineChanged>(),
        raw.containsEvent<ModelRawLinesDeleted>(),
        raw.containsEvent<ModelRawLinesInserted>(),
        raw.containsEvent<ModelRawEolChanged>(),
      ],
      [
        for (final change in change.changes) [change.rangeOffset, change.text],
      ],
      change.eol,
      change.versionId,
      change.isUndoing,
      change.isRedoing,
      change.isFlush,
      change.isEolChange,
      [for (final reason in change.detailedReasons) reason.type],
      change.detailedReasonsChangeLengths,
    ];
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final text = input['text']! as String;
    final injected = LineInjectedText.fromDecorations([
      for (final (i, raw) in (input['decorations']! as List<Object?>).indexed)
        if (raw case {
          'range': [
            final int startLine,
            final int startColumn,
            final int endLine,
            final int endColumn,
          ],
          'before': final before,
          'after': final after,
        })
          ModelDecoration(
            id: '$i',
            ownerId: i,
            range: Range(startLine, startColumn, endLine, endColumn),
            options: ModelDecorationOptions(
              description: 'test',
              before: _toInjected(before),
              after: _toInjected(after),
            ),
          ),
    ]);
    final line = injected.where((text) => text.lineNumber == 1).toList();
    final [a, b] = [
      for (final event in input['events']! as List<Object?>) _toEvent(event),
    ];
    final heights = ModelLineHeightChangedEvent([
      for (final line in input['lines']! as List<Object?>)
        ModelLineHeightChanged(
          ownerId: 0,
          decorationId: '',
          lineNumber: line! as int,
          lineHeightMultiplier: null,
        ),
    ]);
    final [start as int, count as int] = input['range']! as List<Object?>;

    return [
      [
        for (final LineInjectedText(
              :ownerId,
              :lineNumber,
              :column,
              :options,
              :order,
            )
            in injected)
          [
            ownerId,
            lineNumber,
            column,
            options.content,
            options.widthInEm,
            order,
          ],
      ],
      LineInjectedText.applyInjectedText(text, line),
      LineInjectedText.applyInjectedText(text, null),
      [
        for (final FixedWidthInjectedTextRange(
              :startOffset,
              :endOffset,
              :widthInEm,
            )
            in LineInjectedText.getFixedWidthInjectedTextRanges(line))
          [startOffset, endOffset, widthInEm],
      ],
      if (injected.firstOrNull?.withText('new') case final changed?)
        [changed.column, changed.options.content, changed.options.widthInEm],
      _showEvent(a),
      _showEvent(a.merge(b)),
      heights.affects(Range(start, 1, start + count, 1)),
      heights.affects(.fromPositions(Position(start, 1))),
    ];
  }
}

/// Covers `textModelEditSource.ts` and the types of `languages.ts` it uses.
class TextModelEditSourceScenario extends Scenario {
  const TextModelEditSourceScenario();

  static const _routers = [
    'model-router:a',
    'vendor/model-router:a/b',
    'model-router',
    'a/b',
  ];

  @override
  String get name => 'textModelEditSource';

  @override
  Object? generate(Rng rng) => {
    'names': [
      // The first one is also the id of the model.
      rng.below(4) == 0 ? _routers[rng.below(_routers.length)] : _name(rng),
      for (var i = 1; i < 9; i++) _name(rng),
    ],
    'kind': rng.below(7),
    'flag': rng.below(2) == 0,
    'filter': {
      for (var i = rng.below(3); i > 0; i--)
        const ['source', r'$modelId', r'$$languageId', 'kind'][rng.below(4)]:
            rng.below(2) == 0,
    },
    'text': StringEditScenario.text(rng, 14),
    'edit': [
      for (var i = rng.below(4); i > 0; i--)
        [rng.below(1000), rng.below(1000), StringEditScenario.text(rng, 4)],
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final names = (input['names']! as List<Object?>).cast<String?>();
    final [a, b, c, d, e, f, g, h, i] = names;
    final flag = input['flag']! as bool;
    final filter = (input['filter']! as Map<String, Object?>)
        .cast<String, bool>();
    final provider = flag
        ? ProviderId(extensionId: a, extensionVersion: b, providerId: c)
        : null;
    final extension = VersionedExtensionId.tryCreate(a, b);
    final text = input['text']! as String;
    final edit = StringEdit(
      StringEditScenario.replacements(input['edit'], text.length),
    );
    List<int> delta(EditDeltaInfo info) => [
      info.linesAdded,
      info.linesRemoved,
      info.charsAdded,
      info.charsRemoved,
    ];

    final sources = [
      TextModelEditSource.unknown(name: a),
      TextModelEditSource.rename(a, b ?? ''),
      TextModelEditSource.chatApplyEdits(
        modelId: a,
        autoTier: b,
        fusionModel: c,
        sessionId: d,
        requestId: e,
        languageId: f ?? '',
        mode: g,
        extensionId: extension,
        codeBlockSuggestionId: h == null ? null : .newId((_) => h),
        harness: i,
        agentSessionId: h,
        chatSessionId: g,
      ),
      TextModelEditSource.agentHostChatApplyEdits(
        modelId: a,
        autoTier: b,
        fusionModel: c,
        sessionId: d ?? '',
        requestId: e ?? '',
        harness: f ?? '',
        agentSessionId: g,
        chatSessionId: h,
      ),
      TextModelEditSource.chatUndoEdits,
      TextModelEditSource.chatReset,
      TextModelEditSource.inlineCompletionAccept(
        nes: flag,
        requestUuid: d ?? '',
        languageId: e ?? '',
        providerId: provider,
        correlationId: f,
      ),
      TextModelEditSource.inlineCompletionPartialAccept(
        nes: flag,
        requestUuid: d ?? '',
        languageId: e ?? '',
        providerId: provider,
        correlationId: f,
        type: flag ? .word : .line,
      ),
      TextModelEditSource.inlineChatApplyEdit(
        modelId: a,
        autoTier: b,
        requestId: c,
        sessionId: d,
        languageId: e ?? '',
        extensionId: extension,
      ),
      TextModelEditSource.reloadFromDisk,
      TextModelEditSource.cursor(
        CursorEditKind.values[input['kind']! as int],
        detailedSource: a,
      ),
      TextModelEditSource.setValue,
      TextModelEditSource.eolChange,
      TextModelEditSource.applyEdits,
      TextModelEditSource.snippet,
      TextModelEditSource.suggest(provider),
      TextModelEditSource.codeAction(kind: a, providerId: provider),
    ];
    return [
      for (final source in sources)
        [
          '$source',
          source.source,
          source.type,
          for (var level = 0; level < 4; level++) source.toKey(level),
          source.toKey(1, filter: filter),
          source.isAiEdit,
          source.isUserEdit,
        ],
      '$provider',
      provider?.toStringWithoutVersion(),
      '$extension',
      delta(EditDeltaInfo.fromText(text)),
      delta(EditDeltaInfo.fromEdit(edit, StringText(text))),
    ];
  }
}

/// Covers the classes of `model.ts`, and of `textModel.ts` those of the
/// options of a decoration.
class ModelOptionsScenario extends Scenario {
  const ModelOptionsScenario();

  static const _names = [
    'className',
    'blockClassName',
    'glyphMarginClassName',
    'linesDecorationsClassName',
    'lineNumberClassName',
    'firstLineDecorationClassName',
    'marginClassName',
    'inlineClassName',
    'beforeContentClassName',
    'afterContentClassName',
    'fontSize',
    'fontFamily',
    'fontWeight',
    'fontStyle',
  ];

  @override
  String get name => 'modelOptions';

  static Object? _options(Rng rng) => {
    'tabSize': rng.below(6) - 1,
    'indentSize': rng.below(3) == 0 ? 'tabSize' : rng.below(6) - 1,
    'flags': rng.below(4) == 0 ? rng.below(32) : 0,
  };

  @override
  Object? generate(Rng rng) => {
    'options': [_options(rng), _options(rng)],
    'names': [for (final _ in _names) _name(rng)],
    'lineHeight': _number(rng),
    'flags': rng.below(1024),
    'stickiness': rng.below(4),
    'zIndex': rng.below(5) - 1,
    'lane': rng.below(4),
    'injected': [_name(rng), _number(rng)],
  };

  static TextModelResolvedOptions _resolve(Object? raw) {
    final {
      'tabSize': tabSize as int,
      'indentSize': indentSize as Object,
      'flags': flags as int,
    } = raw! as Map<String, Object?>;
    return TextModelResolvedOptions(
      tabSize: tabSize,
      indentSize: indentSize is int ? IndentSize(indentSize) : .tabSize,
      insertSpaces: flags & 1 != 0,
      defaultEol: flags & 2 != 0 ? .crlf : .lf,
      trimAutoWhitespace: flags & 4 != 0,
      bracketPairColorizationOptions: (
        enabled: flags & 8 != 0,
        independentColorPoolPerBracketType: flags & 16 != 0,
      ),
    );
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final [a, b] = [
      for (final raw in input['options']! as List<Object?>) _resolve(raw),
    ];
    final event = a.createChangeEvent(b);
    final names = Map.fromIterables(
      _names,
      (input['names']! as List<Object?>).cast<String?>(),
    );
    final flags = input['flags']! as int;
    bool flag(int bit) => flags & 1 << bit != 0;
    final lane = input['lane']! as int;
    final [content as String?, width as num?] =
        input['injected']! as List<Object?>;
    final injected = InjectedTextOptions(
      content: content ?? '',
      inlineClassName: content,
      inlineClassNameAffectsLetterSpacing: flag(0),
      widthInEm: width?.toDouble(),
      cursorStops: InjectedTextCursorStops.values[lane],
    );
    final options = ModelDecorationOptions(
      description: 'test',
      stickiness: TrackedRangeStickiness.values[input['stickiness']! as int],
      className: names['className'],
      shouldFillLineOnLineBreak: flag(0),
      blockClassName: names['blockClassName'],
      blockIsAfterEnd: flag(1),
      blockDoesNotCollapse: flag(2),
      isWholeLine: flag(3),
      showIfCollapsed: flag(4),
      collapseOnReplaceEdit: flag(5),
      zIndex: input['zIndex']! as int,
      glyphMarginClassName: names['glyphMarginClassName'],
      glyphMargin: lane == 0
          ? const ModelDecorationGlyphMarginOptions()
          : ModelDecorationGlyphMarginOptions(
              position: GlyphMarginLane.values[lane - 1],
              persistLane: flag(6),
            ),
      lineHeight: (input['lineHeight'] as num?)?.toDouble(),
      fontFamily: names['fontFamily'],
      fontSize: names['fontSize'],
      fontWeight: names['fontWeight'],
      fontStyle: names['fontStyle'],
      linesDecorationsClassName: names['linesDecorationsClassName'],
      linesDecorationsTooltip: names['className'],
      lineNumberClassName: names['lineNumberClassName'],
      firstLineDecorationClassName: names['firstLineDecorationClassName'],
      marginClassName: names['marginClassName'],
      inlineClassName: names['inlineClassName'],
      inlineClassNameAffectsLetterSpacing: flag(7),
      beforeContentClassName: names['beforeContentClassName'],
      afterContentClassName: names['afterContentClassName'],
      after: flag(8) ? injected : null,
      before: flag(9) ? injected : null,
      hideInCommentTokens: flag(1),
      hideInStringTokens: flag(2),
      textDirection: flag(0) ? .rtl : null,
    );
    List<Object?>? show(InjectedTextOptions? text) => text == null
        ? null
        : [
            text.content,
            text.inlineClassName,
            text.inlineClassNameAffectsLetterSpacing,
            text.widthInEm,
            text.cursorStops.index,
          ];

    return [
      [a.tabSize, a.indentSize, '${a.originalIndentSize}', a.insertSpaces],
      a == b,
      [
        event.tabSize,
        event.indentSize,
        event.insertSpaces,
        event.trimAutoWhitespace,
      ],
      options.stickiness.index,
      options.className,
      options.shouldFillLineOnLineBreak,
      options.blockClassName,
      options.blockIsAfterEnd,
      options.blockDoesNotCollapse,
      options.isWholeLine,
      options.showIfCollapsed,
      options.collapseOnReplaceEdit,
      options.zIndex,
      options.glyphMarginClassName,
      options.glyphMargin?.position.index,
      options.glyphMargin?.persistLane,
      options.lineHeight,
      options.fontSize,
      options.affectsFont,
      options.linesDecorationsClassName,
      options.linesDecorationsTooltip,
      options.lineNumberClassName,
      options.firstLineDecorationClassName,
      options.marginClassName,
      options.inlineClassName,
      options.inlineClassNameAffectsLetterSpacing,
      options.beforeContentClassName,
      options.afterContentClassName,
      show(options.after),
      show(options.before),
      options.hideInCommentTokens,
      options.hideInStringTokens,
      options.textDirection?.index,
      LineFontChangingDecoration(
            ownerId: lane,
            decorationId: 'a',
            lineNumber: flags,
          ).key ==
          LineHeightChangingDecoration(
            ownerId: 1,
            decorationId: 'a',
            lineNumber: flags,
            lineHeight: null,
          ).key,
    ];
  }
}
