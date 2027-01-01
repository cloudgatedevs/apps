import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';

const read = file => readFile(new URL('../' + file, import.meta.url));

test('the four starter icons are distinct square PNGs in their own public folders', async () => {
  const catalog = JSON.parse(await read('apps.json')).apps;
  const hashes = new Set();
  for (const id of ['nest', 'field-notes', 'shop', 'pos']) {
    const matches = catalog.filter(app => app.id === id);
    assert.equal(matches.length, 1);
    assert.deepEqual(matches[0], JSON.parse(await read(id + '/template.json')));
    assert.equal(matches[0].icon, 'https://raw.githubusercontent.com/cloudgatedevs/apps/main/' + id + '/icon.png');
    const bytes = await read(id + '/icon.png');
    assert.equal(bytes.subarray(0, 8).toString('hex'), '89504e470d0a1a0a');
    assert.equal(bytes.readUInt32BE(16), 192);
    assert.equal(bytes.readUInt32BE(20), 192);
    assert(bytes.length < 32768);
    hashes.add(createHash('sha256').update(bytes).digest('hex'));
    const svg = (await read(id + '/icon.svg')).toString();
    assert.doesNotMatch(svg, /<script|href=|<foreignObject/i);
  }
  assert.equal(hashes.size, 4);
});
