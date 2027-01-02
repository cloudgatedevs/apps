import {execFileSync} from 'node:child_process';
import {root} from './package.mjs';
import {release} from './plan.mjs';
// Ordinary Cloudgate releases do not run test:ci automatically.
execFileSync(process.execPath,['--test','web_src/contract.test.mjs','web_src/push-worker.test.mjs','tool/package.test.mjs'],
  {cwd:root,stdio:'inherit'});
release();
