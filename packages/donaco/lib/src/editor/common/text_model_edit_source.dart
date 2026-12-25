import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../base/common/uuid.dart';
import 'core/edits/line_edit.dart';
import 'core/edits/string_edit.dart';
import 'core/text/abstract_text.dart';
import 'core/text/text_length.dart';
import 'languages.dart';

/// What the cursor did to change the text.
enum CursorEditKind {
  compositionType,
  compositionEnd,
  type,
  paste,
  cut,
  executeCommands,
  executeCommand,
}

/// How much of an inline completion was accepted.
enum InlineCompletionPartialAcceptType { word, line }

/// Where a change of a text model comes from.
///
/// Its named constructors take the place of upstream's `EditSources`.
class const TextModelEditSource._(
  /// The property `source` and what else is known about it.
  ///
  /// A name starts with more signs `$` the more its value tells about the user
  /// or the more values it can have. [toKey] uses them.
  final Map<String, Object?> metadata,
) {
  static const pushEditOperation = TextModelEditSource._({
    'source': 'unknown',
    'name': 'pushEditOperation',
  });

  new unknown({String? name}) : this._({'source': 'unknown', 'name': name});

  new rename(String? oldName, String newName)
    : this._({
        'source': 'rename',
        r'$$$oldName': oldName,
        r'$$$newName': newName,
      });

  new chatApplyEdits({
    required String? modelId,
    String? autoTier,
    String? fusionModel,
    required String? sessionId,
    required String? requestId,
    required String languageId,
    required String? mode,
    required VersionedExtensionId? extensionId,
    required EditSuggestionId? codeBlockSuggestionId,
    String? origin,
    String? harness,
    String? agentSessionId,
    String? chatSessionId,
  }) : this._({
         'source': 'Chat.applyEdits',
         r'$modelId': _avoidPathRedaction(_normalizeModelRouterId(modelId)),
         r'$autoTier': autoTier,
         r'$fusionModel': fusionModel,
         r'$extensionId': extensionId?.extensionId,
         r'$extensionVersion': extensionId?.version,
         r'$harness': harness,
         r'$origin': origin,
         r'$$languageId': languageId,
         r'$$sessionId': sessionId,
         r'$$agentSessionId': ?agentSessionId,
         r'$$chatSessionId': ?chatSessionId,
         r'$$requestId': requestId,
         r'$$mode': mode,
         r'$$codeBlockSuggestionId': codeBlockSuggestionId,
       });

  new agentHostChatApplyEdits({
    required String? modelId,
    String? autoTier,
    String? fusionModel,
    required String sessionId,
    String? agentSessionId,
    String? chatSessionId,
    required String requestId,
    required String harness,
  }) : this.chatApplyEdits(
         modelId: modelId,
         autoTier: autoTier,
         fusionModel: fusionModel,
         sessionId: sessionId,
         agentSessionId: agentSessionId,
         chatSessionId: chatSessionId,
         requestId: requestId,
         languageId: '',
         mode: null,
         extensionId: null,
         codeBlockSuggestionId: null,
         origin: 'agentHost',
         harness: harness,
       );

  static const chatUndoEdits = TextModelEditSource._({
    'source': 'Chat.undoEdits',
  });
  static const chatReset = TextModelEditSource._({'source': 'Chat.reset'});

  new inlineCompletionAccept({
    required bool nes,
    required String requestUuid,
    required String languageId,
    ProviderId? providerId,
    required String? correlationId,
  }) : this._({
         'source': 'inlineCompletionAccept',
         r'$nes': nes,
         ..._toProperties(providerId),
         r'$$correlationId': correlationId,
         r'$$requestUuid': requestUuid,
         r'$$languageId': languageId,
       });

  new inlineCompletionPartialAccept({
    required bool nes,
    required String requestUuid,
    required String languageId,
    ProviderId? providerId,
    required String? correlationId,
    required InlineCompletionPartialAcceptType type,
  }) : this._({
         'source': 'inlineCompletionPartialAccept',
         'type': type.name,
         r'$nes': nes,
         ..._toProperties(providerId),
         r'$$correlationId': correlationId,
         r'$$requestUuid': requestUuid,
         r'$$languageId': languageId,
       });

  new inlineChatApplyEdit({
    required String? modelId,
    String? autoTier,
    required String? requestId,
    required String? sessionId,
    required String languageId,
    required VersionedExtensionId? extensionId,
  }) : this._({
         'source': 'inlineChat.applyEdits',
         r'$modelId': _avoidPathRedaction(_normalizeModelRouterId(modelId)),
         r'$autoTier': autoTier,
         r'$extensionId': extensionId?.extensionId,
         r'$extensionVersion': extensionId?.version,
         r'$$sessionId': sessionId,
         r'$$requestId': requestId,
         r'$$languageId': languageId,
       });

  static const reloadFromDisk = TextModelEditSource._({
    'source': 'reloadFromDisk',
  });

  const factory cursor(CursorEditKind kind, {String? detailedSource}) =
      _CursorEditSource;

  static const setValue = TextModelEditSource._({'source': 'setValue'});
  static const eolChange = TextModelEditSource._({'source': 'eolChange'});
  static const applyEdits = TextModelEditSource._({'source': 'applyEdits'});
  static const snippet = TextModelEditSource._({'source': 'snippet'});

  new suggest(ProviderId? providerId)
    : this._({'source': 'suggest', ..._toProperties(providerId)});

  new codeAction({required String? kind, required ProviderId? providerId})
    : this._({
        'source': 'codeAction',
        r'$kind': kind,
        ..._toProperties(providerId),
      });

  String get source => metadata['source']! as String;

  @override
  String toString() => source;

  String get type => switch (metadata) {
    {'source': 'cursor', 'kind': final String kind} => kind,
    {'source': 'inlineCompletionAccept', r'$nes': true} => '$source:nes',
    {'source': 'unknown', 'name': final String name} when name.isNotEmpty =>
      name,
    _ => source,
  };

  /// Converts the metadata to a key string.
  ///
  /// Only includes properties whose names have [level] many `$` or less, and
  /// that have a value. [filter] decides for the names in it instead.
  String toKey(int level, {Map<String, bool> filter = const {}}) => [
    for (final MapEntry(:key, :value) in metadata.entries)
      if (filter[key] ??
          r'$'.allMatches(key).length <= level && value != null && value != '')
        '$key:$value',
  ].join('-');

  bool get isAiEdit => const {
    'inlineCompletionAccept',
    'inlineCompletionPartialAccept',
    'inlineChat.applyEdits',
    'Chat.applyEdits',
  }.contains(source);

  bool get isUserEdit =>
      source == 'cursor' && metadata['kind'] == CursorEditKind.type.name;
}

