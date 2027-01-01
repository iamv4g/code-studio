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
