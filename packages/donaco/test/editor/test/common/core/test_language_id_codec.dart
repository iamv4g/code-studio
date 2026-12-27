import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';

/// Knows the languages `null` and `plaintext`, and gives numbers to others when
/// it meets them.
///
/// Unlike the `LanguageIdCodec` of the application, which knows only the languages
/// that are registered.
class TestLanguageIdCodec implements ILanguageIdCodec {
  final List<String> _languages = ['null', 'plaintext'];

  @override
  LanguageId encodeLanguageId(String languageId) {
    if (!_languages.contains(languageId)) {
      _languages.add(languageId);
    }
    return LanguageId(_languages.indexOf(languageId));
  }

  @override
  String decodeLanguageId(LanguageId languageId) =>
      _languages.elementAtOrNull(languageId.value) ?? 'null';
}
