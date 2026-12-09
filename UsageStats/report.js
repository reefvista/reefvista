'use strict';
// What a ReefVista server may report and how reports are counted. A report has exactly these fields; anything else is refused,
// so the receiver can never store more than the app shows the user before sending (Server/Sources/ReefServerLib/UsageStats.swift
// in the ReefVista repository). Adding a field needs the maintainer's decision and a change on both sides.

const INSTALLATIONS = ['macos', 'linux', 'docker', 'addon', 'unknown'];
const LANGUAGES = ['de', 'it', 'en'];
const ARCHS = ['arm64', 'x86_64', 'other'];
const AREAS = ['icp', 'dosing', 'ownAdditives', 'saltNotes', 'tests', 'mcp', 'multipleTanks'];
const FIELDS = ['id', 'version', 'installation', 'language', 'arch', 'uses'];
const MAX_BYTES = 2048;
const ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const VERSION = /^\d{4}\.\d{1,2}\.\d{1,3}(-[a-z]{1,10}\.\d{1,3})?$/;

/** Checks a report. Returns { id, record } or { error }. `record` is what is stored: no ID inside, only the day. */
function parseReport(body, now = new Date()) {
  if (typeof body !== 'string' || Buffer.byteLength(body) > MAX_BYTES) return { error: 'size' };
  let r;
  try { r = JSON.parse(body); } catch { return { error: 'json' }; }
  if (!r || typeof r !== 'object' || Array.isArray(r)) return { error: 'json' };
  const keys = Object.keys(r);
  if (keys.length !== FIELDS.length || !FIELDS.every(f => keys.includes(f))) return { error: 'fields' };
  if (typeof r.id !== 'string' || !ID.test(r.id)) return { error: 'id' };
  if (typeof r.version !== 'string' || !VERSION.test(r.version)) return { error: 'version' };
  if (!INSTALLATIONS.includes(r.installation)) return { error: 'installation' };
  if (!LANGUAGES.includes(r.language)) return { error: 'language' };
  if (!ARCHS.includes(r.arch)) return { error: 'arch' };
  const u = r.uses;
  if (!u || typeof u !== 'object' || Array.isArray(u)) return { error: 'uses' };
  const areas = Object.keys(u);
  if (areas.some(a => !AREAS.includes(a)) || areas.some(a => typeof u[a] !== 'boolean')) return { error: 'uses' };
  const uses = {};
  for (const a of AREAS) if (a in u) uses[a] = u[a];
  return {
    id: r.id,
    record: { version: r.version, installation: r.installation, language: r.language, arch: r.arch, uses, day: now.toISOString().slice(0, 10) },
  };
}

/** Counts the stored records: per version, installation, language, processor, and how many use each area. */
function summarize(records) {
  const count = (list, key) => list.reduce((m, r) => { m[r[key]] = (m[r[key]] || 0) + 1; return m; }, {});
  const uses = {};
  for (const a of AREAS) uses[a] = records.filter(r => r.uses && r.uses[a] === true).length;
  return {
    installations: records.length,
    version: count(records, 'version'),
    installation: count(records, 'installation'),
    language: count(records, 'language'),
    arch: count(records, 'arch'),
    uses,
  };
}

module.exports = { parseReport, summarize, AREAS, MAX_BYTES };
