import './browserStandIns.js';
import { ScrollbarState } from '../../upstream/src/vs/base/browser/ui/scrollbar/scrollbarState.js';
import { MouseWheelClassifier, SmoothScrollableElement } from '../../upstream/src/vs/base/browser/ui/scrollbar/scrollableElement.js';
import { isMacintosh } from '../../upstream/src/vs/base/common/platform.js';
import { Scrollable } from '../../upstream/src/vs/base/common/scrollable.js';

interface Input {
	/** The sizes of the arrows, of the other scrollbar, of what is seen and of all, and the position. */
	state: [number, number, number, number, number];
	places: number[];
	/** The turns of the wheel, to the side and down, in notches, with Shift and with Alt. */
	turns: [number, number, boolean, boolean][];
	/** The width, the whole width and the left, then the same from top to bottom. */
	view: [number, number, number, number, number, number];
	sensitivity: number;
	fastSensitivity: number;
	predominantAxis: boolean;
}

function slider({ state: [arrowSize, opposite, visible, all, position], places }: Input): unknown {
	const state = new ScrollbarState(arrowSize, 14, opposite, visible, all, position);
	return [
		state.getRectangleLargeSize(), state.isNeeded(), state.getSliderSize(), state.getSliderPosition(),
		places.map(place => [
			state.getDesiredScrollPositionFromOffset(place), state.getDesiredScrollPositionFromOffsetPaged(place),
			state.getDesiredScrollPositionFromDelta(place),
		]),
	];
}

function wheel(input: Input): unknown {
	const [width, scrollWidth, scrollLeft, height, scrollHeight, scrollTop] = input.view;
	const scrollable = new Scrollable({ forceIntegerValues: true, smoothScrollDuration: 0, scheduleAtNextAnimationFrame: () => { throw new Error(); } });
	scrollable.setScrollDimensions({ width, scrollWidth, height, scrollHeight }, false);
	scrollable.setScrollPositionNow({ scrollLeft, scrollTop });
	const element = Object.assign(Object.create(SmoothScrollableElement.prototype), {
		_options: {
			mouseWheelScrollSensitivity: input.sensitivity, fastScrollSensitivity: input.fastSensitivity,
			scrollPredominantAxis: input.predominantAxis, mouseWheelSmoothScroll: false, alwaysConsumeMouseWheel: true,
		},
		_scrollable: scrollable,
		_verticalScrollbar: { writeScrollPosition: (target: any, value: number) => target.scrollTop = value },
		_horizontalScrollbar: { writeScrollPosition: (target: any, value: number) => target.scrollLeft = value },
	});
	const classifier = new MouseWheelClassifier();
	return input.turns.map(([x, y, shift, alt]) => {
		classifier.accept(0, -x, -y);
		// macOS turns the wheel to the side itself while Shift is held.
		const [deltaX, deltaY] = isMacintosh && shift && x === 0 ? [y, 0] : [x, y];
		element._onMouseWheel({
			deltaX: -deltaX, deltaY: -deltaY, browserEvent: { shiftKey: shift, altKey: alt }, preventDefault: () => { }, stopPropagation: () => { },
		});
		const position = scrollable.getCurrentScrollPosition();
		return [classifier.isPhysicalMouseWheel(), position.scrollLeft, position.scrollTop];
	});
}

export const scrollbar = (input: Input): unknown => [slider(input), wheel(input)];
