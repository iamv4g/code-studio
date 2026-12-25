import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import * as outgoing from '../../upstream/src/vs/editor/common/viewModelEventDispatcher.js';
import { ViewEventHandler } from '../../upstream/src/vs/editor/common/viewEventHandler.js';
import { ViewEvent, ViewTokensChangedEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';

interface Operation {
	do: 'view' | 'collect' | 'throw' | 'handler' | 'size' | 'focus' | 'widgetFocus' | 'scroll' | 'zones' | 'hidden' | 'cursor' | 'readOnly' | 'model';
	numbers: number[];
	operations?: Operation[];
}

interface Input {
	operations: Operation[];
	/** What the parts of the view and the listener do, one after the other. */
	reactions: (Operation | null)[];
}

// Two of these in one are an event of the other focus upstream; port/notes/view_model.md explains it.
outgoing.WidgetFocusChangedEvent.prototype.attemptToMerge = function (this: outgoing.WidgetFocusChangedEvent, other) {
	return other.kind === this.kind ? new outgoing.WidgetFocusChangedEvent(this.oldHasFocus, (other as outgoing.WidgetFocusChangedEvent).hasFocus) : null;
};

const selections = (count: number) => Array.from({ length: count % 3 + 1 }, (_, i) => new Selection(1, 1, 1 + count, 1 + i));

const createModelEvents = (a: number, b: number): outgoing.OutgoingViewModelEvent[] => [
	new outgoing.ModelDecorationsChangedEvent(null!),
	new outgoing.ModelLanguageChangedEvent(null!),
	new outgoing.ModelLanguageConfigurationChangedEvent(null!),
	new outgoing.ModelContentChangedEvent(null!),
	new outgoing.ModelOptionsChangedEvent(null!),
	new outgoing.ModelLineHeightChangedEvent(null!),
	new outgoing.ModelFontChangedEvent(null!),
	new outgoing.ModelTokensChangedEvent({ semanticTokensApplied: false, ranges: [{ fromLineNumber: a, toLineNumber: b }] }),
];

function createEvent({ do: kind, numbers: [a, b, c, d] }: Operation): outgoing.OutgoingViewModelEvent {
	switch (kind) {
		case 'size': return new outgoing.ContentSizeChangedEvent(a, b, c, d);
		case 'focus': return new outgoing.FocusChangedEvent(a % 2 === 0, b % 2 === 0);
		case 'widgetFocus': return new outgoing.WidgetFocusChangedEvent(a % 2 === 0, b % 2 === 0);
		case 'scroll': return new outgoing.ScrollChangedEvent(5 + a % 2, b % 2, 5 + a % 3, b % 3, 5 + c % 2, d % 2, 5 + c % 3, d % 3);
		case 'zones': return new outgoing.ViewZonesChangedEvent();
		case 'hidden': return new outgoing.HiddenAreasChangedEvent();
		case 'cursor': return new outgoing.CursorStateChangedEvent(a === 0 ? null : selections(a), selections(b), 1 + c % 2, 2, `source ${d}`, d, d === 1);
		case 'readOnly': return new outgoing.ReadOnlyEditAttemptEvent();
		default: return createModelEvents(a, b)[c < 2 ? 7 : c % 2 * 4 + d];
	}
}

function describeEvent(event: outgoing.OutgoingViewModelEvent): unknown {
	const { OutgoingViewModelEventKind: Kind } = outgoing;
	switch (event.kind) {
		case Kind.ContentSizeChanged: return ['size', event.contentWidth, event.contentHeight, event.contentWidthChanged, event.contentHeightChanged];
		case Kind.FocusChanged: return ['focus', event.oldHasFocus, event.hasFocus];
		case Kind.WidgetFocusChanged: return ['widgetFocus', event.oldHasFocus, event.hasFocus];
		case Kind.ScrollChanged: return [
			'scroll', event.scrollWidth, event.scrollLeft, event.scrollHeight, event.scrollTop,
			event.scrollWidthChanged, event.scrollLeftChanged, event.scrollHeightChanged, event.scrollTopChanged,
		];
		case Kind.ViewZonesChanged: return ['zones'];
		case Kind.HiddenAreasChanged: return ['hidden'];
		case Kind.CursorStateChanged: return [
			'cursor', event.oldSelections && event.oldSelections.map(String), event.selections.map(String), event.oldModelVersionId, event.modelVersionId,
			event.source, event.reason, event.reachedMaxCursorCount,
		];
		case Kind.ReadOnlyEditAttempt: return ['readOnly'];
		case Kind.ModelTokensChanged: return ['tokens', event.event.ranges[0].fromLineNumber, event.event.ranges[0].toLineNumber];
		case Kind.ModelDecorationsChanged: return ['model', 0];
		case Kind.ModelLanguageChanged: return ['model', 1];
		case Kind.ModelLanguageConfigurationChanged: return ['model', 2];
		case Kind.ModelContentChanged: return ['model', 3];
		case Kind.ModelOptionsChanged: return ['model', 4];
		case Kind.ModelLineHeightChanged: return ['model', 5];
		case Kind.ModelFontChangedEvent: return ['model', 6];
	}
}

export function viewModelEvents({ operations, reactions }: Input): unknown {
	const dispatcher = new outgoing.ViewModelEventDispatcher();
	const log: unknown[] = [];
	let next = 0;
	const react = (collector: outgoing.ViewModelEventsCollector | null) => {
		const reaction = reactions[next++];
		if (reaction) {
			run(reaction, collector);
		}
	};
	const handlers = [0, 1, 2].map(number => new class extends ViewEventHandler {
		override handleEvents(events: ViewEvent[]): void {
			log.push([number, ...events.map(event => (event as ViewTokensChangedEvent).ranges[0].fromLineNumber)]);
			react(null);
		}
	});
	const added = new Set<number>();
	const listener = dispatcher.onEvent(event => {
		log.push(describeEvent(event));
		try {
			react(null);
		} catch {
			log.push('caught by the listener');
		}
	});
	const run = (operation: Operation, collector: outgoing.ViewModelEventsCollector | null) => {
		const [a, b] = operation.numbers;
		switch (operation.do) {
			case 'view': {
				const event = new ViewTokensChangedEvent([{ fromLineNumber: a, toLineNumber: a }]);
				if (collector) { collector.emitViewEvent(event); } else { dispatcher.emitSingleViewEvent(event); }
				break;
			}
			case 'collect': {
				try {
					const collector = dispatcher.beginEmitViewEvents();
					operation.operations!.forEach(operation => run(operation, collector));
				} finally {
					dispatcher.endEmitViewEvents();
				}
				break;
			}
			case 'throw': throw new Error('of the test');
			case 'handler': {
				const number = a % 3;
				if (added.delete(number)) {
					dispatcher.removeViewEventHandler(handlers[number]);
				} else {
					added.add(number);
					dispatcher.addViewEventHandler(handlers[number]);
				}
				break;
			}
			default: {
				const event = createEvent(operation);
				if (collector && b % 2 === 0) { collector.emitOutgoingEvent(event); } else { dispatcher.emitOutgoingEvent(event); }
			}
		}
	};
	for (const operation of operations) {
		try {
			run(operation, null);
			log.push('done');
		} catch {
			log.push('threw');
		}
	}
	listener.dispose();
	handlers.forEach(handler => handler.dispose());
	dispatcher.dispose();
	return log;
}
