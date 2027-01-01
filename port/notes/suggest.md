# contrib/suggest

The list is filtered and sorted again with each letter, with up to 100,000 items. So the work of a letter is what this port is built around.

## How well a word fits (`filters.ts`)

- **A `FuzzyPattern` is what was typed, and is asked about each word.** Upstream is told both each time, and with a mistake in the order of two letters it makes the other patterns again for each word. Here they are made once.
- **The score is worked out without the places of the characters.** Upstream gives both for each word, and only the 12 rows that are shown need the places. `scoreOf` looks only at the places of a word that have the character, `matchIn` fills the whole table. The scenario `fuzzyScore` compares both with upstream.
- `FuzzyScoreOptions.default` is the default of the parameters. `anyScore` is `anyMatchIn`.

## Options

- **The 27 options `showMethods` to `showIssues` are one set, `EditorSuggestOptions.hiddenKinds`.** In the settings they keep their names. `showColors` hides both kinds of color, as upstream.
- **`snippetsPreventQuickSuggestions` is off if it is missing.** Upstream then takes the default of `filterGraceful`, which is on. That does not show in VS Code, because its settings always have a value, but it would to an application that gives an object with other members.
