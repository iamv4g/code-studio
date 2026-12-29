# dextmate

The coloring of code by TextMate grammars, as VS Code does it, in pure Dart: the same grammar gives the same tokens. It plugs into `donaco`, which works without it, so that an app that does not color does not carry it.

So far it has the regular expressions in the syntax of Oniguruma, which the grammars are written in, the scanner that finds which of many matches first in a line, the rules that a grammar has, the scopes that they give to a line, the registry that loads grammars, and the themes. See [port/notes/coloring.md](../../port/notes/coloring.md) for what they do in another way.
