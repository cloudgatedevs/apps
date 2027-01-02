import assert from 'node:assert/strict';
import {lstatSync,readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {basename,dirname,join} from 'node:path';
import {fileURLToPath} from 'node:url';

// Strict data only. No executable dotenv syntax or process overrides.
function bindings(text) {
  const env = new Map();
  for (const line of text.replace(/^\uFEFF/, '').split(/\r?\n/)) {
    if (!line.trim() || line.trimStart().startsWith('#')) continue;
    const match = /^([A-Z0-9_]+)=([a-zA-Z0-9:./-]+)$/.exec(line);
    assert(match && !env.has(match[1]), 'Invalid or duplicate installation binding');
    env.set(match[1], match[2]);
  }
  const take = key => {
    assert(env.has(key), 'Missing installation binding ' + key);
    const value = env.get(key);
    env.delete(key);
    return value;
  };
  return {env,take};
}

export function parseConfig(text) {
  const {env,take} = bindings(text);
  const tenant = take('VITE_IDP_TENANCY_NAME');
  const hub = take('VITE_IDP_BASE_URL');
  const gateway = take('VITE_CLOUDGATE_API_URL');
  const app = take('VITE_CLOUDGATE_WEB_APP_ID');
  const origin = take('VITE_NEST_ORIGIN');
  const project = take('VITE_CLOUDGATE_API_PROJECT');
  assert(/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(tenant), 'Invalid tenant');
  assert(hub === 'https://hub.cloudgate.dev', 'Unexpected Hub');
  assert(gateway === 'https://' + tenant + '.api.cloudgate.dev' &&
    take('VITE_IDP_API_URL') === gateway, 'Invalid tenant gateway');
  assert(take('VITE_CLOUDGATE_API_ENV') === 'sbx', 'Sandbox only');
  assert(/^https:\/\/[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.app\.cloudgate\.dev$/.test(origin),
    'Use the assigned Cloudgate app origin');
  assert(/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(app) && /[1-9a-f]/.test(app), 'Invalid app ID');
  assert(/^nest(?:-(?:[2-9]|[1-9][0-9]))?$/.test(project), 'Invalid Nest project path');
  // An installation may have a dedicated toolset. Never infer one from the
  // controller name or offer another tenant's default server to a family.
  const mcpUrl = env.has('VITE_NEST_MCP_URL') ? take('VITE_NEST_MCP_URL') : '';
  if (mcpUrl) {
    const base = 'https://' + tenant + '.mcp.cloudgate.dev/sbx';
    const route = mcpUrl.slice(base.length + 1);
    assert(mcpUrl === base || (mcpUrl.startsWith(base + '/') &&
      route.length <= 48 && /^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(route)),
      'Use the exact Sandbox MCP URL for this tenant');
  }
  assert(env.size === 0, 'Unexpected installation binding');
  return Object.freeze({tenant, hub, gateway, origin, project, mcpUrl, proxy:gateway + '/api/app-proxy/' + tenant + '/' + app});
}

export function installation() {
  return parseConfig(readFileSync(new URL('../.env.development',import.meta.url),'utf8'));
}

// Existing direct-workflow apps use a separate, pinned public profile. They
// never inherit the starter's proxy, controller allocation or environment.
export function parseInstalled(text,target,context={}) {
  assert(target==='sbx' || target==='prod','Unknown installed target');
  const {env,take}=bindings(text);
  const tenant=take('VITE_IDP_TENANCY_NAME');
  const app=take('VITE_CLOUDGATE_WEB_APP_ID');
  const returnUrl=take('VITE_IDP_RETURN_URL');
  const hub=take('VITE_IDP_BASE_URL');
  const idpApi=take('VITE_IDP_API_URL');
  const gateway=take('VITE_CLOUDGATE_API_URL');
  const project=take('VITE_CLOUDGATE_API_PROJECT');
  const prod=target==='prod';
  assert(take('VITE_CLOUDGATE_API_ENV')===(prod?'prd':'sbx'),'Wrong installed environment');
  assert(/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(tenant),'Invalid tenant');
  assert(/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(app) && /[1-9a-f]/.test(app),'Invalid app ID');
  assert(/^https:\/\/[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.app\.cloudgate\.dev\/$/.test(returnUrl),'Invalid return URL');
  assert(hub==='https://hub.cloudgate.dev' && idpApi==='https://api.cloudgate.dev','Invalid IdP');
  assert(gateway==='https://'+tenant+'.api.cloudgate.dev','Invalid tenant gateway');
  assert(/^api\/[a-z0-9]+(?:-[a-z0-9]+)*$/.test(project) && project.endsWith('-prod')===prod,'Wrong workflow route');
  const mcpUrl=prod?'':take('VITE_NEST_MCP_URL');
  assert(prod || mcpUrl==='https://'+tenant+'.mcp.cloudgate.dev/sbx','Unexpected MCP server');
  assert(env.size===0,'Unexpected installation binding');
  // Standard Git builds supply no app context. If an editor does provide
  // identity hints, never let them override or contradict the pinned profile.
  assert(context.VITE_CLOUDGATE_BUILD_PREVIEW!=='true','Installed builds cannot run on preview hosts');
  for(const [key,value] of Object.entries({
    VITE_IDP_TENANCY_NAME:tenant,VITE_CLOUDGATE_WEB_APP_ID:app,
    VITE_IDP_RETURN_URL:returnUrl,VITE_CLOUDGATE_API_ENV:prod?'prd':'sbx',
    VITE_IDP_BASE_URL:hub,VITE_IDP_API_URL:idpApi,VITE_CLOUDGATE_API_URL:gateway,
    VITE_CLOUDGATE_API_PROJECT:project,VITE_NEST_MCP_URL:mcpUrl
  })) assert(context[key]===undefined || context[key]===value,'Conflicting app context');
  const origin=returnUrl.slice(0,-1);
  return Object.freeze({origin,tenant,hub,mcpUrl,idpApi,gateway,proxy:gateway,project,environment:target});
}

// Ordinary Web Apps builds run in <workspace>/<clone>/nest. Keep both the
// reviewed profile and its checksum outside the tree that Git updates.
export function installed(target,dir=fileURLToPath(new URL('../',import.meta.url)),context=process.env) {
  assert(target==='sbx' || target==='prod','Unknown installed target');
  const repo=dirname(dir), clone=basename(repo);
  assert(basename(dir)==='nest' && /^[a-zA-Z0-9][a-zA-Z0-9._-]*$/.test(clone) &&
    clone!=='nest-profiles' && lstatSync(join(repo,'.git')).isDirectory(),'Expected a Nest Git clone');
  assert(context.PROJECT===undefined || context.PROJECT===clone+'/nest','Wrong Cloudgate project');
  const profiles=join(dirname(repo),'nest-profiles');
  assert(lstatSync(profiles).isDirectory(),'Expected a regular profile directory');
  const read=ext=>{
    const path=join(profiles,clone+ext);
    assert(lstatSync(path).isFile(),'Expected a regular profile file');
    return readFileSync(path);
  };
  const bytes=read('.env');
  const digest=createHash('sha256').update(bytes).digest('hex');
  const pin=read('.sha256').toString('utf8').replace(/\r?\n$/,'');
  assert(pin===digest+'  '+clone+'.env','Profile or checkout does not match the reviewed checksum');
  return parseInstalled(bytes.toString('utf8'),target,context);
}

export function bridgeOptions({environment='sbx',mcpUrl,...client}) {
  assert(environment==='sbx' || (environment==='prod' && !mcpUrl && client.proxy===client.gateway),
    'Invalid bridge environment');
  // Render the six literal bindings before minification. This preserves the
  // reviewed JS for each target without editing any files in the checkout.
  return {
    define:{
      __NEST_CONFIG__:JSON.stringify(client),
      __NEST_WORKER__:JSON.stringify('/nest-push.js?v='+createHash('sha256')
        .update(readFileSync(new URL('../web/nest-push.js',import.meta.url))).digest('hex')),
    },
    plugins:[{name:'nest-environment',setup(build) {
      build.onLoad({filter:/[\\/]web_src[\\/]idp\.js$/},({path})=>{
        const text=readFileSync(path,'utf8');
        assert.equal(text.split('__NEST_ENV__').length,7,'Review IdP environment bindings');
        assert(!text.includes('sbx') && !text.includes('prod'),'Unexpected fixed environment');
        return {contents:text.replaceAll('__NEST_ENV__',environment),loader:'js'};
      });
    }}],
  };
}

export function connectSources({gateway, idpApi=gateway, tenant, proxy, project, environment='sbx'}) {
  const idp = idpApi + '/api/idp/' + tenant + '/';
  const workflows = proxy + '/' + environment + '/' + project + '/';
  return [idp+'Refresh',idp+'Logout',
    ...['status','register','unregister'].map(action=>idp+'notifications/push/'+action),
    ...['unread-count','list','read'].map(action=>idp+'notifications/'+action),
    ...['state','household','save'].map(route=>workflows+route)].join(' ');
}
