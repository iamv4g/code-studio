// Runs the compiled Dart port. Usage: node run.mjs <port.js> <cases.json> <results.json>
import { readFileSync, writeFileSync } from 'node:fs';
import { runInThisContext } from 'node:vm';

const [portPath, casesPath, resultsPath] = process.argv.slice(2);
globalThis.self = globalThis;
runInThisContext(readFileSync(portPath, 'utf8'), { filename: portPath });
writeFileSync(resultsPath, globalThis.runDartPort(readFileSync(casesPath, 'utf8')));
