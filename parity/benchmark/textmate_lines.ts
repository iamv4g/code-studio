import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { createGrammar, type Grammar, type StateStackImpl } from '../../upstream_packages/vscode-textmate/src/grammar/grammar.js';
import { SyncRegistry } from '../../upstream_packages/vscode-textmate/src/registry.js';
import { Theme } from '../../upstream_packages/vscode-textmate/src/theme.js';
import { check, keep, measure } from './measure.js';

/** The same as in `textmate_lines.dart`: a small grammar for a language like JavaScript. */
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

/** Lines of code, the same as in `textmate_lines.dart`. */
const lines = [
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
/** The same as in `textmate_lines.dart`. */
const newTheme = () => Theme.createFromRawTheme({ settings: JSON.parse(`[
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
]`) });
const registry = new SyncRegistry(newTheme(), Promise.resolve(onigLib));

const newGrammar = () => createGrammar('source.example', JSON.parse(grammarText), 0, null, null, null, registry, onigLib);

/** Without the names of the scopes, as the editor asks for them. */
function tokens(grammar: Grammar, lines: string[]): number {
	let state: StateStackImpl | null = null;
	let sum = 0;
	for (const line of lines) {
		const result = grammar.tokenizeLine2(line, state);
		state = result.ruleStack;
		sum += result.tokens.length / 2;
	}
	return sum;
}

const grammar = newGrammar();
let state: StateStackImpl | null = null;
let text = '';
for (const line of lines) {
	const result = grammar.tokenizeLine(line, state);
	state = result.ruleStack;
	for (const token of result.tokens) { text += `${token.startIndex} ${token.scopes.join(' ')} `; }
}
let sum = 0;
for (let i = 0; i < text.length; i++) { sum = (sum * 31 + text.charCodeAt(i)) % 1000003; }
check('scopes', sum);
let numbers = 0;
state = null;
for (const line of lines) {
	const result = grammar.tokenizeLine2(line, state);
	state = result.ruleStack;
	for (const number of result.tokens) { numbers = (numbers * 31 + number) % 1000003; }
}
check('numbers', numbers);

measure('lines: the names of the scopes of one', lines.length, () => {
	let state: StateStackImpl | null = null;
	for (const line of lines) {
		const result = grammar.tokenizeLine(line, state);
		state = result.ruleStack;
		for (const token of result.tokens) { sum += token.scopes.length & 1; }
	}
});
measure('lines: the tokens of one', lines.length, () => {
	sum += tokens(grammar, lines) & 1;
});
measure('new: a grammar with its first line', 1, () => {
	const grammar = newGrammar();
	sum += tokens(grammar, lines.slice(0, 1)) & 1;
	grammar.dispose();
});
measure('new: a grammar with all lines', 1, () => {
	const grammar = newGrammar();
	sum += tokens(grammar, lines) & 1;
	grammar.dispose();
});
// Upstream has to go over the lines again.
measure('theme: another one for a line', lines.length, () => {
	registry.setTheme(newTheme());
	sum += tokens(grammar, lines) & 1;
});
keep(sum);
