// Offline contract tests only. No installation defaults.
import {readFileSync} from 'node:fs';
import {parseConfig,parseInstalled} from './config.mjs';
const fields = {
  hubUrl:'https://hub.cloudgate.dev', tenancyName:'fictional', environment:'sbx',
  apiUrl:'https://fictional.api.cloudgate.dev', workflowGatewayUrl:'https://fictional.api.cloudgate.dev',
  webAppId:'00000000-0000-4000-8000-000000000001', projectPath:'nest-2',
  appBaseUrl:'https://fiction-nest.app.cloudgate.dev',
};
export const rendered = readFileSync(new URL('./fixture-bindings.txt',import.meta.url),'utf8')
  .replace(/\{\{(\w+)\}\}/g, (_,name)=>fields[name]);
export const sample = parseConfig(rendered);

export function directFixture(target) {
  const prod=target==='prod';
  return [
    'VITE_IDP_TENANCY_NAME=fictional',
    'VITE_CLOUDGATE_WEB_APP_ID=00000000-0000-4000-8000-00000000000'+(prod?'3':'2'),
    'VITE_CLOUDGATE_API_ENV='+(prod?'prd':'sbx'),
    'VITE_IDP_RETURN_URL=https://fiction-'+target+'.app.cloudgate.dev/',
    'VITE_IDP_BASE_URL=https://hub.cloudgate.dev',
    'VITE_IDP_API_URL=https://api.cloudgate.dev',
    'VITE_CLOUDGATE_API_URL=https://fictional.api.cloudgate.dev',
    'VITE_CLOUDGATE_API_PROJECT=api/family'+(prod?'-prod':''),
    ...(prod?[]:['VITE_NEST_MCP_URL=https://fictional.mcp.cloudgate.dev/sbx']),
  ].join('\n')+'\n';
}

export const directSample = target => parseInstalled(directFixture(target),target);
