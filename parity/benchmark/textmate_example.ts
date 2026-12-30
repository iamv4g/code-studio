import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { type BalancedBracketSelectors, createGrammar } from '../../upstream_packages/vscode-textmate/src/grammar/grammar.js';
import { SyncRegistry } from '../../upstream_packages/vscode-textmate/src/registry.js';
import { Theme } from '../../upstream_packages/vscode-textmate/src/theme.js';

/** The same as in `textmate_example.dart`: a small grammar for a language like JavaScript. */
const grammarText = String.raw`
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
`;

/** Lines of code, the same as in `textmate_example.dart`. */
export const lines = [
	'import { value } from \'./some/module.js\';',
	'',
	'/** What a line of comment says, with some words. */',
	'export class Example extends Base {',
	'  private readonly items = new Map<string, number>();',
	'  constructor(name, size = 0x1f, factor = 1.5e3) {',
	'    super(name);',
	'    this.size = size * factor; // the size in all units',
	'    for (let i = 0; i < size; i++) {',
	'      if (this.items.has(name) && i !== 12) continue;',
	'      this.items.set(`${name}`, i ?? 1000);',
	'    }',
	'  }',
	'  @override',
	'  find(text) {',
	'    const match = /^[a-z]+\\/(\\d+)$/.exec(text.trim());',
	'    return match === null ? undefined : other(match[1], "found: \\"it\\"", \'one\');',
	'  }',
	'  every = async (first, second) => await first.map((item) => item.value + second.länge);',
	'                    deepIndentation.of(a.chain).that.goes.on(and, on);',
	'}',
];

const require = createRequire(import.meta.url);
const { loadWASM, createOnigScanner, createOnigString } = require('vscode-oniguruma');
const wasm = readFileSync(require.resolve('vscode-oniguruma/release/onig.wasm'));
await loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.length));
const onigLib = { createOnigScanner, createOnigString };
/** The same as in `textmate_example.dart`. */
/** The theme, or the same one with another color for strings. */
export const newTheme = (isOther = false) => Theme.createFromRawTheme({ settings: JSON.parse(`[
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
]`.replace('#777777', isOther ? '#123456' : '#777777')) });
export const registry = new SyncRegistry(newTheme(), Promise.resolve(onigLib));

export const newGrammar = (language = 0, brackets: BalancedBracketSelectors | null = null) => createGrammar('source.example', JSON.parse(grammarText), language, null, null, brackets, registry, onigLib);
