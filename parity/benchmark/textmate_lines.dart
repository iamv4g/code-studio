import 'dart:convert';

import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/grammar/token_encoder.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/rule.dart';
import 'package:dextmate/src/theme.dart';

import 'measure.dart';

/// The same as in `textmate_lines.ts`: a small grammar for a language like
/// JavaScript.
const _kGrammar = r'''
{
 "scopeName": "source.example",
 "patterns": [
  {
   "include": "#comment"
  },
  {
   "include": "#class"
  },
  {
   "include": "#statement"
  }
 ],
 "repository": {
  "comment": {
   "patterns": [
    {
     "begin": "/\\*\\*?(?!/)",
     "end": "\\*/",
     "name": "comment.block.example",
     "captures": {
      "0": {
       "name": "punctuation.definition.comment.example"
      }
     }
    },
    {
     "match": "(//).*$",
     "name": "comment.line.example",
     "captures": {
      "1": {
       "name": "punctuation.definition.comment.example"
      }
     }
    }
   ]
  },
  "class": {
   "begin": "\\b(class|interface|enum)\\s+([A-Za-z_$][\\w$]*)(?:\\s+(extends)\\s+([A-Za-z_$][\\w$]*))?",
   "beginCaptures": {
    "1": {
     "name": "storage.type.$1.example"
    },
    "2": {
     "name": "entity.name.type.example"
    },
    "3": {
     "name": "storage.modifier.example"
    },
    "4": {
     "name": "entity.other.inherited-class.example"
    }
   },
   "end": "(?<=\\})",
   "name": "meta.class.example",
   "patterns": [
    {
     "begin": "\\{",
     "end": "\\}",
     "name": "meta.body.example",
     "patterns": [
      {
       "include": "#comment"
      },
      {
       "include": "#method"
      },
      {
       "include": "#statement"
      }
     ]
    }
   ]
  },
  "method": {
   "begin": "^\\s*(?!(?:if|for|while|switch|catch)\\b)(?:(async)\\s+)?([A-Za-z_$][\\w$]*)\\s*(?=\\([^()]*(?:\\([^()]*\\)[^()]*)*\\)\\s*\\{)",
   "beginCaptures": {
    "1": {
     "name": "storage.modifier.example"
    },
    "2": {
     "name": "entity.name.function.example"
    }
   },
   "end": "(?<=\\})",
   "name": "meta.method.example",
   "patterns": [
    {
     "include": "#parens"
    },
    {
     "include": "#block"
    }
   ]
  },
  "block": {
   "begin": "\\{",
   "end": "\\}",
   "name": "meta.block.example",
   "patterns": [
    {
     "include": "#statement"
    }
   ]
  },
  "parens": {
   "begin": "\\(",
   "end": "\\)",
   "name": "meta.parens.example",
   "patterns": [
    {
     "include": "#expression"
    }
   ]
  },
  "statement": {
   "patterns": [
    {
     "include": "#comment"
    },
    {
     "include": "#block"
    },
    {
     "match": "^\\s*(import)\\b|\\b(from)\\b",
     "captures": {
      "1": {
       "name": "keyword.control.import.example"
      },
      "2": {
       "name": "keyword.control.from.example"
      }
     }
    },
    {
     "match": "\\b(?:if|else|for|while|do|switch|case|default|break|continue|return|throw|try|catch|finally)\\b",
     "name": "keyword.control.example"
    },
    {
     "match": "(?<![\\w$.])(?:var|let|const|final|static|public|private|readonly|abstract|async|await|new|export)(?![\\w$])",
     "name": "storage.modifier.example"
    },
    {
     "include": "#expression"
    }
   ]
  },
  "expression": {
   "patterns": [
    {
     "include": "#comment"
    },
    {
     "include": "#parens"
    },
    {
     "include": "#string"
    },
    {
     "match": "(?<=[=(,\\[!&|?:]|^|return)\\s*(/)((?![/*])(?:[^/\\\\\\[\\n]|\\\\.|\\[(?:[^\\]\\\\\\n]|\\\\.)*\\])+)(/)([gimsuy]*)",
     "name": "string.regexp.example",
     "captures": {
      "1": {
       "name": "punctuation.definition.string.begin.example"
      },
      "2": {
       "patterns": [
        {
         "match": "\\\\.",
         "name": "constant.character.escape.example"
        },
        {
         "match": "[+*?]",
         "name": "keyword.operator.quantifier.example"
        }
       ]
      },
      "4": {
       "name": "keyword.other.example"
      }
     }
    },
    {
     "match": "(?<!\\.)\\b(?:true|false|null|undefined|this|super)\\b",
     "name": "constant.language.example"
    },
    {
     "match": "\\b0[xX]\\h[\\h_]*\\b|(?<![\\w$])\\d[\\d_]*(?:\\.\\d+)?(?:[eE][+-]?\\d+)?\\b",
     "name": "constant.numeric.example"
    },
    {
     "match": "([A-Za-z_$][\\w$]*)\\s*(?=\\()",
     "captures": {
      "1": {
       "name": "entity.name.function.example"
      }
     }
    },
    {
     "match": "(\\.)\\s*([A-Za-z_$][\\w$]*)",
     "captures": {
      "1": {
       "name": "punctuation.accessor.example"
      },
      "2": {
       "name": "variable.other.property.example"
      }
     }
    },
    {
     "match": "=>|===?|!==?|<=|>=|&&|\\|\\||\\?\\?|[-+*/%&|^~<>=!?]",
     "name": "keyword.operator.example"
    },
    {
     "match": "[;,:]",
     "name": "punctuation.separator.example"
    },
    {
     "match": "\\b[A-Z][\\w$]*\\b",
     "name": "entity.name.type.example"
    },
    {
     "match": "[A-Za-z_$][\\w$]*",
     "name": "variable.other.example"
    }
   ]
  },
  "string": {
   "patterns": [
    {
     "begin": "([\"'])",
     "end": "\\1|$",
     "name": "string.quoted.example",
     "patterns": [
      {
       "match": "\\\\.",
       "name": "constant.character.escape.example"
      }
     ]
    },
    {
     "begin": "\\x60",
     "end": "\\x60",
     "name": "string.template.example",
     "patterns": [
      {
       "begin": "\\$\\{",
       "end": "\\}",
       "name": "meta.embedded.example",
       "patterns": [
        {
         "include": "#expression"
        }
       ]
      }
     ]
    }
   ]
  }
 }
}
''';

