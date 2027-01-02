import {execFileSync} from 'node:child_process';
import {root} from './package.mjs';
import {release} from './plan.mjs';

// A target argument from a customized installation must never produce a Sandbox bundle.
if (process.argv.length !== 2) throw new Error('Nest starter builds support Sandbox only. Run npm run build:starter without arguments.');

// Ordinary Cloudgate releases do not run test:ci automatically.
execFileSync(process.execPath,['--test','web_src/contract.test.mjs','web_src/push-worker.test.mjs','tool/package.test.mjs'],
  {cwd:root,stdio:'inherit'});
release();
