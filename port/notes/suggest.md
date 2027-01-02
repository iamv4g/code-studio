# contrib/suggest

The list is filtered and sorted again with each letter, with up to 100,000 items. So the work of a letter is what this port is built around.

## How well a word fits (`filters.ts`)

- **A `FuzzyPattern` is what was typed, and is asked about each word.** Upstream is told both each time, and with a mistake in the order of two letters it makes the other patterns again for each word. Here they are made once.
- **The score is worked out without the places of the characters.** Upstream gives both for each word, and only the 12 rows that are shown need the places. `scoreOf` looks only at the places of a word that have the character, `matchIn` fills the whole table. The scenario `fuzzyScore` compares both with upstream.
- `FuzzyScoreOptions.default` is the default of the parameters. `anyScore` is `anyMatchIn`.

## Options

- **The 27 options `showMethods` to `showIssues` are one set, `EditorSuggestOptions.hiddenKinds`.** In the settings they keep their names. `showColors` hides both kinds of color, as upstream.
- **`snippetsPreventQuickSuggestions` is off if it is missing.** Upstream then takes the default of `filterGraceful`, which is on. That does not show in VS Code, because its settings always have a value, but it would to an application that gives an object with other members.

## The list while the user types (`completionModel.ts`)

- **`CompletionModel` works when somebody asks for `items`, or a slice at a time with `prepare`.** So a letter is never held up by a list of 100,000 items. That is also so for what comes before and after the filter: what is known about each item, the order, and with `SuggestMemory.select` the one to select, which looks only at the items that fit best, and at none if nothing was taken and no provider asks for one.
- **The score of an item and the characters that are marked are there when somebody reads the item.** The model keeps numbers in two arrays; upstream writes a list of numbers into each item, with each letter.
- **32 kinds of characters are a number in each item,** one bit for each letter from a to z. An item without one of the typed letters is left out with one comparison.
- **The order is counted, not compared:** score, distance and kind are small numbers. `WordDistance.of` therefore gives 2 for a word that is not there, upstream 2,097,152.
- **Typing less and then more looks at all items,** also if nobody asked for the list in between. Upstream then looks only at those of the longer word.
- `stats.pLabelLen` is `longestLabel`. Upstream wants to leave out the longest 15 %, but takes 0.85 off the count instead of multiplying with it, and so always gets the longest one.

## Asking the providers (`suggest.ts`)

- **A cancelled request ends at once.** Upstream waits for all providers, also for one that never answers. A list that comes later is disposed of.
- **An error of the provider of snippets is no answer.** Upstream then shows nothing at all.
- **The items come in the order of their providers**, if text, label and kind are the same. Upstream has the one first that answered first.
- **Making and sorting the items is done in slices of 4 ms.** `SuggestionSorter` compares three characters at a time. A list that is sorted already is looked at once.
- **`SuggestItem.resolve` asks again only if all who waited have given up.** Upstream uses the token of the first one, so that the second gets nothing if the first gives up.
- The range and the `sortText` that a provider left out are in `SuggestItem`, upstream writes them into the item of the provider.

## What was taken before (`suggestMemory.ts`)

- **The order stays after a start.** Upstream gives all entries of `recentlyUsed` the same age when it reads them, and turns the order of `recentlyUsedByPrefix` around, so that with 200 entries the newest ones are lost first.
- Both keep 300 entries. `recentlyUsed` of upstream goes down to 198 when there are more than 300, and `recentlyUsedByPrefix` has no end until the program ends. What is written is our own form.
- **`recentlyUsed` looks for white space at the end of the line, and not at the cursor.** That is a fault of upstream (`substr` with the end in place of the length), but its tests are made for it, so it stays. It shows only in the middle of a line.

## Words near the cursor (`wordDistance.ts`)

- **There are three distances.** Upstream counts the pairs of brackets, but ends at the innermost pair if the word is not inside of it, so that all words beside it are equally far.
- The words between the brackets are read in slices, upstream in its worker. Without the option `suggest.localityBonus`, which is off, nothing is read.

## Words of the open texts (`editorWorkerService.ts`, `editorWebWorker.ts`)

`WordSuggestions` is asked when no other provider has something, with the setting `editor.wordBasedSuggestions` as in VS Code. `EditorServices` registers it only together with `SuggestController`.

