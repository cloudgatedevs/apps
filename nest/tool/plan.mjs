import {installation,connectSources} from './config.mjs';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdirSync,mkdtempSync,writeFileSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {basename,join,dirname} from 'node:path';
import {assemble,assertSource,file,publishLocal,root,source,paths as inventory} from './package.mjs';

export function plan(version, {mcpUrl,environment='sbx'} = {}) {
  assert(environment==='sbx' || (environment==='prod' && !mcpUrl),'Unexpected MCP target');
  assert.equal(version.frameworkVersion,'3.50.4','Use the documented Flutter SDK');
  assert.equal(version.dartSdkVersion,'3.14.4','Unexpected Dart version');
  return [
    ['--no-version-check','pub','get','--offline','--enforce-lockfile'],
    ['--no-version-check','build','web','--no-pub','--release','--no-web-resources-cdn',
      '--dart-define=NEST_WEB_ARABIC=true',
      ...(mcpUrl ? ['--dart-define=NEST_MCP_URL=' + mcpUrl] : [])],
  ];
}
export function stageSources(dest,config){
  const paths=inventory.inputs;
  for(const name of paths) {
    const target=join(dest,name);
    mkdirSync(dirname(target),{recursive:true});
    const input=source(name);
    const bytes=name==='web/index.html'
      ? input.toString().replace('__NEST_CONNECT__',connectSources(config))
      : input;
    writeFileSync(target,bytes,{flag:'wx'});
  }
  return paths;
}
export function runFlutter(work,version,run,config) {
  const commands=plan(version,config);
  const locked=file(work,'pubspec.lock');
  for (const args of commands){
    run(args);
    assert(file(work,'pubspec.lock').equals(locked),'Silent pub lockfile change');
  }
}
export function release(config=installation()){
  const target=join(root,'dist');
  assertSource();
  const flutter=join(process.env.FLUTTER_ROOT||'/opt/flutter','bin');
  const version=JSON.parse(file(flutter,'cache/flutter.version.json'));
  plan(version,config);
  // Windows ships flutter.bat. Invoke its prebuilt Dart snapshot directly so
  // neither the workspace path nor installation settings pass through cmd.exe.
  const [command,...prefix]=process.platform==='win32'
    ? [join(flutter,'cache/dart-sdk/bin/dart.exe'),join(flutter,'cache/flutter_tools.snapshot')]
    : [join(flutter,'flutter')];
  const work=mkdtempSync(join(tmpdir(),'nest-sbx-'));
  try {
    stageSources(work,config);
    runFlutter(work,version,args=>execFileSync(command,[...prefix,...args],{
      cwd:work,stdio:'inherit',env:{...process.env,CI:'true',FLUTTER_SUPPRESS_ANALYTICS:'true',DART_SUPPRESS_ANALYTICS:'true'}
    }),config);
    // Always use the engine, shaders, manifests and collector from this exact build.
    const files=assemble(join(work,'build/web'),config);
    const record=publishLocal(files,target);
    console.log(config.environment==='prod'?'Nest Production':'Nest Sandbox',record.count,'files',record.bytes,'bytes',record.sha256);
    return record;
  } finally {
    if(dirname(work)===tmpdir() && basename(work).startsWith('nest-sbx-')) rmSync(work,{recursive:true,force:true});
  }
}
