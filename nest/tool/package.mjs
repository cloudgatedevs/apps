// Assemble only approved browser paths. No fallback to an old application bundle.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {dirname,join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {readFileSync,lstatSync,existsSync,mkdirSync,mkdtempSync,realpathSync,renameSync,writeFileSync,readdirSync,rmSync} from 'node:fs';
import {sdk,pdf} from './deps.mjs';
import {connectSources} from './config.mjs';
export const root=dirname(dirname(fileURLToPath(import.meta.url)));
export const paths=JSON.parse(readFileSync(join(root,'tool/paths.json')));
export const sha=data=>createHash('sha256').update(data).digest('hex');
export function file(base,name) {
  assert(name.split('/').every(p=>/^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$/.test(p)), 'Unsafe path');
  const abs=resolve(base,name);
  assert(realpathSync(abs)===abs && lstatSync(abs).isFile(),'Non-regular input '+name);
  const bytes=readFileSync(abs);
  assert(bytes.length,'Empty input '+name);
  return bytes;
}
export const source = name => file(root,name);
export function assertSource() {
  for (const name of paths.inputs) source(name);
  assert.equal(sha(source('pubspec.lock')),'1f7adc19bfed29dde9ca5ebe4617a15234b798a9a3099f562e2693a39d139c17');
  assert.deepEqual(readdirSync(join(root,'lib')).sort().map(n=>'lib/'+n),paths.inputs.filter(n=>n.startsWith('lib/')).sort());
  assert.equal(source('web/index.html').toString().split('__NEST_CONNECT__').length,2);
}
// Flutter and the synchronous login bridge must come from the same release.
// A fixed script URL can reuse a pre-notifications bridge after a rollout.
export function bindBridge(html,js) {
  const src='src="vendor/nest.js"';
  const text=html.toString();
  assert.equal(text.split(src).length,2,'Expected one Nest bridge');
  return Buffer.from(text.replace(src,'src="vendor/nest.js?v='+sha(js)+'"'));
}
// The host caches static URLs independently. Pin the browser entry points
// to the actual output bytes, including the loader's generated Dart entry.
export function bindReleaseAssets(data) {
  function pin(parent,attr,name) {
    const part=attr+'"'+name+'"', text=data[parent].toString();
    assert.equal(text.split(part).length,2,'Expected one reference to '+name);
    data[parent]=Buffer.from(text.replace(part,attr+'"'+name+'?v='+sha(data[name])+'"'));
  }
  assert(data['vendor/nest.js'].includes('/nest-push.js?v='+sha(data['nest-push.js'])),
    'Bridge does not select the packaged notification worker');
  data['index.html']=bindBridge(data['index.html'],data['vendor/nest.js']);
  pin('flutter_bootstrap.js','"mainJsPath":','main.dart.js');
  pin('index.html','src=','flutter_bootstrap.js');
  pin('index.html','href=','manifest.json');
}
export function assemble(web,config) {
  assertSource();
  const data={};
  for(const k of paths.outputs){
    if(k==='vendor/nest.js') data[k]=execFileSync(process.execPath,[join(root,'tool/bundle.mjs')],{cwd:root,input:JSON.stringify(config)});
    else if(k==='vendor/client-license.txt') data[k]=file(sdk,'LICENSE');
    else if(k==='vendor/pdfjs-license.txt') data[k]=file(pdf,'LICENSE');
    else if(k.startsWith('vendor/pdf')) data[k]=file(pdf,'build/'+k.slice(7));
    else if(k.startsWith('assets/fonts/fallback/')) data[k]=source('fallback/'+k.split('/').at(-1));
    else if(k==='assets/NOTICES'){
      const notices=file(web,k);
      assert(!notices.includes('Cloudgate client SDK\n\n'),'Duplicate supplemental notices');
      data[k]=Buffer.concat([notices,source('licenses/web-additions.txt')]);
    }else if(k==='assets/FontManifest.json'){
      const fonts=JSON.parse(file(web,k));
      // Flutter generates the fallback as TTF. Both reviewed fallbacks are shipped as WOFF2.
      const base=fonts.filter(f=>f.family!=='Roboto');
      assert.deepEqual(base.map(f=>f.family),['MaterialIcons','Outfit','Nest Numerals','Nest Han','Noto Color Emoji']);
      for(const [family,name] of [['Roboto','Roboto'],['Noto Naskh Arabic','NotoNaskhArabic']])
        base.push({family,fonts:[{asset:'fonts/fallback/'+name+'-Regular.woff2'}]});
      data[k]=Buffer.from(JSON.stringify(base));
    }else data[k]=file(web,k);
  }
  bindReleaseAssets(data);
  assert(data['index.html'].includes(connectSources(config)+'"'), 'CSP and SDK configuration differ');
  // flutter_bootstrap.js already embeds the loader. Keep one copy in the
  // package and fail if Flutter or the HTML ever needs a standalone loader.
  assert(data['flutter_bootstrap.js'].includes(file(web,'flutter.js').toString().trim()) &&
    !data['index.html'].includes('flutter.js'), 'Expected an inline Flutter loader');
  assert(!data['index.html'].includes('__NEST_CONNECT__'));
  return data;
}
// The account inbox, badge and installed-app launch logic add ~16 kB to
// the 16,903,456 byte direct Sandbox fixture. Keep the same 39-file package.
export function checkBudget(total) {
  assert(Number.isSafeInteger(total) && total>0 && total<=16_925_000,'Review Sandbox source-build size');
}
export function inspect(data){
  const names=paths.outputs;
  assert.deepEqual(Object.keys(data).sort(),[...names].sort(),'Output path set changed');
  const tree=createHash('sha256'),files={};
  let total=0;
  for(const k of names){
    const bytes=data[k];assert(Buffer.isBuffer(bytes)&&bytes.length,'Empty output '+k);
    const digest=sha(bytes);
    total+=bytes.length;
    files[k]=[bytes.length,digest];
    tree.update(k).update('\0').update(Buffer.from(digest,'hex'));
  }
  const main=data['main.dart.js'].toString(),boot=data['flutter_bootstrap.js'].toString();
  for (const name of ['nest-push.js','manifest.json'])
    assert(data[name].equals(source('web/'+name)),'Stale notification asset '+name);
  for(const s of ['nestCall','Create an account','Continue with Cloudgate','nestSessionEnded'])assert(main.includes(s),'Missing app marker '+s);
  assert(!/localhost|127\.0\.0\.1|\/prod\/|\/prd\/|access_token|refresh_token|fixture\.js|deviceOnly/i.test(main),'Unapproved planner marker');
  for(const s of ['"useLocalCanvasKit":true',"canvasKitVariant: 'full'","new URL('canvaskit/',document.baseURI)","new URL('assets/fonts/fallback/',document.baseURI)"])assert(boot.includes(s),'Renderer changed: '+s);
  assert(data['assets/NOTICES'].subarray(-source('licenses/web-additions.txt').length).equals(source('licenses/web-additions.txt')),'Missing credits');
  const digest=tree.digest('hex');
  checkBudget(total);
  return {files,count:names.length,bytes:total,sha256:digest};
}
// The hosted builder can reuse its workspace. Only replace a previous Nest
// output with the exact expected file set. Keep the old tree on any build failure.
export function checkPrevious(target) {
  const names = new Set(paths.outputs);
  // A pre-notifications output shipped the inline loader a second time.
  if (!existsSync(join(target,'nest-push.js'))) {
    names.delete('nest-push.js');
    names.add('flutter.js');
  }
  const folders = new Set(paths.outputs.flatMap(name => {
    const parts = name.split('/');
    return parts.slice(1).map((_,i) => parts.slice(0,i+1).join('/'));
  }));
  function visit(dir) {
    for (const entry of readdirSync(join(target,dir),{withFileTypes:true})) {
      const name = dir ? dir+'/'+entry.name : entry.name;
      if (entry.isDirectory() && folders.has(name)) visit(name);
      else assert(entry.isFile() && names.delete(name),'Unexpected file or directory in dist');
    }
  }
  assert(lstatSync(target).isDirectory() && realpathSync(target)===resolve(target),'Invalid dist');
  visit('');
  assert(names.size===0 && file(target,'vendor/nest.js').includes('nestSessionEnded'),
    'Expected a complete previous Nest output');
}

export function publishLocal(data,target) {
  const result=inspect(data);
  const tmp=mkdtempSync(join(dirname(target),'.nest-output-'));
  const next=join(tmp,'next'),previous=join(tmp,'previous');
  for(const [name,bytes] of Object.entries(data)) {
    mkdirSync(dirname(join(next,name)),{recursive:true});
    writeFileSync(join(next,name),bytes,{flag:'wx'});
    assert(file(next,name).equals(bytes),name);
  }
  if(existsSync(target)) {
    checkPrevious(target);
    renameSync(target,previous);
  }
  try {
    renameSync(next,target);
  } catch (error) {
    if(existsSync(previous)) renameSync(previous,target);
    throw error;
  }
  rmSync(tmp,{recursive:true});
  return result;
}