- **There is no worker.** `TextWords` reads a text in slices of 4 ms and keeps the words of each 256 lines. A change reads only the parts that it touches again; upstream reads the whole text for each list. Nothing is read or kept before somebody asks, and what is kept goes with the text.
- **Open texts** are those of `EditorServices.createText` that are not disposed of, and those that an editor shows.
- **It can have some more than 10,000 words, but never more than twice as many from one text.** Upstream ends at once, this one after a part of 256 lines or at 10,001 words in one part. Which words are left out of a longer list can differ.
- One turn is longer than 4 ms if a single word has millions of characters (30 ms for 10 million), or if a definition of another form finds nothing in such a line.
- `offWithInlineSuggestions`, which is the default, is the same as `matchingDocuments`, because inline completions are out of scope. In VS Code it turns the words off where inline completions are on.
- **Most definitions of a word are read without their expression.** They have the form `(-?\d*\.\d\w*)|([^…\s]+)`, for which `WordFinder` has a loop. Ahead of time the engine for expressions of Dart takes several times as long.
- As upstream: a provider that is registered for `*` is asked together with the words, and not before them.

## While the user types (`suggestModel.ts`)

- **An answer belongs to its request.** Everything of a list is in one `_Session`, and what comes for another one is disposed of. Upstream looks only whether some list is wanted when it had to wait for the clipboard, so that an old list can replace a newer one.
- **The clipboard holds up nothing for more than half a second.** If it does not answer, or may not be read, the snippet gets no text from it. Upstream shows no list at all then.
- **A long list is filtered in slices of 4 ms, of which the one within the key has 2.** A letter that comes in between begins anew, and what fitted last stays until then. Who takes an item calls `finishFilter` first.
- **No timer runs if no provider knows the language.** Upstream waits, and then finds nobody.
- **The snippets that count are those of now.** Upstream notes who gives them when another provider comes or goes.
- `quickSuggestions` can be `offWhenInlineCompletions`. There are no inline completions here, so that it is the same as `on`.
- **With another language or text the cursor is taken anew.** Upstream goes on comparing with where it was before, so that the next Backspace can look like typing.
- The scenario `suggestModel` lets a user type, delete, compose, move and undo in both editors, with providers that answer now, late, with nothing or with an error.

## The list without a picture (`suggestWidget.ts`)

- **`SuggestList` has what the widget of upstream knows and a view only draws:** which items there are, which one has the focus, how far the list is scrolled, whether more is shown about an item, and what a screen reader says. Distances are in items, so that it needs no height of a line; the view sets `visibleCount`.
- **With "No suggestions." Enter begins a line.** After a list that had items, upstream still believes that one of them has the focus. Enter then only closes the message.
- **The keys go to the details only if there are some.** Upstream gives them to an empty box, and the editor does not get them.
- **Nothing waits for 100 ms after the list has opened.** Upstream needs that for the commit characters, which here ask for the item with the focus.
- Whether the details are open is kept for all editors, with what the user took before, in `SuggestMemory`.

## Taking an item (`suggestController.ts`)

- **`SuggestController` is not yet in `EditorServices.defaultContributions`.** Enter and Tab would take items that nobody sees. The view of the list adds it.
- **The keys ask when they are pressed.** Upstream keeps keys of its context up to date with each move of the focus and of the cursor, so that Enter goes by an option or a text that was there before.
- **A key is for what was typed before it.** While a long list is still filtered the one before is shown, so the conditions of the keys finish that first. Typing alone never waits.
- **A commit character takes only the item with the focus.** If the list goes on without a focus, upstream takes the one that had it last.
- **What came behind the cursor is a number that follows the changes.** Upstream has a decoration for it, and setting one tells of moves of the cursor that are still held back: a second list then begins within the first.
- **Tab without a list leaves nothing behind.** If nothing fits and the user has typed on, upstream shows "Loading..." until something else happens.
- **The next item after Tab is for the text as it was.** Upstream takes back the last step even if somebody else made it, and measures with the list that came since. Here such a change ends it. If there is no other item, nothing is done.
- **The late edits of an item end when Tab puts another one there.** Upstream ends only those of the first one.
- **Edits of a provider that are not valid are reported, and the item goes in.** Two that overlap throw, and upstream then inserts nothing.
- **Edits that come late hold on to nothing.** When the text goes, or is set anew, the provider is told that nobody waits, and its answer is dropped.
- **"Show More" is offered only if there is more,** or if the provider can be asked. Upstream offers it for each item without a detail.
- The scenario `suggestController` lets a user take items with snippets, other edits, commands and commit characters, with several cursors, and compares text, cursors and the place in the list.
