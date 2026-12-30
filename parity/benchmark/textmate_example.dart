/// The same as in `textmate_example.ts`: a small grammar for a language like
/// JavaScript, lines of code, and the rules of a theme.
library;

const kExampleGrammar = r'''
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

const kExampleLines = [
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

const kExampleTheme = '''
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
