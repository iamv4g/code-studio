import '../../../base/common/errors.dart';
import '../../../base/common/event.dart';
import '../../../base/common/observable.dart';
import '../../../base/common/uri.dart';
import '../languages.dart';
import '../languages/language.dart';
import '../languages/modes_registry.dart';
import 'languages_registry.dart';

/// The languages of an application.
class LanguageService({super.warnsOnOverwrite})
    extends LanguagesRegistry
    implements ILanguageService {
  this {
    registerDisposable(_onDidRequestBasicLanguageFeatures);
    registerDisposable(_onDidRequestRichLanguageFeatures);
  }

  final _onDidRequestBasicLanguageFeatures = Emitter<String>();
  @override
  Event<String> get onDidRequestBasicLanguageFeatures =>
      _onDidRequestBasicLanguageFeatures.event;

  final _onDidRequestRichLanguageFeatures = Emitter<String>();
  @override
  Event<String> get onDidRequestRichLanguageFeatures =>
      _onDidRequestRichLanguageFeatures.event;

  /// All selections that somebody listens to share one listener.
  late final IObservable<void> _languagesChanged = observableSignalFromEvent(
    onDidChange,
  );

  final Set<String> _requestedBasicLanguages = {};
  final Set<String> _requestedRichLanguages = {};

  ILanguageSelection _select(String? Function() find) => _LanguageSelection(
    _languagesChanged.map((_, _) {
      final languageId = find();
      return languageId != null && isRegisteredLanguageId(languageId)
          ? languageId
          : kPlaintextLanguageId;
    }),
  );

  @override
  ILanguageSelection createById(String? languageId) =>
      _select(() => languageId);

  @override
  ILanguageSelection createByMimeType(String? mimeType) =>
      _select(() => getLanguageIdByMimeType(mimeType));

  @override
  ILanguageSelection createByFilepathOrFirstLine(
    ResourceUri? resource, [
    String? firstLine,
  ]) =>
      _select(() => guessLanguageIdByFilepathOrFirstLine(resource, firstLine));

  @override
  void requestBasicLanguageFeatures(String languageId) {
    if (_requestedBasicLanguages.add(languageId)) {
      _onDidRequestBasicLanguageFeatures.fire(languageId);
    }
  }

  @override
  void requestRichLanguageFeatures(String languageId) {
    if (_requestedRichLanguages.add(languageId)) {
      requestBasicLanguageFeatures(languageId);
      // Ensure tokenizers are created
      tokenizationRegistry
          .getOrCreate(languageId)
          .then<void>((_) {}, onError: onUnexpectedError);
      _onDidRequestRichLanguageFeatures.fire(languageId);
    }
  }

  @override
  bool hasRequestedRichLanguageFeatures(String languageId) =>
      _requestedRichLanguages.contains(languageId);
}

class _LanguageSelection(final IObservable<String> _value)
    implements ILanguageSelection {
  @override
  late final Event<String> onDidChange = .fromObservable(_value);

  @override
  String get languageId => _value.get();
}
