# The font of the tests

`JetBrainsMono-Regular.ttf` is JetBrains Mono 2.304, as it is in `JetBrainsMono-2.304.zip` of its [release](https://github.com/JetBrains/JetBrainsMono/releases/tag/v2.304). It is under the SIL Open Font License 1.1, see `OFL.txt`.

SHA-256: `a0bf60ef0f83c5ed4d7a75d45838548b1f6873372dfac88f71804491898d138f`. A test compares it, because a changed font would change every place that a test measures.

It is here so that each machine measures the same widths. All its characters are 600/1000 em wide, apart from the marks that stand on another character and have no width. It has the letters of Vietnamese, also those made of several characters, and it has ligatures. It has no Chinese: a test must not depend on the width of such characters, which come from a font of the system.

Only tests use it. `fonaco` ships no font, and `.pubignore` keeps the tests out of the package.
