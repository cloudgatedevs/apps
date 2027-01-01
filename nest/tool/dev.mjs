// Developer Build readiness page only. No application API or account flow on a preview host.
import {createServer} from 'node:http';
import assert from 'node:assert/strict';
import {assertSource} from './package.mjs';
assertSource();
assert.equal(process.env.CLOUDGATE_FLUTTER_OFFLINE,'1','Only the Cloudgate runtime can run dev');
assert.deepEqual(process.argv.slice(2),['--host','0.0.0.0','--port','3000']);
createServer((req,res)=>{
  res.setHeader('Content-Security-Policy',"default-src 'none'; base-uri 'none'; form-action 'none'");
  res.setHeader('Content-Type','text/html; charset=utf-8');
  res.setHeader('Cache-Control','no-store');
  res.setHeader('X-Content-Type-Options','nosniff');
  if (req.url!=='/' || !['GET','HEAD'].includes(req.method)){res.writeHead(404);res.end();return;}
  res.end('<!doctype html><html lang="en"><meta charset="utf-8"><title>Nest Sandbox</title><main><h1>Nest Sandbox</h1><p>Developer workspace only. Sign-in and family data are unavailable on preview hosts. Use the approved test origin for browser verification.</p></main></html>');
}).listen(3000,'0.0.0.0');
