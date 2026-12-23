import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { AnnotatedString, AnnotationsUpdate, IAnnotationUpdate } from '../../upstream/src/vs/editor/common/model/tokens/annotations.js';
import { RawEdit, toEdit } from './stringEdit.js';

type RawAnnotation = [gap: number, length: number, value: string | null];

interface Input {
	annotations: RawAnnotation[];
	update: RawAnnotation[];
	rebased: RawAnnotation[];
	edits: RawEdit[];
	queries: [number, number][];
}

function parse(raw: RawAnnotation[]): IAnnotationUpdate<string>[] {
	let end = 0;
	return raw.map(([gap, length, value]) => {
		const start = end + gap;
		end = start + length;
		return { range: new OffsetRange(start, end), annotation: value ?? undefined };
	});
}

const show = (annotations: IAnnotationUpdate<string>[]) =>
	annotations.map(({ range, annotation }) => [range.start, range.endExclusive, annotation ?? null]);

export function annotations(input: Input): unknown {
	const string = new AnnotatedString<string>(parse(input.annotations).map(({ range, annotation }) => ({ range, annotation: annotation ?? 'none' })));
	const copy = string.clone();
	const rebased = AnnotationsUpdate.create(parse(input.rebased));
	const result: unknown[] = [];
	// Upstream then counts from the end of the list; see port/notes/model.md.
	const isLeftOut = (start: number) => {
		const first = string.getAllAnnotations()[0]?.range;
		return first !== undefined && first.isEmpty && first.start === start;
	};
	const set = (update: AnnotationsUpdate<string>) => {
		for (const annotation of update.annotations) {
			if (!isLeftOut(annotation.range.start)) {
				string.setAnnotations(AnnotationsUpdate.create([annotation]));
			}
		}
	};
	const query = () => {
		for (const [start, length] of input.queries) {
			if (!isLeftOut(start)) {
				result.push(show(string.getAnnotationsIntersecting(OffsetRange.ofStartAndLength(start, length))));
			}
		}
	};

	query();
	set(AnnotationsUpdate.create(parse(input.update)));
	result.push(show(string.getAllAnnotations()));
	query();
	for (const raw of input.edits) {
		const edit = toEdit(raw, 24);
		result.push(show(string.applyEdit(edit)), show(string.getAllAnnotations()));
		rebased.rebase(edit);
		result.push(show(rebased.annotations));
	}
	set(rebased);
	return [...result, show(string.getAllAnnotations()), show(copy.getAllAnnotations())];
}
