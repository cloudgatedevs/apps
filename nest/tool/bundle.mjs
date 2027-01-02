// Emit one browser IIFE to stdout, with the same options as contract.test.mjs.
// The Flutter checkout and the npm install are read-only inputs.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, realpathSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {build,version,sdk,sdkEntry,sdkName} from './deps.mjs';

import {bridgeOptions} from './config.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '..');
// The MCP address is displayed by Flutter. The browser bridge never contacts it.
const config = JSON.parse(readFileSync(0,'utf8'));
const web = join(root,'web_src');
const read = path => readFileSync(path);
const digest = path => createHash('sha256').update(read(path)).digest('hex');
const lock = JSON.parse(read(join(root, 'package-lock.json')));
assert.equal(version,'0.27.7');
assert.equal(lock.packages['node_modules/'+sdkName].integrity,
  'sha512-gL+JniJMyvrNs4skt6diBHISOTPJ2E5fYzYpYkgUleauksBkHbSkHoJAruOriGHMybI91pI42XZWr1Aso5Pv+g==');
const auth = join(sdk, 'src/auth.js');
assert.equal(digest(sdkEntry),'035e98bf0bc9eb14f4df46d7346e2c880e00739473731bc6f8a33dc7432eaaa1');
assert.equal(digest(auth),'2e6ad0f57732c4497948efbbee84cf1c1c32ba4be7fab4303696a29faedbee5c');
const result = await build({
  tsconfigRaw:{compilerOptions:{alwaysStrict:true}},
  absWorkingDir: root,
  ...bridgeOptions(config),
  entryPoints: [join(web,'bridge.js')], alias: {[sdkName]:sdkEntry},
  bundle:true, minify:true, format:'iife', platform:'browser', write:false, metafile:true,
});
assert.equal(result.warnings.length,0);
assert.equal(result.outputFiles.length,1);
const included = Object.entries(Object.values(result.metafile.outputs)[0].inputs)
  .filter(([,info]) => info.bytesInOutput > 0)
  .map(([path]) => path === '<define:__NEST_CONFIG__>' ? path : realpathSync(resolve(root,path)));
assert.deepEqual(included.sort(), [
  '<define:__NEST_CONFIG__>',join(web,'bridge.js'), join(web,'contract.js'), join(web,'idp.js'),
  auth,sdkEntry,join(sdk,'src/app-proxy.js'),join(sdk,'src/websocket-auth.js'),
  join(root,'web_src/reader.js'), join(root,'web_src/profile-photo.js'),join(web,'push.js'),
].sort());
const js = result.outputFiles[0].text;
const hosts=[...new Set([...js.matchAll(/(?:https?|wss?):\/\/([a-zA-Z0-9.-]+)/g)].map(m=>m[1]))].sort();
assert.deepEqual(hosts, [...new Set([config.hub,config.gateway,config.idpApi??config.gateway,config.origin].map(v=>new URL(v).host))].sort());
assert(js.includes(config.proxy));
for (const name of ['nestCall','nestSessionEnded','nestPick','nestTakeProfilePhoto','nest_login',
    'access_token','refresh_token','pdf.min.mjs','pdf.worker.min.mjs']) assert(js.includes(name),name);
// auth.js includes an unused tenant-from-host fallback. Only that pinned SDK
// file may contain the three loopback comparisons; the URL allowlist is exact.
assert.deepEqual(js.match(/127\.0\.0\.1|localhost/g)?.sort(),['127.0.0.1','localhost','localhost']);
assert.doesNotMatch(js,/secure-app|cg_app_state|indexedDB|fixture\.js/i);
process.stdout.write(result.outputFiles[0].contents);
