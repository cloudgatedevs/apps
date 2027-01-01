import {createRequire} from 'node:module';
import {dirname,join} from 'node:path';
import assert from 'node:assert/strict';
const require=createRequire(new URL('../package.json',import.meta.url));
export const sdkName='@cloudgatedevs/cloudgate-client';
export const sdkEntry=require.resolve(sdkName);
export const sdk=dirname(require.resolve(sdkName+'/package.json'));
export const pdf=dirname(require.resolve('pdfjs-dist/package.json'));
export const {buildSync,version}=require('esbuild');
const spec=require('./package.json'), lock=require('./package-lock.json').packages;
for(const [name,ver] of [[sdkName,'0.9.0'],['pdfjs-dist','6.5.438'],['esbuild','0.27.7']]) {
  assert.equal(require(name+'/package.json').version,ver);
  assert.equal(lock['node_modules/'+name].version,ver);
  assert.equal(spec.dependencies[name]??spec.devDependencies[name],
    lock[''].dependencies[name]??lock[''].devDependencies[name]);
}
assert.equal(sdkEntry,join(sdk,'src/index.js'));
