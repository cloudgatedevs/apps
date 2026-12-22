import assert from 'node:assert/strict';
import { access, readFile } from 'node:fs/promises';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const json = async path => JSON.parse(await readFile(path, 'utf8'));

test('the App Store deploys Field Notes with IdP and no custom controller or database', async () => {
  const entry = await json('template.json');
  const pkg = await json('package.json');
  assert.equal(entry.version, pkg.version);
  assert.equal(entry.adminPath, '/backoffice');
  assert.deepEqual(entry.requirements, ['idp']);
  assert.ok(!entry.workflowAccess?.useApiProxy);
  assert.equal(entry.workflows.projectPath, '');
  assert.deepEqual((await json(entry.workflows.file)).Projects, []);
  assert.ok(!entry.workflows.schema && !entry.workflows.sampleData);
  assert.equal(entry.build.buildCommand, 'npm run build');
  assert.equal(entry.build.devBuildCommand, 'npm run build:dev');
  assert.ok(pkg.scripts['build:dev'].includes('--mode development'));
  const setup = await readFile('.env.example', 'utf8');
  assert.match(setup, /^VITE_CLOUDGATE_WEB_APP_ID=\{\{webAppId\}\}$/m);
  assert.match(setup, /^VITE_CLOUDGATE_API_ENV=\{\{environment\}\}$/m);
  assert.doesNotMatch(setup, /apiKey|apiSecret|private.?key|api_(key|secret)/i);
});

test('Home Screen manifest and offline resources are packaged locally', async () => {
  const manifest = await json('public/manifest.webmanifest');
  assert.equal(manifest.display, 'standalone');
  assert.equal(manifest.start_url, '/');
  assert.equal(manifest.scope, '/');
  for (const size of [192, 512]) {
    const icon = manifest.icons.find(item => item.sizes === size + 'x' + size);
    assert.ok(icon?.src.startsWith('/'));
    const png = await readFile('public' + icon.src);
    assert.equal(png.readUInt32BE(16), size);
    assert.equal(png.readUInt32BE(20), size);
  }
  await access('public/offline.html');
  await access('public/favicon.png');
});

test('worker passes authenticated, API and cross-origin requests straight through', async () => {
  const origin = 'https://notes.example.invalid';
  const handlers = {};
  const self = { location: { origin }, addEventListener: (name, handle) => { handlers[name] = handle; } };
  runInNewContext(await readFile('public/sw.js', 'utf8'), { self, URL });
  for (const request of [
    new Request(origin + '/assets/file.js', { headers: { Authorization: 'Bearer test' } }),
    new Request(origin + '/api/idp/qa/notifications/list', { method: 'POST' }),
    new Request(origin + '/api/idp/qa/profile'),
    new Request('https://other.example.invalid/assets/file.js'),
  ]) {
    handlers.fetch({ request, respondWith: () => assert.fail('Worker intercepted ' + request.url) });
  }
});
