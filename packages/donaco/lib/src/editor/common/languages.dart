import 'encoded_token_attributes.dart';

/// Turns the names of languages into the numbers that tokens store, and back.
abstract interface class ILanguageIdCodec {
  LanguageId encodeLanguageId(String languageId);

  String decodeLanguageId(LanguageId languageId);
}
