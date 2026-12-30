/// What one needs to write a tokenizer, beside `donaco.dart`.
///
/// It is for a package that colors code: it implements `ITokenizationSupport` and gives
/// that to the `tokenizationRegistry`.
library;

export 'src/editor/common/encoded_token_attributes.dart'
    show LanguageId, StandardTokenType;
export 'src/editor/common/languages.dart'
    show
        FontToken,
        IBackgroundTokenizationStore,
        IBackgroundTokenizer,
        ILanguageIdCodec,
        ILazyTokenizationSupport;
export 'src/editor/common/languages/null_tokenize.dart'
    show nullTokenizeEncoded;
