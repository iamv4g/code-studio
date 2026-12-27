/** In place of the package sinon, which the services of upstream's tests import. No scenario mocks anything with it. */
const missing = () => { throw new Error('The scenarios have no sinon'); };
export const restore = () => { };
export { missing as createStubInstance, missing as mock, missing as spy, missing as stub };
