# contrib/folding

Which lines of a text can be folded, and which are.

## Regions (`foldingRanges.ts`)

- **No limit of 16,777,215 lines and none of 65,535 regions.** Upstream keeps two bits of its own in each line number and two bytes for a parent, and throws beyond that. A provider never gives so many, but with `foldingMaximumRegions` at 65,000 the regions that the user has made can come on top. Here the flags and the parents have lists of their own.
- **`mergeWith` is upstream's `sanitizeAndMerge`.** It works on the regions themselves, not on a list of objects made of them.
- **One class collects the regions of both providers,** `RegionCollector`. Upstream has one in each, which differ in the order of the regions and in the number of levels.
- **`FoldingLimit` stands for upstream's `FoldingLimitReporter` and `RangesLimitReporter`.** It tells its listeners only when something is new.
- **Regions that are deeper than the highest level of all are left out when there are too many,** also if nothing else is there. Upstream then gives back empty regions at a line 0 in their place. It takes more than 1000 spaces in front of a line.

## Regions by indentation (`indentRangeProvider.ts`)

- **The provider keeps the indentation of each line,** and whether a marker stands there. An edit brings only its own lines up to date, and if none of them has another indentation or marker the same regions are given back as the same object. Upstream reads the whole text again after each change. It costs four bytes for a line, 400 KB for 100,000 lines, only while folding is on and no language gives the regions.
- **A large text is read in parts of 10,000 lines,** the first at once and the others when nothing else is to be done. So the first reading holds up no key, also not with markers, which take longest.
- **An edit that the provider has not heard of yet** is seen by the version of the text: it then reads the whole text anew. This happens when a listener of the same edit asks for the regions before the provider is told.

## Regions of a language (`syntaxRangeProvider.ts`)

- **Providers that answer at once are not waited for.** Upstream goes through promises always.
- **The rank of a provider is the order of the list.** Ranges are only sorted when they are not in order already.
- **Nothing is asked of the indentation after a cancellation.** Upstream then reads the text and drops the result.

## Which regions are folded (`foldingModel.ts`)

- **The functions that fold are methods of `FoldingModel`.** Upstream has them beside the class.
- **After an edit only the decorations that are wrong are replaced.** Upstream removes all of them and adds all anew, each time. The model follows the edits by their lines: a region whose first and last line were not touched is known to be in its place without a question to the tree of decorations. After more than 16 edits since the regions were found, or a new text, it asks for each one. Letter after letter in one line is one edit.
- **"Go to Next Fold" in the last region of the text stays where it is,** also if that lies directly in the first region. Upstream reads behind the end of its list then and gets a line 0, which makes the first line of the text: seen in VS Code 1.151.1 with the cursor in line 3 of `a`, `  b`, `  c`, `    d`, while from line 1 of two regions it goes to the second one. The scenario `foldingModel` takes upstream's 0 as "no region".
- **A region is toggled once, also when it is named twice.** The regions come in any order; upstream sorts the list that it is given.
- **All regions but the ones around the cursor** are found in one pass. Upstream compares each region with each of these.
- **A saved state names each region with a sum of its first and last hidden line,** counted as upstream does, so that it is the same on each platform and in each run. Ranges that are not in the text are left out.

## Lines that are hidden (`hiddenRangeModel.ts`)

- **`follow` is upstream's `notifyChangeModelContent`.** The lines are told again after an edit that can have moved them, also when they are the same, as the view model has moved them by itself.
- **`adjustSelections` gives the new selections or null,** upstream changes the list and says whether it did.

## The controller and its commands (`folding.ts`, `foldingDecorations.ts`)

- **When the text is looked at.** At the opening and after a change of the language or an option it is as soon as nothing else is to be done; upstream waits 300 ms there too. While the user types it is 200 ms after the last key, and longer only for a provider that takes longer; upstream begins with 300 ms. A command right after an edit does not wait for the pause.
- **A command that waits for a provider is dropped when the text changes,** as in upstream. When only the provider changes it waits for the new one; upstream drops it then too. Whoever does not answer holds no command after that. A command that runs while a provider is asked waits for its answer too.
- **Another `foldingMaximumRegions` leaves folded what is folded.** Upstream begins anew and unfolds all.
- **Another size of a tab is another indentation,** and the regions are found again. Upstream does so only after the next edit.
- **No timer runs for a cursor that moves where it can be seen.** Upstream starts one after each move while anything is folded. After an edit that changes lines one runs here too, until it is known again which lines are hidden.
- **A state that is restored with a cursor in a folded region unfolds it.** Before the text was looked at for the first time that look does it, as in upstream. Later it takes 200 ms, as for a cursor that gets there, and upstream waits for the next move or edit.
- **`IEditorContributionWithState` is a part of an editor whose state is in `EditorViewState`.** Upstream asks each contribution for `saveViewState`.
- **`FoldingController.setFoldingRangeProviderSelector` is not there.** With it VS Code has the setting `editor.defaultFoldingRangeProvider`. An application that wants one provider registers only that one.
- **Hidden lines:** the scenario `folding` sets them in upstream even when the regions are the same, see `setHiddenAreas` in [view_model.md](view_model.md).

## What is shown (`foldingDecorations.ts`, `folding.css`)

- **The arrows are drawn,** not letters of a font: `fonaco` brings no font. Size, place and strength are those of Codicon, compared with what Chrome paints with the font and the styles of VS Code. Each is a `FoldingArrow` of a `DecorationStyle`, so an application can give its own look for the classes, such as `codicon-folding-expanded`.
- **They come and go with the mouse over the margin** in half a second, as in VS Code, and at once if the system asks for less movement. A frame is asked for only while they fade, and not at all if none is in view or all are always there.
- **A click counts only on the arrow.** What is beside it in its lane belongs to the text, as in VS Code. Below the text a click in the lane does nothing. In VS Code it unfolds the last region if that is folded: seen in 1.151.1, where a click beside the arrow leaves it as it is.
- **Who rests the mouse sees what is under it now.** After a frame in which the text or the margin has changed, the pointer and the arrows are looked up again, as a browser does.
- **What stands for the folded lines is a `PartStyle.placeholder`,** the text `⋯` with room at each side. Any class of an `afterContentClassName` can have one.
- **A finger folds with the arrow,** but does not unfold behind the line: there it places the cursor, as in VS Code.
- **A screen reader is not told of the arrows,** as in VS Code, where the margin is hidden from it. It has the commands and their keys.
- **The text beside the mouse is missing,** "Click to expand the range." `fonaco` has none for decorations yet. The decorations have it in `linesDecorationsTooltip`.
