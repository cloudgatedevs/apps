import {test} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdirSync,mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {bridgeOptions,connectSources,installed,parseInstalled} from './config.mjs';
import {directFixture,directSample,sample} from './fiction.mjs';
import {root,sha,source} from './package.mjs';
import {plan} from './plan.mjs';

const version={frameworkVersion:'3.50.4',dartSdkVersion:'3.14.4'};
const sbx=directFixture('sbx'),prod=directFixture('prod');

test('the installed commands fix the target and the starter has a separate Sandbox route',()=>{
  const {scripts}=JSON.parse(source('package.json'));
  assert.equal(scripts['build:dev'],'node tool/build-installed.mjs sbx');
  assert.equal(scripts.build,'node tool/build-installed.mjs prod');
  assert.equal(scripts['build:starter'],'node tool/build.mjs');
  assert.equal(scripts['build:starter:prod'],'node tool/no-production.mjs');
  for(const args of [['tool/no-production.mjs'],['tool/build.mjs','prod'],
    ['tool/build-installed.mjs'],['tool/build-installed.mjs','unknown'],
    ['tool/build-installed.mjs','prod','sbx'],['tool/build-installed.mjs','sbx','a'.repeat(64)]])
    assert.throws(()=>execFileSync(process.execPath,args,{cwd:root,stdio:'pipe'}));
});

test('cross-target, arbitrary, missing and unsafe installed bindings stop the build',()=>{
  for(const [before,after] of [
    ['=sbx','=prd'],['=fictional','=other'],['fictional.api','other.api'],
    ['https://hub.','https://elsewhere.'],['https://api.','https://fictional.api.'],
    ['https://fiction-sbx','http://fiction-sbx'],['app.cloudgate.dev/','app.cloudgate.dev/other'],
    ['00000000-0000-4000-8000-000000000002','bad-id'],['api/family','api/family-prod'],
    ['api/family','*'],['api/family','api/../other'],['fictional.mcp','other.mcp'],
    ['dev/sbx','dev/prod'],['dev/sbx','dev/sbx/other']
  ]) {
    const invalid=sbx.replace(before,after);
    assert.notEqual(invalid,sbx);
    assert.throws(()=>parseInstalled(invalid,'sbx'));
  }
  for(const input of [sbx,sbx.replace('=sbx','=prd'),prod.replace('=prd','=prod'),
    prod.replace('-prod\n','\n'),prod+'VITE_NEST_MCP_URL=https://fictional.mcp.cloudgate.dev/sbx\n',
    prod+'EXTRA=wrong\n',prod+'VITE_CLOUDGATE_API_ENV=prd\n'])
    assert.throws(()=>parseInstalled(input,'prod'));
  assert.throws(()=>parseInstalled(prod,'sbx'));
  assert.throws(()=>parseInstalled(prod,'prd'));
  for(const context of [{VITE_CLOUDGATE_BUILD_PREVIEW:'true'},{VITE_IDP_TENANCY_NAME:'other'},
    {VITE_CLOUDGATE_WEB_APP_ID:'other'},{VITE_CLOUDGATE_API_ENV:'sbx'},{VITE_IDP_RETURN_URL:sample.origin+'/'}])
    assert.throws(()=>parseInstalled(prod,'prod',context));
  const bad={...directSample('prod'),mcpUrl:directSample('sbx').mcpUrl};
  assert.throws(()=>plan(version,bad));
  assert.throws(()=>bridgeOptions(bad));
});

test('each checkout requires its reviewed sibling profile, with no fallback or target override',()=>{
  const workspace=mkdtempSync(join(tmpdir(),'nest-verify-'));
  try {
    const dir=join(workspace,'example','nest'),profiles=join(workspace,'nest-profiles');
    mkdirSync(dir,{recursive:true});
    mkdirSync(join(workspace,'example','.git'));
    const read=(target='sbx',context={})=>installed(target,dir,context);
    writeFileSync(join(dir,'.env.development'),sbx);
    writeFileSync(join(dir,'.env.nest-sbx'),sbx);
    assert.throws(()=>read());
    mkdirSync(profiles);
    const file=join(profiles,'example.env'),pin=join(profiles,'example.sha256');
    writeFileSync(file,sbx);
    assert.throws(()=>read());
    writeFileSync(pin,sha(sbx)+'  other.env\n');
    assert.throws(()=>read(),/checksum/);
    writeFileSync(pin,sha(sbx)+'  example.env\n');
    assert.deepEqual(read('sbx',{PROJECT:'example/nest'}),directSample('sbx'));
    assert.throws(()=>read('prod'),/environment/);
    assert.throws(()=>read('sbx',{PROJECT:'other/nest'}),/project/);
    assert.throws(()=>read('sbx',{VITE_CLOUDGATE_API_PROJECT:'*'}),/context/);
    for(const other of [sbx.replace('000002','000003'),sbx.replace('fiction-sbx','other'),
      sbx.replace('api/family','api/other'),prod]) {
      writeFileSync(file,other);
      assert.throws(()=>read(),/checksum/);
    }
    writeFileSync(pin,sha(prod)+'  example.env\r\n');
    assert.deepEqual(read('prod'),directSample('prod'));
    assert.throws(()=>read('sbx'),/environment/);
  } finally { rmSync(workspace,{recursive:true,force:true}); }
});

for(const target of ['sbx','prod']) test(target+' direct routes, login, notifications and MCP are isolated',()=>{
  const config=directSample(target);
  const path=target==='prod'?'prod/api/family-prod/':'sbx/api/family/';
  const idp='https://api.cloudgate.dev/api/idp/fictional/';
  assert.deepEqual(connectSources(config).split(' '),[
    idp+'Refresh',idp+'Logout',
    ...['status','register','unregister'].map(op=>idp+'notifications/push/'+op),
    idp+'notifications/unread-count',idp+'notifications/list',idp+'notifications/read',
    ...['state','household','save'].map(op=>'https://fictional.api.cloudgate.dev/'+path+op)
  ]);
  const flags=plan(version,config)[1].filter(x=>x.includes('NEST_MCP_URL'));
  assert.deepEqual(flags,target==='prod'?[]:['--dart-define=NEST_MCP_URL=https://fictional.mcp.cloudgate.dev/sbx']);
  const js=execFileSync(process.execPath,[join(root,'tool/bundle.mjs')],{input:JSON.stringify(config)}).toString();
  assert(js.includes(config.origin) && js.includes('nest.'+target+'.login'));
  assert(!js.includes('nest.'+(target==='prod'?'sbx':'prod')+'.login'));
  assert(!js.includes('00000000-0000-4000-8000-') && !js.includes('.mcp.cloudgate.dev'));
  assert(!js.includes('__NEST_ENV__') && !js.includes(sample.proxy));
});
