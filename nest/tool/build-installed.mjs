import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {installed} from './config.mjs';
import {root} from './package.mjs';
import {release} from './plan.mjs';

const [target,pin]=process.argv.slice(2);
assert(process.argv.length===4,'Specify one installed target and its reviewed profile SHA-256');
const config=installed(target,pin);
execFileSync(process.execPath,['--test','web_src/contract.test.mjs','web_src/push-worker.test.mjs',
  'tool/package.test.mjs','tool/installed.test.mjs'],{
  cwd:root,stdio:'inherit',env:{...process.env,NEST_TEST_TARGET:target}
});
release(config);
