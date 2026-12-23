import '../../../base/common/event.dart';

/// The language of a text model, which can change after it was chosen.
///
/// Only this type, which the text model needs. The rest of upstream's file
/// comes with the service of languages.
abstract interface class ILanguageSelection {
  String get languageId;

  Event<String> get onDidChange;
}
