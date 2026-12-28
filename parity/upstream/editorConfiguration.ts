import './browserStandIns.js';
import { PixelRatio } from '../../upstream/src/vs/base/browser/pixelRatio.js';
import { EditorConfiguration, IEnvConfiguration } from '../../upstream/src/vs/editor/browser/config/editorConfiguration.js';
import { FontMeasurements } from '../../upstream/src/vs/editor/browser/config/fontMeasurements.js';
import { migrateOptions } from '../../upstream/src/vs/editor/browser/config/migrateOptions.js';
import { TabFocus } from '../../upstream/src/vs/editor/browser/config/tabFocus.js';
import { ConfigurationChangedEvent } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { EditorZoom } from '../../upstream/src/vs/editor/common/config/editorZoom.js';
import { InputMode } from '../../upstream/src/vs/editor/common/inputMode.js';
import { BareFontInfo, FontInfo } from '../../upstream/src/vs/editor/common/config/fontInfo.js';
import { AccessibilitySupport, IAccessibilityService } from '../../upstream/src/vs/platform/accessibility/common/accessibility.js';
import { describeOption, ported, settable } from './cursorConfiguration.js';
import { EditorOption } from './cursorSetup.js';

type Settings = Record<string, unknown>;

interface Environment {
	width: number;
	height: number;
	pixelRatio: number;
	detected: AccessibilitySupport;
	optimized: boolean;
	clipboard: boolean;
}

interface Input {
	settings: Settings;
	environment: Environment;
	simple: boolean;
	/** The width of a character of size 1, and those that have another one, with the style behind them. */
	width: number;
	widths: Record<string, number>;
	calls: [string, any][];
}

let widths: { width: number; widths: Record<string, number> };

/** What `charWidthReader.ts` needs of a page: elements that know the width of their text. */
class Element {
	readonly style: Record<string, string> = {};
	textContent = '';
	private parent: Element | undefined;

	set innerText(value: string) {
		this.textContent = value.replaceAll('\u00a0', ' ');
	}

	appendChild(child: Element): void {
		child.parent = this;
	}

	remove(): void { }
	getContext(): null { return null; }

	get offsetWidth(): number {
		const text = this.textContent.slice(0, this.textContent.length / 256);
		const { fontWeight, fontStyle, fontSize } = this.parent!.style;
		const type = fontStyle === 'italic' ? ' italic' : fontWeight === 'bold' ? ' bold' : '';
		return (widths.widths[text + type] ?? widths.width * text.length) * parseFloat(fontSize) * 256;
	}
}

const page = { createElement: () => new Element(), body: new Element() };
const targetWindow = {
	vscodeWindowId: 7, document: page, devicePixelRatio: 1, setTimeout: () => -1,
	matchMedia: () => ({ addEventListener() { }, removeEventListener() { } }),
} as unknown as Window;

class Configuration extends EditorConfiguration {
	private _environment: Environment | undefined;

	constructor(input: Input) {
		enter(input.environment);
		super(input.simple, undefined as any, { ...input.settings, dimension: input.environment }, null, undefined, accessibility);
		this._environment = input.environment;
	}

	set environment(value: Environment) {
		enter(value);
		this._environment = value;
		// Tells of the change itself if the size is another one.
		this.observeContainer(value);
		(this as any)._recomputeOptions();
	}

	protected override _readEnvConfiguration(): IEnvConfiguration {
		const environment = this._environment ?? current;
		return {
			...super._readEnvConfiguration(),
			pixelRatio: environment.pixelRatio, emptySelectionClipboard: environment.clipboard,
		};
	}

	protected override _readFontInfo(font: BareFontInfo): FontInfo {
		return FontMeasurements.readFontInfo(targetWindow, font);
	}
}

let current: Environment;
/** The editor and its window, which upstream asks for the font, are on the same screen. */
const enter = (environment: Environment) => {
	current = environment;
	(PixelRatio.getInstance(targetWindow) as unknown as { _value: number })._value = environment.pixelRatio;
};
const accessibility = {
	onDidChangeScreenReaderOptimized: () => ({ dispose() { } }),
	isScreenReaderOptimized: () => current.optimized,
	getAccessibilitySupport: () => current.detected,
} as unknown as IAccessibilityService;

