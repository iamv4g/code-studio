# tonaco

The coloring of code by TextMate grammars, as VS Code does it, in pure Dart: the same grammar gives the same tokens. It plugs into `donaco`, which works without it, so that an app that does not color does not carry it.

So far it has the regular expressions: they take the syntax of Oniguruma, which the grammars are written in. See the [ledger](../../port/README.md) for the state of each module.
