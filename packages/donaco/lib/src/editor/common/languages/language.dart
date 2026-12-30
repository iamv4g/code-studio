import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/uri.dart';
import '../languages.dart';

/// What is known about a language.
class const LanguageExtensionPoint({
  required final String id,
  final List<String>? extensions,
  final List<String>? filenames,
  final List<String>? filenamePatterns,
  final String? firstLine,
  final List<String>? aliases,
  final List<String>? mimetypes,
  final ResourceUri? configuration,
  final LanguageIcon? icon,
});

/// The language of a text model, which can change after it was chosen.
abstract interface class ILanguageSelection {
  String get languageId;

  Event<String> get onDidChange;
}

class const LanguageNameIdPair({
  required final String languageName,
  required final String languageId,
});

class const LanguageIcon({
  required final ResourceUri light,
  required final ResourceUri dark,
});

abstract interface class ILanguageService {
  /// A codec which can encode and decode a string `languageId` as a number.
  ILanguageIdCodec get languageIdCodec;

  /// An event emitted when basic language features are requested for the first
  /// time.
  /// This event is emitted when embedded languages are encountered (e.g. JS code
  /// block inside Markdown) or when a language is associated to a text model.
  ///
  /// **Note**: Basic language features refers to language configuration related
  /// features.
  /// **Note**: This event is a superset of [onDidRequestRichLanguageFeatures]
  Event<String> get onDidRequestBasicLanguageFeatures;

  /// An event emitted when rich language features are requested for the first
  /// time.
  /// This event is emitted when a language is associated to a text model.
  ///
  /// **Note**: Rich language features refers to tokenizers, language features
  /// based on providers, etc.
  /// **Note**: This event is a subset of [onDidRequestBasicLanguageFeatures]
  Event<String> get onDidRequestRichLanguageFeatures;

  /// An event emitted when languages have changed.
  Event<void> get onDidChange;

  /// Register a language.
  IDisposable registerLanguage(LanguageExtensionPoint definition);

  /// Check if [languageId] is registered.
  bool isRegisteredLanguageId(String languageId);

  /// Get a list of all registered languages.
  List<String> get registeredLanguageIds;

  /// Get a list of all registered languages with a name.
  /// If a language is explicitly registered without a name, it will not be part
  /// of the result.
  /// The result is sorted using by name case insensitive.
  List<LanguageNameIdPair> get sortedRegisteredLanguageNames;

  /// Get the preferred language name for a language.
  String? getLanguageName(String languageId);

  /// Get the mimetype for a language.
  String? getMimeType(String languageId);

  /// Get the default icon for the language.
  LanguageIcon? getIcon(String languageId);

  /// Get all file extensions for a language.
  List<String> getExtensions(String languageId);

  /// Get all file names for a language.
  List<String> getFilenames(String languageId);

  /// Get all language configuration files for a language.
  List<ResourceUri> getConfigurationFiles(String languageId);

  /// Look up a language by its name case insensitive.
  String? getLanguageIdByLanguageName(String languageName);

  /// Look up a language by its mime type.
  String? getLanguageIdByMimeType(String? mimeType);

  /// Guess the language id for a resource.
  String? guessLanguageIdByFilepathOrFirstLine(
    ResourceUri resource, [
    String? firstLine,
  ]);

  /// Will fall back to 'plaintext' if [languageId] is unknown.
  ILanguageSelection createById(String? languageId);

  /// Will fall back to 'plaintext' if [mimeType] is unknown.
  ILanguageSelection createByMimeType(String? mimeType);

  /// Will fall back to 'plaintext' if the `languageId` cannot be determined.
  ILanguageSelection createByFilepathOrFirstLine(
    ResourceUri? resource, [
    String? firstLine,
  ]);

  /// Request basic language features for a language.
  void requestBasicLanguageFeatures(String languageId);

  /// Request rich language features for a language.
  void requestRichLanguageFeatures(String languageId);

  /// Whether somebody has requested the rich features of [languageId].
  ///
  /// They are requested once. So whoever adds a tokenizer later has to ask this,
  /// and to create it at once if a text waits for it.
  bool hasRequestedRichLanguageFeatures(String languageId);
}
