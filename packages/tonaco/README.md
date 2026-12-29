# tonaco

The coloring of code by TextMate grammars, as VS Code does it, in pure Dart: the same grammar gives the same tokens. It plugs into `donaco`, which works without it, so that an app that does not color does not carry it.

So far it has the regular expressions, and the scanner that finds which of many matches first in a line: they take the syntax of Oniguruma, which the grammars are written in. See [port/notes/coloring.md](../../port/notes/coloring.md) for what they do in another way.
