/// Colors the code in an editor of `donaco` by TextMate grammars, as VS Code does.
///
/// An application makes one [TextMateColoring] and adds a [TextMateLanguage] for each
/// language. It brings the grammars and the [TextMateTheme] itself.
library;

import 'src/coloring.dart';
import 'src/theme.dart';

export 'package:dextmate/dextmate.dart' show packGrammar;
export 'package:donaco/tokenizer.dart' show StandardTokenType;

export 'src/coloring.dart';
export 'src/theme.dart';
