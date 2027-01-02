import {test} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {join} from 'node:path';
import {existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {sample,rendered} from './fiction.mjs';
import {parseConfig,connectSources} from './config.mjs';
import {assertSource,bindBridge,bindReleaseAssets,sha,checkBudget,file,paths,publishLocal,root,source} from './package.mjs';
import {plan,runFlutter,stageSources} from './plan.mjs';

const version={frameworkVersion:'3.50.4',dartSdkVersion:'3.14.4'};
const workspace = fn => {
  const work=mkdtempSync(join(tmpdir(),'nest-check-'));
  try { return fn(work); }
  finally { rmSync(work,{recursive:true,force:true}); }
};

test('the synchronous login script changes URL with the shipped bridge',()=>{
  const html=source('web/index.html'), js=Buffer.from('reviewed bridge');
  const page=bindBridge(html,js).toString();
  assert(page.includes('<script src="vendor/nest.js?v='+sha(js)+'"></script>'));
  assert(page.indexOf('vendor/nest.js?')<page.indexOf('flutter_bootstrap.js'));
  assert(!page.includes('src="vendor/nest.js"'));
  assert.notEqual(page,bindBridge(html,Buffer.from('old bridge')).toString());
  assert.throws(()=>bindBridge(Buffer.concat([html,html]),js));
});

test('cached manifests, worker and compiled planner cannot survive a changed asset URL',()=>{
  const worker=source('web/nest-push.js');
  const initial={
    'index.html':source('web/index.html'), 'manifest.json':source('web/manifest.json'),
    'main.dart.js':Buffer.from('planner'), 'nest-push.js':worker,
    'flutter_bootstrap.js':Buffer.from('{"mainJsPath":"main.dart.js"}'),
    'vendor/nest.js':Buffer.from('/nest-push.js?v='+sha(worker)),
  };
  const data={...initial};
  bindReleaseAssets(data);
  for(const name of ['vendor/nest.js','manifest.json','flutter_bootstrap.js'])
    assert(data['index.html'].includes('"'+name+'?v='+sha(data[name])+'"'));
  assert(data['flutter_bootstrap.js'].includes('"main.dart.js?v='+sha(data['main.dart.js'])+'"'));
  const changed={...initial,'main.dart.js':Buffer.from('new planner')};
  bindReleaseAssets(changed);
  assert(!data['index.html'].equals(changed['index.html']));
  assert.throws(()=>bindReleaseAssets({...initial,'nest-push.js':Buffer.from('stale')}),/notification worker/);
  assert.throws(()=>bindReleaseAssets({...initial,'flutter_bootstrap.js':Buffer.from('other')}),/main.dart.js/);
});

test('self-contained source, SDK lock, install metadata and Flutter output',()=>{
  assertSource();
  const app=JSON.parse(source('template.json'));
  const pkg=JSON.parse(source('package.json'));
  assert.equal(pkg.cloudgate.framework,'flutter-web');
  assert.equal(app.version,pkg.version);
  assert.equal(app.version,JSON.parse(source('package-lock.json')).packages[''].version);
  assert.equal(app.build.devBuildCommand,'npm run build:starter');
  assert.equal(app.build.buildCommand,'npm run build:starter:prod');
  assert.equal(app.build.outputDir,'dist');
  assert.deepEqual(app.environments,['sandbox']);
  assert.equal(paths.inputs.length,43);
  assert.equal(new Set(paths.outputs).size,39);
  assert(paths.outputs.includes('nest-push.js') && !paths.outputs.includes('flutter.js'));
  for(const path of paths.outputs) assert(!/^(?:\.|.*\/\.)|\.map$|\.sql$|\.dart$/.test(path));
  for(const name of ['assets/NOTICES','vendor/client-license.txt','vendor/pdfjs-license.txt',
      'assets/assets/Outfit-LICENSE.txt','assets/assets/fonts/NestHan-LICENSE.txt',
      'assets/assets/fonts/NestNumerals-LICENSE.txt','assets/assets/fonts/NotoColorEmoji-LICENSE.txt'])
    assert(paths.outputs.includes(name),name);
  assert.throws(()=>source('../package.json'));
  checkBudget(16_925_000);
  assert.throws(()=>checkBudget(16_925_001));
});

test('only rendered Sandbox bindings and allocated controller paths are accepted',()=>{
  const placeholders=source('tool/fixture-bindings.txt');
  const template=join(root,'.env.example');
  if (existsSync(template))
    assert(placeholders.equals(readFileSync(template)), 'Public binding fixture differs from the starter');
  assert.throws(()=>parseConfig(placeholders.toString()),/Invalid or duplicate installation binding/);
  assert.throws(()=>parseConfig(''));
  assert.throws(()=>parseConfig(rendered+'\nVITE_IDP_TENANCY_NAME=another\n'));
  assert.throws(()=>parseConfig(rendered+'\nEXTRA=ignored\n'));
  for(const [old,value] of [
    ['=sbx','=prod'],['=fictional\n','=other\n'],['https://hub.','https://elsewhere.'],
    ['fictional.api','another.api'],['https://fiction-nest','http://fiction-nest'],
    [sample.origin,sample.origin+'/'],[sample.origin,sample.origin+':443'],
    [sample.origin,sample.origin+'.invalid'],[sample.origin,sample.origin+'?next=1'],
    ['00000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000'],
    ['nest-2','../nest'],['nest-2','nest-100'],['nest-2','another']
  ]) {
    const invalid=rendered.replace(old,value);
    assert.notEqual(invalid,rendered);
    assert.throws(()=>parseConfig(invalid));
  }
  for(const project of ['nest','nest-2','nest-99'])
    assert.equal(parseConfig(rendered.replace('nest-2',project)).project,project);
});

test('MCP setup is optional, bound to this Sandbox and never a browser API',()=>{
  const base = 'https://fictional.mcp.cloudgate.dev/sbx';
  const setup = url => parseConfig(rendered+'\nVITE_NEST_MCP_URL='+url+'\n');
  assert.equal(sample.mcpUrl,'');
  assert(!plan(version,sample)[1].some(arg=>arg.includes('NEST_MCP_URL')));
  for (const url of [base,base+'/nest-family']) {
    const config = setup(url);
    assert.equal(config.mcpUrl,url);
    assert(plan(version,config)[1].includes('--dart-define=NEST_MCP_URL='+url));
    assert.equal(connectSources(config),connectSources(sample));
  }
  const js=execFileSync(process.execPath,[join(root,'tool/bundle.mjs')],
    {input:JSON.stringify(setup(base))}).toString();
  assert(!js.includes('.mcp.cloudgate.dev'));
  for (const url of [base.replace('sbx','prod'), base.replace('fictional','other'),
    base.replace('https:','http:'), base.replace('dev/','dev.invalid/'), base+'/',
    base+'/a/b',base+'/..',base+'/no--dashes',base+'/'+'a'.repeat(49),
    base+'?token=test',base+'#fragment',base.replace('://','://user@')])
    assert.throws(()=>setup(url));
});

test('only the eleven declared URLs appear in the rendered connection policy',()=>workspace(dir=>{
  const staged=stageSources(dir,sample);
  const html=file(dir,'web/index.html').toString();
  const urls=html.match(/https:\/\/[^\s"]+/g);
  assert.deepEqual(urls,[
    sample.gateway+'/api/idp/fictional/Refresh',sample.gateway+'/api/idp/fictional/Logout',
    ...['status','register','unregister'].map(op=>sample.gateway+'/api/idp/fictional/notifications/push/'+op),
    ...['unread-count','list','read'].map(op=>sample.gateway+'/api/idp/fictional/notifications/'+op),
    ...['state','household','save'].map(route=>sample.proxy+'/sbx/nest-2/'+route)
  ]);
  assert.equal(urls.join(' '),connectSources(sample));
  assert(!html.includes('__NEST_'));
  for(const name of staged.filter(n=>n!=='web/index.html')) assert(file(dir,name).equals(source(name)));
}));

test('SDK and lock drift stop the offline compiler',()=>workspace(dir=>{
  assert.throws(()=>plan({...version,frameworkVersion:'different'}));
  assert.throws(()=>plan({...version,dartSdkVersion:'different'}));
  stageSources(dir,sample);
  const calls=[];
  runFlutter(dir,version,args=>calls.push(args));
  assert(calls[0].includes('--offline') && calls[0].includes('--enforce-lockfile'));
  assert(calls[1].includes('--no-pub') && calls[1].includes('--no-web-resources-cdn'));
  assert.throws(()=>runFlutter(dir,version,()=>writeFileSync(join(dir,'pubspec.lock'),'changed')),/lockfile/);
}));

test('the same source binds a second installation without carrying over the first',()=>{
  const other=parseConfig(rendered.replaceAll('fictional','example').replace('fiction-nest','second-nest')
    .replace('000000000001','000000000002').replace('nest-2','nest'));
  const js=execFileSync(process.execPath,[join(root,'tool/bundle.mjs')],{input:JSON.stringify(other)}).toString();
  assert(js.includes(other.proxy) && js.includes(other.origin));
  assert(!js.includes(sample.origin) && !js.includes(sample.gateway) && !js.includes(sample.proxy));
});

test('a repeat build replaces exactly its own output and rejects unrelated files',()=>workspace(dir=>{
  const out=join(dir,'dist');
  const data=Object.fromEntries(paths.outputs.map(k=>[k,Buffer.from(k)]));
  data['main.dart.js']=Buffer.from('nestCall Create an account Continue with Cloudgate nestSessionEnded');
  data['vendor/nest.js']=Buffer.from('nestSessionEnded');
  data['flutter_bootstrap.js']=Buffer.from('"useLocalCanvasKit":true');
  data['assets/NOTICES']=source('licenses/web-additions.txt');
  for(const name of ['nest-push.js','manifest.json']) {
    assert.throws(()=>publishLocal(data,out),new RegExp('Stale notification asset '+name));
    data[name]=source('web/'+name);
  }
  assert.throws(()=>publishLocal(data,out),/Renderer/);
  data['flutter_bootstrap.js']=Buffer.concat([data['flutter_bootstrap.js'],source('web/flutter_bootstrap.js')]);
  publishLocal(data,out);
  data['index.html']=Buffer.from('next');
  publishLocal(data,out);
  assert.equal(file(out,'index.html').toString(),'next');
  writeFileSync(join(out,'unrelated.txt'),'retain');
  assert.throws(()=>publishLocal(data,out),/Unexpected/);
  assert.equal(file(out,'unrelated.txt').toString(),'retain');
}));
