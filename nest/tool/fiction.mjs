// Offline contract tests only. No installation defaults.
import {readFileSync} from 'node:fs';
import {parseConfig} from './config.mjs';
const fields = {
  hubUrl:'https://hub.cloudgate.dev', tenancyName:'fictional', environment:'sbx',
  apiUrl:'https://fictional.api.cloudgate.dev', workflowGatewayUrl:'https://fictional.api.cloudgate.dev',
  webAppId:'00000000-0000-4000-8000-000000000001', projectPath:'nest-2',
  appBaseUrl:'https://fiction-nest.app.cloudgate.dev',
};
export const rendered = readFileSync(new URL('./fixture-bindings.txt',import.meta.url),'utf8')
  .replace(/\{\{(\w+)\}\}/g, (_,name)=>fields[name]);
export const sample = parseConfig(rendered);
