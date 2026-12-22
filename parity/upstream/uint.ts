import { Constants, toUint32, toUint8 } from '../../upstream/src/vs/base/common/uint.js';

export function uint([byte, edge, large]: number[]): unknown {
	return [
		toUint8(byte),
		toUint32(edge),
		toUint32(large),
		Constants.MAX_SAFE_SMALL_INTEGER,
		Constants.MIN_SAFE_SMALL_INTEGER,
		Constants.MAX_UINT_8,
		Constants.MAX_UINT_16,
		Constants.MAX_UINT_32,
		Constants.UNICODE_SUPPLEMENTARY_PLANE_BEGIN,
	];
}
