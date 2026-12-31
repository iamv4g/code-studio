// Prints what this Node knows of the characters of Unicode, for lib/unicode_versions.dart.
const { unicode } = process.versions;
const unassigned = /^\p{Cn}$/u;
const assigned = [];
const cases = {};
let last = false;
for (let x = 0; x <= 0x110000; x++) {
	const character = x < 0x110000 ? String.fromCodePoint(x) : '';
	const isAssigned = character !== '' && !unassigned.test(character);
	if (isAssigned !== last) {
		assigned.push(x);
		last = isAssigned;
	}
	const others = character.toUpperCase() + character.toLowerCase();
	if (others !== character + character) {
		cases[x] = others;
	}
}
console.log(JSON.stringify({ unicode, assigned, cases }));
