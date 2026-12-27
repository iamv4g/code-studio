import './browserStandIns.js';
import { MouseWheelClassifier } from '../../upstream/src/vs/base/browser/ui/scrollbar/scrollableElement.js';
import { MouseHandler } from '../../upstream/src/vs/editor/browser/controller/mouseHandler.js';
import { EditorZoom } from '../../upstream/src/vs/editor/common/config/editorZoom.js';

interface Input {
	isOn: boolean;
	level: number;
	/** The milliseconds since the last one, the notches to the right and up, and the keys that are held. */
	turns: [number, number, number, string][];
}

export function wheelZoom({ isOn, level, turns }: Input): unknown {
	const realNow = Date.now;
	let now = 1000;
	Date.now = () => now;
	// All editors of upstream share one.
	Object.assign(MouseWheelClassifier.INSTANCE, { _memory: [], _front: -1, _rear: -1 });
	try {
		EditorZoom.setZoomLevel(level);
		let onMouseWheel!: (event: unknown) => void;
		Object.assign(Object.create(MouseHandler.prototype), {
			_register: () => { },
			_context: { configuration: { options: { get: () => isOn } } },
			viewController: { emitMouseWheel: () => { } },
			viewHelper: { viewDomNode: { addEventListener: (_type: string, listener: (event: unknown) => void) => onMouseWheel = listener } },
		})._setupMouseWheelZoomListener();
		return turns.map(([pause, x, y, keys]) => {
			now += pause;
			let isTaken = false;
			onMouseWheel({
				wheelDeltaX: 120 * x, wheelDeltaY: 120 * y, view: { devicePixelRatio: 1, document: {} },
				altKey: keys.includes('a'), ctrlKey: keys.includes('c'), metaKey: keys.includes('m'), shiftKey: keys.includes('s'),
				preventDefault: () => isTaken = true, stopPropagation: () => { },
			});
			return [isTaken, EditorZoom.getZoomLevel()];
		});
	} finally {
		Date.now = realNow;
		EditorZoom.setZoomLevel(0);
	}
}
