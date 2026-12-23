import 'dart:collection';

import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import 'language.dart';

/// The languages that are there before any service.
class EditorModesRegistry() extends Disposable {
  this {
    registerDisposable(_onDidChangeLanguages);
  }

  final List<LanguageExtensionPoint> _languages = [];

  final _onDidChangeLanguages = Emitter<void>();
  Event<void> get onDidChangeLanguages => _onDidChangeLanguages.event;

  /// Adds [definition] until the result is disposed, which gives no event.
  IDisposable registerLanguage(LanguageExtensionPoint definition) {
    _languages.add(definition);
    _onDidChangeLanguages.fire(null);
    return markAsSingleton(toDisposable(() => _languages.remove(definition)));
  }

  late final List<LanguageExtensionPoint> languages = UnmodifiableListView(
    _languages,
  );
}

final EditorModesRegistry modesRegistry = markAsSingleton(EditorModesRegistry())
  ..registerLanguage(
    const LanguageExtensionPoint(
      id: kPlaintextLanguageId,
      extensions: [kPlaintextExtension],
      aliases: ['Plain Text', 'text'],
      mimetypes: ['text/plain'],
    ),
  );

const kPlaintextLanguageId = 'plaintext';
const kPlaintextExtension = '.txt';
