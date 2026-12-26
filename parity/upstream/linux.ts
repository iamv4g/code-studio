/**
 * The defaults of some options depend on the system, and the port runs as on Linux. This has to be the first import.
 */
Object.defineProperty(process, 'platform', { value: 'linux' });
