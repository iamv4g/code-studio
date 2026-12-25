import { Scrollable } from '../../upstream/src/vs/base/common/scrollable.js';

interface Operation {
	do: 'size' | 'now' | 'smooth' | 'duration' | 'dispose' | 'wait';
	numbers?: (number | null)[];
	flag?: boolean;
	time?: number;
}

interface Input {
	whole: boolean;
	duration: number;
	operations: Operation[];
	reactions: (Operation | null)[];
}

/** Without the noise of the last digits, and -0 */
const round = (value: number) => Math.round(value * 1e6) / 1e6 + 0;

export function scrollable(input: Input): unknown {
	const realNow = Date.now;
	let now = 1000;
	Date.now = () => now;
	try {
		let waiting: { callback: () => void }[] = [];
		const log: unknown[] = [];
		let reaction = 0;
		const scrollable = new Scrollable({
			forceIntegerValues: input.whole,
			smoothScrollDuration: input.duration,
			scheduleAtNextAnimationFrame: callback => {
				const entry = { callback };
				// When a listener begins new steps, upstream waits for the next picture twice, and then takes two steps at once.
				waiting = [entry];
				return { dispose: () => { waiting = waiting.filter(other => other !== entry); } };
			},
		});

		const run = (operation: Operation) => {
			const [a, b, c, d] = (operation.numbers ?? []).map(number => number ?? undefined);
			switch (operation.do) {
				case 'size': scrollable.setScrollDimensions({ width: a, scrollWidth: b, height: c, scrollHeight: d }, operation.flag!); break;
				case 'now': scrollable.setScrollPositionNow({ scrollLeft: a, scrollTop: b }); break;
				case 'smooth': scrollable.setScrollPositionSmooth({ scrollLeft: a, scrollTop: b }, operation.flag); break;
				case 'duration': scrollable.setSmoothScrollDuration(operation.time!); break;
				case 'dispose': scrollable.dispose(); break;
				case 'wait': {
					now += operation.time!;
					const entries = waiting;
					waiting = [];
					entries.forEach(entry => entry.callback());
					break;
				}
			}
			const state = scrollable.getCurrentScrollPosition() as ReturnType<Scrollable['validateScrollPosition']> & { rawScrollLeft: number; rawScrollTop: number };
			const future = scrollable.getFutureScrollPosition();
			const valid = scrollable.validateScrollPosition({ scrollLeft: a });
			log.push([
				...[
					state.rawScrollLeft, state.rawScrollTop, state.scrollLeft, state.scrollTop,
					future.scrollLeft, future.scrollTop, valid.scrollLeft, valid.scrollTop,
				].map(round),
				scrollable.hasPendingScrollAnimation(),
				waiting.length,
			]);
		};

		scrollable.onScroll(e => {
			log.push([
				...[
					e.oldWidth, e.oldScrollWidth, e.oldScrollLeft, e.oldHeight, e.oldScrollHeight, e.oldScrollTop,
					e.width, e.scrollWidth, e.scrollLeft, e.height, e.scrollHeight, e.scrollTop,
				].map(round),
				e.inSmoothScrolling, e.widthChanged, e.scrollWidthChanged, e.scrollLeftChanged,
				e.heightChanged, e.scrollHeightChanged, e.scrollTopChanged,
			]);
			const operation = input.reactions[reaction++];
			if (operation) {
				run(operation);
			}
		});
		input.operations.forEach(run);
		scrollable.dispose();
		return log;
	} finally {
		Date.now = realNow;
	}
}
