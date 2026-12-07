import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';

const appId = '12345678-1234-4234-8234-123456789abc';
for (const app of ['shop', 'pos', 'booking', 'jobs', 'courses', 'events']) {
  const { createWorkflowClient } = await import(`../${app}/src/workflow-client.js`);
  const manifest = JSON.parse(await readFile(new URL(`../${app}/template.json`, import.meta.url)));
  const publicRoutes = manifest.workflowAccess.permissions.filter(p => p.public).map(p => p.route);
  test(`${app}: public requests stay unsigned; private requests use this app's proxy and current identity`, async t => {
    const calls = [];
    let token = '', environment = 'sbx';
    t.mock.method(globalThis, 'fetch', async (url, options) => {
      calls.push({ url: String(url), headers: new Headers(options.headers), body: options.body });
      return new Response(JSON.stringify({ ok: true }), { status: 200 });
    });
    const platform = {
      config: { gatewayUrl: 'https://gateway.example', projectPath: `${app}-2`, tenancyName: 'my-tenant' },
      resolveAppIdentity: async () => ({ webAppId: appId, environment }),
      auth: { ensureAccessToken: async () => {}, authHeader: () => token ? { Authorization: `Bearer ${token}` } : {} },
    };
    const client = createWorkflowClient(platform, publicRoutes);
    for (const route of publicRoutes) {
      await client.post('/' + route, { op: 'catalog' });
      assert.equal(calls.at(-1).url, `https://gateway.example/sbx/${app}-2/${route}`);
      assert.equal(calls.at(-1).headers.has('Authorization'), false);
    }
    token = 'current-idp-token'; environment = 'prod';
    await client.post('/private-action', { value: 'saved' });
    assert.equal(calls.at(-1).url, `https://gateway.example/api/app-proxy/my-tenant/${appId}/prod/${app}-2/private-action`);
    assert.equal(calls.at(-1).headers.get('Authorization'), 'Bearer current-idp-token');
    for (const call of calls) for (const name of ['X-Api-Key', 'X-Authentication-Signature', 'X-Timestamp'])
      assert.equal(call.headers.has(name), false);
  });
  test(`${app}: authorization/proxy failures never fall back to a direct private workflow`, async t => {
    const calls = [];
    t.mock.method(globalThis, 'fetch', async url => { calls.push(String(url)); return new Response('{}', { status: 403 }); });
    const client = createWorkflowClient({
      config: { gatewayUrl: 'https://gateway.example', projectPath: app, tenancyName: 'tenant' },
      resolveAppIdentity: async () => ({ webAppId: appId, environment: 'sbx' }),
      auth: { authHeader: () => ({ Authorization: 'Bearer denied-token' }) },
    }, publicRoutes);
    await assert.rejects(client.post('/private-action', {}), error => error.status === 403);
    assert.equal(calls.length, 1);
    assert.ok(calls[0].includes('/api/app-proxy/'));
    assert.throws(() => client.post('/../catalog', {}), /Invalid/);
  });
}
