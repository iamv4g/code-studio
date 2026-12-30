/// Colors code by TextMate grammars, with the same tokens as VS Code.
///
/// A [GrammarRegistry] loads a [Grammar], which finds the scopes in a line. A
/// [TokenEncoder] makes the numbers for an editor of them, with a [TokenTheme] and
/// what a [GrammarConfiguration] says of the language.
library;

import 'src/grammar/grammar.dart';
import 'src/grammar/token_encoder.dart';
import 'src/registry.dart';
import 'src/theme.dart';

export 'src/encoded_token_attributes.dart';
export 'src/grammar/grammar.dart';
export 'src/grammar/line_state.dart';
export 'src/grammar/scope.dart' show Scope;
export 'src/grammar/scope_attributes.dart' show FontAttributes;
export 'src/grammar/token_encoder.dart';
export 'src/grammar/tokenize_string.dart' show LineToken;
export 'src/packed_grammar.dart' show packGrammar;
export 'src/registry.dart';
export 'src/theme.dart' show RawTheme, TokenTheme;
