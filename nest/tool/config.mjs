import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

// Only public App Store placeholders. No defaults, executable dotenv syntax,
// process environment overrides, or runtime discovery from the browser.
export function parseConfig(text) {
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

export function connectSources({gateway, idpApi=gateway, tenant, proxy, project}) {
  const idp = idpApi + '/api/idp/' + tenant + '/';
  const workflows = proxy + '/sbx/' + project + '/';
  return [idp+'Refresh',idp+'Logout',
    ...['status','register','unregister'].map(action=>idp+'notifications/push/'+action),
    ...['state','household','save'].map(route=>workflows+route)].join(' ');
}