/// Makes [metadata] only when somebody reads it, because each key makes one of
/// these.
class const _CursorEditSource(
  final CursorEditKind _kind, {
  final String? _detailedSource,
}) extends TextModelEditSource {
  this : super._(const {});

  @override
  Map<String, Object?> get metadata => {
    'source': 'cursor',
    'kind': _kind.name,
    'detailedSource': _detailedSource,
  };
}

Map<String, Object?> _toProperties(ProviderId? version) => version == null
    ? const {}
    : {
        r'$extensionId': version.extensionId,
        r'$extensionVersion': version.extensionVersion,
        r'$providerId': version.providerId,
      };

/// To avoid false-positive file path redaction.
String? _avoidPathRedaction(String? str) => str?.replaceAll('/', '|');

/// Replaces the id of a model router (`model-router:<name>`, possibly with a
/// vendor before it), because users write the names of routers.
///
/// It is `normalizeModelRouterTelemetryId` of `platform/telemetry`, which is
/// not ported.
String? _normalizeModelRouterId(String? modelId) =>
    modelId != null && modelId.contains('model-router:')
    ? 'modelRouter'
    : modelId;

/// How much an edit adds and removes.
@immutable
class const EditDeltaInfo({
  required final int linesAdded,
  required final int linesRemoved,
  required final int charsAdded,
  required final int charsRemoved,
}) {
  /// What inserting [text] adds.
  new fromText(String text)
    : this(
        linesAdded: TextLength.ofText(text).lineCount,
        linesRemoved: 0,
        charsAdded: text.length,
        charsRemoved: 0,
      );

  factory fromEdit(
    BaseStringEdit<BaseStringReplacement<dynamic>, dynamic> edit,
    StringText originalString,
  ) {
    final lines = LineEdit.fromStringEdit(edit, originalString).replacements;
    return EditDeltaInfo(
      linesAdded: lines.map((r) => r.newLines.length).sum,
      linesRemoved: lines.map((r) => r.lineRange.length).sum,
      charsAdded: edit.replacements.map((r) => r.newLength).sum,
      charsRemoved: edit.replacements.map((r) => r.replaceRange.length).sum,
    );
  }

  /// Returns null if one of the numbers is missing.
  static EditDeltaInfo? tryCreate({
    int? linesAdded,
    int? linesRemoved,
    int? charsAdded,
    int? charsRemoved,
  }) =>
      linesAdded == null ||
          linesRemoved == null ||
          charsAdded == null ||
          charsRemoved == null
      ? null
      : EditDeltaInfo(
          linesAdded: linesAdded,
          linesRemoved: linesRemoved,
          charsAdded: charsAdded,
          charsRemoved: charsRemoved,
        );
}

/// This is an opaque serializable type that represents a unique identity for an
/// edit.
extension type const EditSuggestionId._(String _id) {
  /// Creates a new id with [genPrefixedUuid], by default a random one.
  new newId([String Function(String namespace) genPrefixedUuid = prefixedUuid])
    : this._(genPrefixedUuid('sgt'));
}
