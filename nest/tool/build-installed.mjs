import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {installed} from './config.mjs';
import {root} from './package.mjs';
import {release} from './plan.mjs';

assert(process.argv.length===3,'Installed build commands take no arguments');
const target=process.argv[2];
const config=installed(target);
execFileSync(process.execPath,['--test','web_src/contract.test.mjs','web_src/push-worker.test.mjs',
  'tool/package.test.mjs','tool/installed.test.mjs'],{
  cwd:root,stdio:'inherit',env:{...process.env,NEST_TEST_TARGET:target}
});
release(config);
