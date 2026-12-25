import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/text_model_edit_source.dart';
import 'package:test/test.dart';

// No upstream test covers this file.
void main() {
  test('toKey takes the properties up to a level that have a value', () {
    final source = TextModelEditSource.inlineCompletionAccept(
      nes: true,
      requestUuid: 'uuid',
      languageId: '',
      providerId: const ProviderId(extensionId: 'ext', providerId: 'p'),
      correlationId: null,
    );
    expect(source.toKey(0), 'source:inlineCompletionAccept');
    expect(
      source.toKey(1),
      r'source:inlineCompletionAccept-$nes:true-$extensionId:ext-$providerId:p',
    );
    expect(source.toKey(2), '${source.toKey(1)}-\$\$requestUuid:uuid');
    expect(
      source.toKey(0, filter: {'source': false, r'$$requestUuid': true}),
      r'$$requestUuid:uuid',
    );
    expect(source.type, 'inlineCompletionAccept:nes');
    expect('$source', 'inlineCompletionAccept');
  });

  test('the id of a model is safe from the redaction of paths', () {
    TextModelEditSource source(String? modelId) =>
        TextModelEditSource.inlineChatApplyEdit(
          modelId: modelId,
          requestId: null,
          sessionId: null,
          languageId: 'dart',
          extensionId: const VersionedExtensionId('ext', '1.0'),
        );
    expect(source('a/b/c').metadata[r'$modelId'], 'a|b|c');
    expect(source(null).metadata[r'$modelId'], isNull);
    expect(source(null).metadata[r'$extensionVersion'], '1.0');
  });

  // The model ids of telemetryUtils.test.ts, on the two sources with one
  test('a model router reports without the name that a user wrote', () {
    final sources = <Object? Function(String?)>[
      (id) => TextModelEditSource.inlineChatApplyEdit(
        modelId: id,
        requestId: null,
        sessionId: null,
        languageId: 'dart',
        extensionId: null,
      ).metadata[r'$modelId'],
      (id) => TextModelEditSource.agentHostChatApplyEdits(
        modelId: id,
        sessionId: '',
        requestId: '',
        harness: 'h',
      ).metadata[r'$modelId'],
    ];
    for (final modelIdOf in sources) {
      expect(modelIdOf('model-router:secret'), 'modelRouter');
      expect(modelIdOf('copilotcli:model-router:secret'), 'modelRouter');
      expect(modelIdOf('copilot/model-router:secret'), 'modelRouter');
      expect(modelIdOf('claude-opus-5'), 'claude-opus-5');
      expect(modelIdOf('azure/gpt-5'), 'azure|gpt-5');
      expect(modelIdOf(null), isNull);
    }
  });

  test('type, isAiEdit and isUserEdit', () {
    final typed = const TextModelEditSource.cursor(.type);
    expect(typed.type, 'type');
    expect(typed.isUserEdit, isTrue);
    expect(typed.isAiEdit, isFalse);
    expect(const TextModelEditSource.cursor(.paste).isUserEdit, isFalse);
    expect(TextModelEditSource.setValue.isUserEdit, isFalse);
    expect(TextModelEditSource.unknown().type, 'unknown');
    expect(TextModelEditSource.unknown(name: '').type, 'unknown');
    expect(TextModelEditSource.unknown(name: 'x').type, 'x');
    expect(
      TextModelEditSource.agentHostChatApplyEdits(
        modelId: null,
        sessionId: '',
        requestId: '',
        harness: 'h',
      ).isAiEdit,
      isTrue,
    );
  });

  test('EditDeltaInfo', () {
    List<int> show(EditDeltaInfo info) => [
      info.linesAdded,
      info.linesRemoved,
      info.charsAdded,
      info.charsRemoved,
    ];
    expect(show(EditDeltaInfo.fromText('a\nbc')), [1, 0, 4, 0]);
    expect(
      show(
        EditDeltaInfo.fromEdit(
          StringEdit.replace(OffsetRange(2, 5), 'x'),
          StringText('a\nb\nc'),
        ),
      ),
      [1, 2, 1, 3],
    );
    expect(
      show(
        EditDeltaInfo.tryCreate(
          linesAdded: 1,
          linesRemoved: 2,
          charsAdded: 3,
          charsRemoved: 4,
        )!,
      ),
      [1, 2, 3, 4],
    );
    for (var missing = 0; missing < 4; missing++) {
      int? number(int index) => index == missing ? null : 0;
      expect(
        EditDeltaInfo.tryCreate(
          linesAdded: number(0),
          linesRemoved: number(1),
          charsAdded: number(2),
          charsRemoved: number(3),
        ),
        isNull,
      );
    }
  });

  test('EditSuggestionId', () {
    expect(EditSuggestionId.newId((namespace) => '$namespace-1'), 'sgt-1');
    expect('${EditSuggestionId.newId()}', startsWith('sgt-'));
  });

  test('ProviderId and VersionedExtensionId', () {
    expect('${const ProviderId()}', 'unknown');
    expect(const ProviderId().toStringWithoutVersion(), '');
    const id = ProviderId(
      extensionId: 'a',
      extensionVersion: '1',
      providerId: 'p',
    );
    expect('$id', 'a@1:p');
    expect(id.toStringWithoutVersion(), 'a:p');
    expect('${VersionedExtensionId.tryCreate('a', '1')}', 'a@1');
    expect(VersionedExtensionId.tryCreate('', '1'), isNull);
    expect(VersionedExtensionId.tryCreate('a', ''), isNull);
    expect(VersionedExtensionId.tryCreate(null, '1'), isNull);
    expect(VersionedExtensionId.tryCreate('a', null), isNull);
  });
}
