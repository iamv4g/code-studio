# Notes

One file per area. Each entry says what was decided or found, why, and which upstream file it concerns.

- [style.md](style.md): how a port uses the Dart language.
- [naming.md](naming.md): names that cannot be the same as upstream's.
- [base.md](base.md): `src/vs/base/common`.
- [core.md](core.md): `common/core`.
- [model.md](model.md): `common/model`.
- [cursor.md](cursor.md): `common/cursor`, `cursorCommon.ts` and the options of the editor.
- [find.md](find.md): `contrib/find`, searching and replacing.
- [folding.md](folding.md): `contrib/folding`, the regions that can be folded.
- [snippet.md](snippet.md): `contrib/snippet`, text with places to type in.
- [suggest.md](suggest.md): `contrib/suggest`, the list of suggestions, and the fuzzy score.
- [view_model.md](view_model.md): `common/viewModel`, `common/viewLayout` and `modelLineProjectionData.ts`.
- [diff.md](diff.md): `common/diff` and `src/vs/base/common/diff`, the comparison of two texts.
- [tokens.md](tokens.md): `common/tokens` and `encodedTokenAttributes.ts`.
- [languages.md](languages.md): `common/languages`.
- [coloring.md](coloring.md): `dextmate`, coloring by TextMate grammars, with its regular expressions, and `avide_textmate`, which gives the colors to the editor.
- [platform.md](platform.md): `src/vs/platform` and `nls.ts`.
- [speed.md](speed.md): measurements against upstream, and what the platforms make slow.
- [vm.md](vm.md): a fault of the Dart VM, and the rule that keeps it away.
- [view.md](view.md): what `fonaco` takes from `src/vs/editor/browser`, and in which order.
- [glyph_atlas.md](glyph_atlas.md): the images that plain text is drawn from, what they repeat of the engine, and how the picture is compared.
