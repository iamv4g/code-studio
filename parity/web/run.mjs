// Runs the compiled Dart port. Usage: node run.mjs <port.js> <cases.jsonl> <results.jsonl>
import { readFileSync } from 'node:fs';
import { runInThisContext } from 'node:vm';
import { runBatches } from '../batches.mjs';

const [portPath, casesPath, resultsPath] = process.argv.slice(2);
globalThis.self = globalThis;
runInThisContext(readFileSync(portPath, 'utf8'), { filename: portPath });
await runBatches(casesPath, resultsPath, globalThis.runDartPort);
