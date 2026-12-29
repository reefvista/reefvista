'use strict';
// Receiver of the voluntary anonymous usage statistics of ReefVista (Scaleway Serverless Function, handler `handler.handle`).
//   POST /v1/report   one report of a ReefVista server → stored as reports/<id>.json (overwritten each week). No IP address,
//                     no headers and no time of day are stored, only the fields of the report and the day.
//   GET  /v1/summary  counts of the last 30 days, only with `Authorization: Bearer <SUMMARY_TOKEN>`.
// Old reports disappear by themselves: a lifecycle rule of the bucket deletes objects 90 days after their last change.
// Settings (secrets of the function): BUCKET, REGION, ACCESS_KEY, SECRET_KEY, SUMMARY_TOKEN.
const crypto = require('node:crypto');
const { parseReport, summarize } = require('./report');
const { Storage } = require('./storage');

const ACTIVE_DAYS = 30;

let storage;
function defaultStorage() {
  // trimmed: a value pasted into the console may carry a space or line break
  const env = name => (process.env[name] || '').trim();
  storage ||= new Storage({ bucket: env('BUCKET'), region: env('REGION') || 'fr-par',
                            accessKey: env('ACCESS_KEY'), secretKey: env('SECRET_KEY') });
  return storage;
}

const answer = (statusCode, body) => ({ statusCode, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
                                         body: body === undefined ? '' : JSON.stringify(body) });

/** „/v1/report/“ → „/v1/report“. A loop, not /\/+$/: that takes quadratic time on a long row of slashes (CodeQL, 2026-12-29). */
function withoutEndSlashes(path) {
  let end = path.length;
  while (end > 1 && path[end - 1] === '/') end--;
  return path.slice(0, end);
}

function authorized(headers, token) {
  if (!token) return false;
  const given = Object.entries(headers || {}).find(([k]) => k.toLowerCase() === 'authorization')?.[1] || '';
  const a = Buffer.from(given), b = Buffer.from(`Bearer ${token}`);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

async function readAll(store, items, parallel = 16) {
  const out = [];
  for (let i = 0; i < items.length; i += parallel) {
    const part = await Promise.all(items.slice(i, i + parallel).map(it => store.get(it.key).catch(() => null)));
    out.push(...part.filter(Boolean));
  }
  return out;
}

/** `deps` only for tests: { storage, now, token }. */
async function handle(event, context, deps = {}) {
  const store = deps.storage || defaultStorage();
  const now = deps.now || new Date();
  const method = (event.httpMethod || '').toUpperCase();
  const path = withoutEndSlashes(event.path || '/');
  try {
    if (path === '/v1/report') {
      if (method !== 'POST') return answer(405, { error: 'method' });
      const body = event.isBase64Encoded ? Buffer.from(event.body || '', 'base64').toString('utf8') : (event.body || '');
      const r = parseReport(body, now);
      if (r.error) return answer(400, { error: r.error });
      await store.put(`reports/${r.id}.json`, r.record);
      return answer(204);
    }
    if (path === '/v1/summary') {
      if (method !== 'GET') return answer(405, { error: 'method' });
      if (!authorized(event.headers, deps.token ?? (process.env.SUMMARY_TOKEN || '').trim())) return answer(401, { error: 'unauthorized' });
      const since = now.getTime() - ACTIVE_DAYS * 86_400_000;
      const active = (await store.list('reports/')).filter(o => o.modified && o.modified.getTime() >= since);
      return answer(200, { days: ACTIVE_DAYS, ...summarize(await readAll(store, active)) });
    }
    return answer(404, { error: 'not found' });
  } catch (e) {
    console.error('usage-stats:', e.message);   // never the report, never request headers
    // only the storage status (e.g. „storage PUT 403“), never data of the request
    return answer(500, { error: 'server', detail: /^storage [A-Z]+ \d{3}( [A-Za-z]+)?$/.test(e.message) ? e.message : undefined });
  }
}

module.exports = { handle };