/// Lines of code, the same as in `textmate_lines.ts`.
const _kLines = [
  r"import { value } from './some/module.js';",
  r'',
  r'/** What a line of comment says, with some words. */',
  r'export class Example extends Base {',
  r'  private readonly items = new Map<string, number>();',
  r'  constructor(name, size = 0x1f, factor = 1.5e3) {',
  r'    super(name);',
  r'    this.size = size * factor; // the size in all units',
  r'    for (let i = 0; i < size; i++) {',
  r'      if (this.items.has(name) && i !== 12) continue;',
  r'      this.items.set(`${name}`, i ?? 1000);',
  r'    }',
  r'  }',
  r'  @override',
  r'  find(text) {',
  r'    const match = /^[a-z]+\/(\d+)$/.exec(text.trim());',
  r'''    return match === null ? undefined : other(match[1], "found: \"it\"", 'one');''',
  r'  }',
  r'  every = async (first, second) => await first.map((item) => item.value + second.länge);',
  r'                    deepIndentation.of(a.chain).that.goes.on(and, on);',
  r'}',
];

class const _Repository() implements IGrammarRepository {
  @override
  bool has(String scopeName) => false;

  @override
  RawGrammar? lookup(String scopeName) => null;

  @override
  List<String> injections(String scopeName) => const [];
}

Grammar _newGrammar() => Grammar(
  RawGrammar(jsonDecode(_kGrammar) as Map<String, Object?>),
  const _Repository(),
);

int _tokens(Grammar grammar, TokenEncoder encoder, Iterable<String> lines) {
  LineState? state;
  var sum = 0;
  for (final line in lines) {
    final result = grammar.tokenizeLine(line, state);
    state = result.state;
    sum += encoder.encode(result).tokens.length ~/ 2;
  }
  return sum;
}

/// The same as in `textmate_lines.ts`.
const _kTheme = '''
[
 {"settings": {"foreground": "#111111", "background": "#EEEEEE"}},
 {"scope": "comment, punctuation.definition.comment", "settings": {"foreground": "#222222", "fontStyle": "italic"}},
 {"scope": ["keyword", "storage"], "settings": {"foreground": "#333333"}},
 {"scope": "storage.type", "settings": {"foreground": "#444444"}},
 {"scope": "entity.name.function", "settings": {"foreground": "#555555"}},
 {"scope": "entity.name.type, entity.other.inherited-class", "settings": {"foreground": "#666666"}},
 {"scope": "string", "settings": {"foreground": "#777777"}},
 {"scope": "constant.numeric", "settings": {"foreground": "#888888"}},
 {"scope": "string constant.character.escape", "settings": {"foreground": "#999999"}},
 {"scope": "meta.class meta.method keyword.control", "settings": {"fontStyle": "bold"}},
 {"scope": "meta.block variable", "settings": {"foreground": "#AAAAAA"}}
]
''';

TokenEncoder _newEncoder() => TokenEncoder(
  TokenTheme.parse(RawTheme({'settings': jsonDecode(_kTheme)})),
  const GrammarConfiguration(),
);

void main() {
  final grammar = _newGrammar();
  final encoder = _newEncoder();
  final found = <TokenizedLine>[];
  LineState? state;
  var text = '';
  for (final line in _kLines) {
    final result = grammar.tokenizeLine(line, state);
    found.add(result);
    state = result.state;
    for (final token in result.tokens) {
      text += '${token.start} ${token.scope} ';
    }
  }
  var sum = 0;
  for (final unit in text.codeUnits) {
    sum = (sum * 31 + unit) % 1000003;
  }
  check('scopes', sum);
  var numbers = 0;
  for (final line in found) {
    for (final number in encoder.encode(line).tokens) {
      numbers = (numbers * 31 + number) % 1000003;
    }
  }
  check('numbers', numbers);

  measure('lines: the names of the scopes of one', _kLines.length, (_) {
    LineState? state;
    for (final line in _kLines) {
      final result = grammar.tokenizeLine(line, state);
      state = result.state;
      for (final token in result.tokens) {
        sum += token.scope.names.length & 1;
      }
    }
  });
  measure('lines: the tokens of one', _kLines.length, (_) {
    sum += _tokens(grammar, encoder, _kLines) & 1;
  });
  measure('new: a grammar with its first line', 1, (_) {
    sum += _tokens(_newGrammar(), encoder, _kLines.take(1)) & 1;
  });
  measure('new: a grammar with all lines', 1, (_) {
    sum += _tokens(_newGrammar(), encoder, _kLines) & 1;
  });
  measure('theme: another one for a line', _kLines.length, (_) {
    final encoder = _newEncoder();
    for (final line in found) {
      sum += encoder.encode(line).tokens.length & 1;
    }
  });
  keep(sum);
}
