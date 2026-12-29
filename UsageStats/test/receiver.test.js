'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { parseReport, summarize } = require('../report');
const { handle } = require('../handler');
const { Storage } = require('../storage');

// Invented values only
const report = (change = {}) => JSON.stringify({
  id: '0f8fad5b-d9cb-469f-a165-70867728950e', version: '2026.12.0-beta.7', installation: 'docker', language: 'it', arch: 'arm64',
  uses: { icp: true, dosing: true, ownAdditives: false, saltNotes: false, tests: true, mcp: false, multipleTanks: false }, ...change,
});

/** Object storage in memory. */
class Memory {
  constructor() { this.objects = new Map(); }
  async put(key, value) { this.objects.set(key, { value: JSON.parse(JSON.stringify(value)), modified: this.time || new Date() }); }
  async get(key) { return this.objects.get(key).value; }
  async list(prefix) { return [...this.objects].filter(([k]) => k.startsWith(prefix)).map(([key, o]) => ({ key, modified: o.modified })); }
}

test('a valid report is stored without its ID and without the time of day', () => {
  const r = parseReport(report(), new Date('2026-12-10T13:45:00Z'));
  assert.equal(r.id, '0f8fad5b-d9cb-469f-a165-70867728950e');
  assert.deepEqual(r.record, { version: '2026.12.0-beta.7', installation: 'docker', language: 'it', arch: 'arm64',
    uses: { icp: true, dosing: true, ownAdditives: false, saltNotes: false, tests: true, mcp: false, multipleTanks: false }, day: '2026-12-10' });
});

test('anything beyond the listed fields is refused', () => {
  const bad = [
    report({ tankName: 'Testbecken' }),                 // an extra field
    report({ id: 'not-a-uuid' }), report({ id: '../../x' }),
    report({ version: '2026.12.0; drop' }), report({ installation: 'windows' }), report({ language: 'fr' }), report({ arch: 'mips' }),
    report({ uses: { icp: 'yes' } }), report({ uses: { calcium: true } }), report({ uses: [] }),
    '[]', 'no json', 'x'.repeat(3000),
  ];
  for (const b of bad) assert.ok(parseReport(b).error, b.slice(0, 60));
  const { id, ...withoutId } = JSON.parse(report());
  assert.ok(parseReport(JSON.stringify(withoutId)).error);
});

test('POST stores, GET summary counts the last 30 days and needs the key', async () => {
  const storage = new Memory();
  const deps = { storage, token: 'invented-token', now: new Date('2026-12-10T12:00:00Z') };
  const post = body => handle({ httpMethod: 'POST', path: '/v1/report', body, headers: { 'X-Forwarded-For': '203.0.113.9' } }, {}, deps);

  assert.equal((await post(report())).statusCode, 204);
  assert.equal((await post(report())).statusCode, 204);   // the same installation again: still one
  assert.equal((await post(report({ id: '7c9e6679-7425-40de-944b-e07fc1f90ae7', installation: 'macos', language: 'de', uses: { icp: false } }))).statusCode, 204);
  storage.time = new Date('2026-10-01T00:00:00Z');        // an installation silent for more than 30 days
  await post(report({ id: '16fd2706-8baf-433b-82eb-8c7fada847da' }));
  assert.equal((await post('{"id":1}')).statusCode, 400);
  assert.equal(storage.objects.size, 3);
  // nothing of the request but the report is kept (no IP address)
  assert.ok(![...storage.objects.values()].some(o => JSON.stringify(o.value).includes('203.0.113.9')));

  const get = headers => handle({ httpMethod: 'GET', path: '/v1/summary', headers }, {}, deps);
  assert.equal((await get({})).statusCode, 401);
  assert.equal((await get({ Authorization: 'Bearer wrong' })).statusCode, 401);
  const ok = await get({ authorization: 'Bearer invented-token' });
  assert.equal(ok.statusCode, 200);
  const s = JSON.parse(ok.body);
  assert.equal(s.installations, 2);
  assert.deepEqual(s.installation, { docker: 1, macos: 1 });
  assert.deepEqual(s.language, { it: 1, de: 1 });
  assert.equal(s.uses.icp, 1);
  assert.equal(s.uses.tests, 1);

  assert.equal((await handle({ httpMethod: 'GET', path: '/v1/report' }, {}, deps)).statusCode, 405);
  assert.equal((await handle({ httpMethod: 'GET', path: '/' }, {}, deps)).statusCode, 404);
});

test('slashes at the end of the path do not matter, also a very long row of them', async () => {
  const deps = { storage: new Memory(), token: 'invented-token' };
  const code = async path => (await handle({ httpMethod: 'GET', path }, {}, deps)).statusCode;
  assert.equal(await code('/v1/report///'), 405);
  assert.equal(await code('///'), 404);
  const start = performance.now();
  assert.equal(await code('/'.repeat(200_000) + 'x'), 404);
  assert.ok(performance.now() - start < 1000);   // took 15 s and more with the pattern /\/+$/
});

test('without a key set the summary stays closed', async () => {
  const r = await handle({ httpMethod: 'GET', path: '/v1/summary', headers: { authorization: 'Bearer ' } }, {}, { storage: new Memory(), token: '' });
  assert.equal(r.statusCode, 401);
});

test('summary of no reports', () => {
  assert.deepEqual(summarize([]).installations, 0);
});

test('storage requests are signed with AWS Signature V4 for the bucket path', async () => {
  const calls = [];
  const fake = async (url, init) => { calls.push({ url, init }); return { ok: true, text: async () => '<ListBucketResult><IsTruncated>false</IsTruncated><Contents><Key>reports/a.json</Key><LastModified>2026-12-10T10:00:00.000Z</LastModified></Contents></ListBucketResult>' }; };
  const s = new Storage({ bucket: 'reefvista-usage', region: 'fr-par', accessKey: 'SCWINVENTED', secretKey: 'invented', fetchImpl: fake });
  await s.put('reports/x.json', { a: 1 });
  const list = await s.list('reports/');
  assert.equal(calls[0].url, 'https://s3.fr-par.scw.cloud/reefvista-usage/reports/x.json');
  assert.equal(calls[0].init.method, 'PUT');
  assert.match(calls[0].init.headers.authorization, /^AWS4-HMAC-SHA256 Credential=SCWINVENTED\/\d{8}\/fr-par\/s3\/aws4_request, SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date, Signature=[0-9a-f]{64}$/);
  assert.equal(calls[1].url, 'https://s3.fr-par.scw.cloud/reefvista-usage?list-type=2&prefix=reports%2F');
  assert.deepEqual(list.map(o => o.key), ['reports/a.json']);
});