function describe(configuration: EditorConfiguration): unknown {
	const options = configuration.options;
	const font = options.get(EditorOption.fontInfo);
	const layout = options.get(EditorOption.layoutInfo);
	const wrapping = options.get(EditorOption.wrappingInfo);
	return [
		settable.map(name => describeOption(options, name)),
		[
			font.pixelRatio, font.fontFamily, font.fontWeight, font.fontSize, font.fontFeatureSettings, font.fontVariationSettings,
			font.lineHeight, font.letterSpacing, font.isMonospace, font.typicalHalfwidthCharacterWidth, font.typicalFullwidthCharacterWidth,
			font.canUseHalfwidthRightwardsArrow, font.spaceWidth, font.middotWidth, font.wsmiddotWidth, font.maxDigitWidth, font.isTrusted,
		],
		[
			layout.width, layout.height, layout.glyphMarginWidth, layout.lineNumbersWidth, layout.decorationsWidth, layout.contentWidth,
			layout.minimap.minimapWidth, layout.minimap.minimapLineHeight, wrapping.isWordWrapMinified, wrapping.isViewportWrapping,
			wrapping.wrappingColumn,
		],
	];
}

/**
 * What is compared by its parts: the port does not have all of the minimap yet, and so tells of no change of the others.
 * Upstream finds the same rulers changed with each update, as their objects are new ones.
 */
const partlyPorted = ['minimap', 'rulers'] as const;
const partsOf = (configuration: EditorConfiguration) => Object.fromEntries(partlyPorted.map(name =>
	[name, JSON.stringify(describeOption(configuration.options, name))])) as Record<typeof partlyPorted[number], string>;

/** What the port has of `wrappingInfo`, as part of the layout. `isDominatedByLongLines` is in it too, which nothing reads. */
const wrappingOf = (configuration: EditorConfiguration) => {
	const { isWordWrapMinified, isViewportWrapping, wrappingColumn } = configuration.options.get(EditorOption.wrappingInfo);
	return `${isWordWrapMinified} ${isViewportWrapping} ${wrappingColumn}`;
};

/** JSON has no `undefined`. */
const withNulls = (value: unknown): unknown => value === undefined ? null
	: Array.isArray(value) || typeof value !== 'object' || value === null ? value
		: Object.fromEntries(Object.entries(value).map(([name, part]) => [name, withNulls(part)]));

export function editorConfiguration(input: Input): unknown {
	widths = input;
	Object.assign(globalThis, { document: page });
	EditorZoom.setZoomLevel(0);
	TabFocus.setTabFocusMode(false);
	InputMode.setInputMode('insert');
	const configuration = new Configuration(input);
	const migrated = structuredClone(input.settings);
	migrateOptions(migrated);
	const results: unknown[] = [withNulls(migrated), describe(configuration)];
	let events: unknown[] = [];
	let wrapping = '';
	let parts = partsOf(configuration);
	const listen = (kind: string) => (event: ConfigurationChangedEvent) => {
		const names = ported.filter(name =>
			partlyPorted.some(partly => partly === name)
				? partsOf(configuration)[name as typeof partlyPorted[number]] !== parts[name as typeof partlyPorted[number]]
				: event.hasChanged(EditorOption[name]) || name === 'layoutInfo' && wrapping !== wrappingOf(configuration));
		if (names.length > 0) {
			events.push([kind, names]);
		}
	};
	configuration.onDidChangeFast(listen('fast'));
	configuration.onDidChange(listen('all'));
	for (const [name, value] of input.calls) {
		events = [];
		wrapping = wrappingOf(configuration);
		parts = partsOf(configuration);
		switch (name) {
			case 'update': configuration.updateOptions(value); break;
			case 'zoom': EditorZoom.setZoomLevel(value); break;
			case 'tabFocus': TabFocus.setTabFocusMode(value); break;
			case 'overtype': InputMode.setInputMode(value ? 'overtype' : 'insert'); break;
			case 'environment': configuration.environment = value; break;
			case 'longLines': configuration.setIsDominatedByLongLines(value); break;
			case 'modelLines': configuration.setModelLineCount(value); break;
			case 'viewLines': configuration.setViewLineCount(value); break;
			case 'reserved': configuration.setReservedHeight(value); break;
			case 'lanes': configuration.setGlyphMarginDecorationLaneCount(value); break;
			case 'fonts': widths = { ...widths, width: value }; FontMeasurements.clearAllFontInfos(); break;
		}
		results.push([events, describe(configuration)]);
	}
	results.push([EditorZoom.getZoomLevel(), TabFocus.getTabFocusMode()]);
	const saved = FontMeasurements.serializeFontInfo(targetWindow)!;
	results.push(saved.map(font => [font.fontSize, font.maxDigitWidth]));
	configuration.dispose();
	FontMeasurements.clearAllFontInfos();
	// For the scenarios that type and do not ask for a mode.
	InputMode.setInputMode('insert');
	return results;
}
