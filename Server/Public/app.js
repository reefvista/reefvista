'use strict';
/* ReefVista web app: plain JavaScript; data and calculations come from reefserver (/api). */

// ---------- Helpers ----------
const S = { overview: null, tanks: [], measurements: [], agent: [], salts: [], targetRanges: [], settings: null, parameters: {}, testInstructions: null, icp: [], icpElements: [], additionalCatalog: [] };
const MAIN_VALUES = ['calcium', 'magnesium', 'kh', 'nitrate', 'phosphate', 'potassium', 'salinity', 'temperature', 'ph'];
const FORM_VALUES = ['calcium', 'magnesium', 'kh', 'potassium', 'nitrate', 'phosphate', 'temperature', 'density', 'salinity', 'relativeDensity', 'ph'];
const PARAM = { calcium: { name: T('common.calcium'), unit: 'mg/l', st: 0 }, magnesium: { name: T('common.magnesium'), unit: 'mg/l', st: 0 }, kh: { name: 'KH', unit: '°dKH', st: 1 } };
const DAY = 86400;

const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
/** Escaped text with its web addresses as links (sources of salts, since 2026-11-27); trailing punctuation stays outside. */
const linkify = s => esc(s).replace(/https?:\/\/[^\s<]+/g, m => {
  const tail = m.match(/[.,;:)]+$/)?.[0] || '', u = tail ? m.slice(0, -tail.length) : m;
  return `<a href="${u}" target="_blank" rel="noopener">${u}</a>${tail}`;
});
/** A web address for a link, or null: only http(s), so that an imported or edited value like „javascript:…“ never becomes a link. */
const webUrl = u => { const t = String(u ?? '').trim(); return /^https?:\/\/[^\s"'<>]+$/i.test(t) ? t : null; };
/** Numbered source links („1, 2“) from a space-separated list; other entries are skipped. */
// Ko-fi page of the project (like AppVersion.supportURL in ReefCore); only a link, nothing is loaded from Ko-fi
const SUPPORT_URL = 'https://ko-fi.com/reefvista/tip';
/** The project's website in the app language and the source code (since 2026-12-11), under Settings → Data. Only links. */
const WEBSITE_URL = { de: 'https://reefvista.com/de/', it: 'https://reefvista.com/it/' }[LANGUAGE] || 'https://reefvista.com/';
const REPOSITORY_URL = 'https://github.com/reefvista/reefvista';
/** GitHub mark (Octicons „mark-github“, MIT license; trademark of GitHub, used only to link to the project there), inline so it takes
 *  the text color in light and dark mode. */
const GITHUB_MARK = '<svg class="github-mark" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M8 0c4.42 0 8 3.58 8 8a8.013 8.013 0 0 1-5.45 7.59c-.4.08-.55-.17-.55-.38 0-.27.01-1.13.01-2.2 0-.75-.25-1.23-.54-1.48 1.78-.2 3.65-.88 3.65-3.95 0-.88-.31-1.59-.82-2.15.08-.2.36-1.02-.08-2.12 0 0-.67-.22-2.2.82-.64-.18-1.32-.27-2-.27-.68 0-1.36.09-2 .27-1.53-1.03-2.2-.82-2.2-.82-.44 1.1-.16 1.92-.08 2.12-.51.56-.82 1.28-.82 2.15 0 3.06 1.86 3.75 3.64 3.95-.23.2-.44.55-.51 1.07-.46.21-1.61.55-2.33-.66-.15-.24-.6-.83-1.23-.82-.67.01-.27.38.01.53.34.19.73.9.82 1.13.16.45.68 1.31 2.69.94 0 .67.01 1.3.01 1.49 0 .21-.15.45-.55.38A7.995 7.995 0 0 1 0 8c0-4.42 3.58-8 8-8Z"/></svg>';
const sourceLinks = s => s.split(/\s+/).map(webUrl).filter(Boolean).map((u, i) => `<a href="${esc(u)}" target="_blank" rel="noopener">${i + 1}</a>`).join(', ');
/** A colour from a test instruction (#rgb … #rrggbbaa), otherwise `fallback`: the values go into style attributes and SVG. */
const hexColor = (c, fallback) => /^#[0-9a-f]{3,8}$/i.test(String(c ?? '')) ? c : fallback;
const fmt = (x, d = 1) => (x == null || !Number.isFinite(x)) ? '–' : x.toLocaleString(NUMBER_LOCALE, { minimumFractionDigits: d, maximumFractionDigits: d });
const withUnit = (x, d, e) => e ? `${fmt(x, d)} ${e}` : fmt(x, d);
/** Scoops of a powder calculated in grams, not rounded: „ca. 12,5 Messlöffel“ (since 2026-12-06). */
const approxScoops = n => T('dosing.approxAmount', { amount: `${fmt(n, Math.round(n * 10) % 10 ? 1 : 0)} ${T('settings.scoops')}` });
/** Grams of powder „ca. 54 g“, one decimal below 10 g where there is one (7,5 g, but 9 g). */
const approxGrams = g => T('dosing.approxAmount', { amount: fmt(g, g < 10 && Math.round(g * 10) % 10 ? 1 : 0) + ' g' });
/** Number of decimals of a stored value: as many as it really has, at most `max` (0.5 instead of 0.500; 0.172 stays). */
const decimalsOf = (x, max) => { if (x == null || !Number.isFinite(x)) return max; for (let d = 0; d < max; d++) if (Math.abs(x - Number(x.toFixed(d))) < 1e-9) return d; return max; };
const date = t => new Date(t * 1000).toLocaleDateString(NUMBER_LOCALE, { day: '2-digit', month: '2-digit', year: 'numeric' });
/** ISO day („2026-11-30“) in the region format; noon, so no time zone moves it to another day. */
const isoDate = s => date(Date.parse(s + 'T12:00:00') / 1000);
/** Dissolved tanks (since 2026-12-11): marked in lists, read-only until they are in use again. */
const currentTank = () => S.tanks.find(t => t.id === TANK);
/** End of the time axis (since 2026-12-11): now, for a dissolved tank the end of its dissolution day – „3 months“ are then the last
 *  three months before it, and the charts stop there. */
const historyEnd = () => { const d = currentTank()?.dissolvedOn; return d ? Date.parse(d + 'T23:59:59') / 1000 : Date.now() / 1000; };
const tankLabel = t => t.dissolvedOn ? `${t.name} (${T('tanks.dissolvedShort')})` : t.name;
const dateTime = t => new Date(t * 1000).toLocaleString(NUMBER_LOCALE, { day: '2-digit', month: '2-digit', year: 'numeric', hour: HOUR, minute: '2-digit' });
/** Waits until typing pauses; `.now()` runs at once (switches, choices and redraws need no pause; since 2026-12-06). */
const debounce = (fn, ms = 250) => {
  let h; const f = (...a) => { clearTimeout(h); h = setTimeout(() => fn(...a), ms); };
  f.now = (...a) => { clearTimeout(h); return fn(...a); };
  return f;
};

/** Runs `fn` unless the same action (`key`) is still under way: a second tap on „Save“ must not store twice (code review 2026-12-24). */
const UNDER_WAY = new Set();
async function once(key, fn) {
  if (UNDER_WAY.has(key)) return;
  UNDER_WAY.add(key);
  try { await fn(); } finally { UNDER_WAY.delete(key); }
}

/** Reads a number in the notation of the device's region (DECIMAL_COMMA): decimal comma „9,3“ and „1.300“, decimal point „9.3“ and „1,300“.
 *  `dotDecimal`: the dot is always the decimal separator (density). */
function read(text, dotDecimal = false) {
  let t = String(text ?? '').trim().replace(/[\s'’]/g, '');   // also Swiss grouping 1’234.5
  if (!t) return null;
  if (!DECIMAL_COMMA) {
    if (/^[1-9]\d{0,2}(,\d{3})+(\.\d+)?$/.test(t)) t = t.replace(/,/g, '');   // 1,300 = one thousand three hundred; 0,050 stays 0.05
    else t = t.replace(',', '.');                                          // still read 9,3 as 9.3
  } else if (t.includes(',')) t = t.replace(/\./g, '').replace(',', '.');
  else if (!dotDecimal && /^[1-9]\d{0,2}(\.\d{3})+$/.test(t)) t = t.replace(/\./g, '');   // 1.300 = one thousand three hundred; 0.050 stays 0.05
  const n = Number(t);
  return Number.isFinite(n) ? n : null;
}
const inputText = (x, d) => x == null ? '' : x.toLocaleString(NUMBER_LOCALE, { maximumFractionDigits: d, useGrouping: false });
/** Conversion table of a test (since 2026-11-27, like `ReadingTable.value` in ReefCore): exact at a row, linear between rows,
 *  null outside the table. */
function tableValue(tab, x) {
  const r = (tab?.rows || []).filter(p => p.length === 2).sort((a, b) => a[0] - b[0]);
  if (x == null || r.length < 2 || x < r[0][0] - 1e-9 || x > r[r.length - 1][0] + 1e-9) return null;
  for (let i = 0; i < r.length - 1; i++) {
    const [a, b] = [r[i], r[i + 1]];
    if (x > b[0] + 1e-9) continue;
    return b[0] - a[0] < 1e-12 ? a[1] : a[1] + (x - a[0]) / (b[0] - a[0]) * (b[1] - a[1]);
  }
  return r[r.length - 1][1];
}
/** Decimal places of the numbers in one column of a table (display of the converted result). */
const tableDecimals = (tab, col) => Math.max(0, ...(tab?.rows || []).map(p => (String(p[col]).split('.')[1] || '').length));

/** Shown inside Home Assistant (add-on with ingress, since 2026-12-01): the page lives under /api/hassio_ingress/<token>/, so every
 *  path of the app is relative, and addresses built from `location` would point to Home Assistant. */
const INGRESS = location.pathname.includes('/api/hassio_ingress/');

/** `opts.tank`: tank of the request instead of the current one (a save that belongs to the tank it was edited in). */
async function api(path, opts = {}) {
  const tank = opts.tank !== undefined ? opts.tank : TANK;
  const r = await fetch('api/' + path, {
    method: opts.method || 'GET',
    headers: Object.assign({ 'X-Language': LANGUAGE, 'X-Locale': REGION, 'X-Units': IMPERIAL ? 'imperial' : 'metric' }, tank != null ? { 'X-Tank': String(tank) } : {}, opts.body ? { 'Content-Type': 'application/json' } : {}),
    body: opts.body ? JSON.stringify(unitsOut(path, opts.method || 'GET', opts.body)) : undefined,
  });
  if (!r.ok) {
    let m = T('app.errorCode', { n: r.status });
    try { const j = await r.json(); m = j?.error?.message || m; } catch { }
    const error = new Error(m); error.status = r.status;
    throw error;
  }
  return r.status === 204 ? null : unitsIn(path, await r.json());
}

/** Text that may be given in several languages ({de, it, en}) in the app language; missing: English, then German. */
const ltextMix = w => typeof w === 'string' ? w : (w?.[LANGUAGE] || w?.en || w?.de || '');
/** Texts in several languages (e.g. the example own additive) stay as they are while the text shown in the app language is unchanged;
 *  an edited text replaces only that language. */
/** A text after editing in the app language: unchanged stays with all its languages; changed, the app language gets the new text and the
 *  others stay (since 2026-12-06 also for a text in one language only: editing in English adds English to a German text). */
const keepText = (before, text) => {
  if (before == null || before === '') return LANGUAGE === 'de' ? text : { [LANGUAGE]: text };
  const all = typeof before === 'object' ? before : { de: before };
  if (ltextMix(all) === text) return before;
  return LANGUAGE === 'de' && typeof before !== 'object' ? text : { ...all, [LANGUAGE]: text };
};
/** Notes of tank parts and ongoing dosings (since 2026-12-06): shown in the app language if that version exists, otherwise as written
 *  (`remarkLanguage`, older notes German); editing in another language adds that version, in the note's own language changes the note. */
const shownText = (o, k) => o[k + 'Translations']?.[LANGUAGE] || o[k] || '';
function setShownText(o, k, text) {
  const v = text.trim() ? text : null;
  if (v === (shownText(o, k) || null)) return;
  // emptied in any language: the note is gone with all its versions (code review 2026-12-06)
  if (!v) { o[k] = null; o[k + 'Language'] = null; o[k + 'Translations'] = null; return; }
  if (!o[k] || LANGUAGE === (o[k + 'Language'] || 'de')) { o[k] = v; o[k + 'Language'] = v ? LANGUAGE : null; return; }
  const t = { ...(o[k + 'Translations'] || {}) };
  if (v) t[LANGUAGE] = v; else delete t[LANGUAGE];
  o[k + 'Translations'] = Object.keys(t).length ? t : null;
}
const remarkShown = o => shownText(o, 'remark');
const setRemarkShown = (o, text) => setShownText(o, 'remark', text);
/** Name and hint of an own additive in the app language: German (or the first language written) in the field, others in `translations`. */
const ownLanguage = (a, k) => a[k + 'Language'] || 'de';   // language the field itself was first written in
const ownGet = (a, k) => (LANGUAGE !== ownLanguage(a, k) && (a.translations?.[LANGUAGE]?.[k] || (ownLanguage(a, k) !== 'en' && a.translations?.en?.[k]))) || a[k] || '';
function ownSet(a, k, v) {
  if (ownGet(a, k) === v) return;
  // a hint emptied in any language: gone in all of them (code review 2026-12-06); a name is never empty
  if (!v && k === 'hint') {
    a[k] = null; delete a.hintLanguage;
    if (a.translations) for (const t of Object.values(a.translations)) if (t) delete t[k];
    return;
  }
  if (!a[k]) { if (LANGUAGE === 'de') delete a[k + 'Language']; else a[k + 'Language'] = LANGUAGE; }
  if (!a[k] || LANGUAGE === ownLanguage(a, k)) { a[k] = v || null; return; }
  a.translations = { ...(a.translations || {}), [LANGUAGE]: { ...(a.translations?.[LANGUAGE] || {}), [k]: v || null } };
}
/** Equal in content (objects regardless of key order). */
const sameValue = (a, b) => {
  if (a === b) return true;
  if (a == null || b == null || typeof a !== 'object' || typeof b !== 'object' || Array.isArray(a) !== Array.isArray(b)) return a == null && b == null;
  if (Array.isArray(a)) return a.length === b.length && a.every((x, i) => sameValue(x, b[i]));
  const k = new Set([...Object.keys(a), ...Object.keys(b)]);
  return [...k].every(x => sameValue(a[x], b[x]));
};
/** Saves settings as changes only (since 2026-11-29): the fields of `body` that differ from `base` (the state the page started from;
 *  in `agent` field by field) are written onto the current settings of the server. Before, every page sent all settings it had loaded,
 *  so an open page with an older state undid changes made elsewhere in the meantime. */
/** `tank`: the tank the changes were made in – taken when the save starts, so a tank switched meanwhile does not get them
 *  (code review 17). The stored base of the app is only updated while that tank is still the current one. */
/** Agent settings kept per form: maps and lists merged entry by entry in `putSettings` (since 2026-12-06). */
const AGENT_MAPS = ['scoopWeights', 'batchLiters', 'chemicalSolutions'], AGENT_SETS = ['weighedForms'];
const isMap = x => x != null && typeof x === 'object' && !Array.isArray(x);
async function putSettings(body, base = S.settingsBase, tank = TANK) {
  const changed = {}, removed = [], agent = {}, agentRemoved = [];
  for (const k of new Set([...Object.keys(body), ...Object.keys(base || {})])) {
    if (sameValue(body[k], base?.[k])) continue;
    if (k === 'agent' && body.agent && base?.agent) {
      for (const a of new Set([...Object.keys(body.agent), ...Object.keys(base.agent)]))
        if (!sameValue(body.agent[a], base.agent[a])) { if (body.agent[a] === undefined) agentRemoved.push(a); else agent[a] = body.agent[a]; }
    } else if (body[k] === undefined) removed.push(k); else changed[k] = body[k];
  }
  if (!Object.keys(changed).length && !removed.length && !Object.keys(agent).length && !agentRemoved.length) return S.settings;
  const merged = { ...(await api('settings', { tank })), ...changed };
  removed.forEach(k => delete merged[k]);
  if (Object.keys(agent).length || agentRemoved.length) {
    const current = merged.agent || {};
    // per-form maps and lists (scoop weights, „Genau rechnen“, batches, chemical solutions): only the entries changed here, so one device
    // does not drop what another one added meanwhile (code review 2026-12-06)
    for (const a of AGENT_MAPS) if (isMap(agent[a])) {
      const b = isMap(base.agent[a]) ? base.agent[a] : {}, m = { ...(isMap(current[a]) ? current[a] : {}) };
      for (const k of new Set([...Object.keys(agent[a]), ...Object.keys(b)])) if (!sameValue(agent[a][k], b[k])) {
        if (agent[a][k] === undefined) delete m[k]; else m[k] = agent[a][k];
      }
      agent[a] = m;
    }
    for (const a of AGENT_SETS) if (Array.isArray(agent[a])) {
      const b = Array.isArray(base.agent[a]) ? base.agent[a] : [], now = Array.isArray(current[a]) ? current[a] : [];
      const added = agent[a].filter(x => !b.includes(x)), gone = b.filter(x => !agent[a].includes(x));
      agent[a] = [...now.filter(x => !gone.includes(x)), ...added.filter(x => !now.includes(x))];
    }
    merged.agent = { ...current, ...agent }; agentRemoved.forEach(a => delete merged.agent[a]);
  }
  const r = await api('settings', { method: 'PUT', body: merged, tank });
  if (tank === TANK) S.settingsBase = structuredClone(r);
  return r;
}

const NOTICE = $('#notice');
function hint(text) {
  const h = NOTICE;
  // an open dialog covers the page: the message goes into it (code review 2026-12-24: on the phone it stayed hidden behind it)
  const parent = [...document.querySelectorAll('dialog[open]')].pop() || document.body;
  if (h.parentElement !== parent) parent.append(h);
  h.textContent = text;
  h.classList.add('visible');
  clearTimeout(hint.t);
  hint.t = setTimeout(() => h.classList.remove('visible'), 1800);
}

const save = (k, v) => { try { localStorage.setItem('reefvista.' + k, JSON.stringify(v)); } catch { } };
const loadLocal = (k) => { try { return JSON.parse(localStorage.getItem('reefvista.' + k) || 'null'); } catch { return null; } };

/** Units of this device (since 2026-12-04, Settings → Language and display): metric or imperial (US). The server stores and calculates
 *  metric; the web app converts only what it shows and what is typed in. Temperatures are converted where the data arrives
 *  (`unitsIn`) and back where it leaves (`unitsOut`), so every view of a measurement shows °F without its own conversion. */
const IMPERIAL = loadLocal('units') === 'imperial';
const TEMPERATURE_UNIT = IMPERIAL ? '°F' : '°C';
const celsiusToShown = c => c == null || !IMPERIAL ? c : Math.round((c * 1.8 + 32) * 100) / 100;
const shownToCelsius = f => f == null || !IMPERIAL ? f : (f - 32) / 1.8;
/** A shown or typed temperature back to °C: a display that was not changed (the stored value at 0 to 3 shown decimals) keeps the
 *  stored value exactly, otherwise to 0.001 °C (so that 80 °F shows as 80 again, not 80.006). */
// Volumes and lengths (since 2026-12-04): data, API and calculations stay in litres, cm and mm; fields and texts show US
// gallons and inches. Converted at the field: shown with `toShown`, read back with `fromShown`.
const VOLUME_UNIT = IMPERIAL ? 'gal' : 'l', LENGTH_UNIT = IMPERIAL ? 'in' : 'cm', WALL_UNIT = IMPERIAL ? 'in' : 'mm';
// metric per shown unit: 1 US gallon = 3.785411784 l (231 in³, NIST Handbook 44, Appendix C), 1 in = 2.54 cm (exact)
const UNIT_FACTOR = { volume: 3.785411784, length: 2.54, wall: 25.4 };
const toShown = (x, kind) => x == null || !IMPERIAL ? x : x / UNIT_FACTOR[kind];
/** A typed value back in metric; an unchanged field (shown value = stored value rounded) keeps the stored value exactly. */
function fromShown(shown, stored, kind) {
  if (!IMPERIAL || shown == null) return shown;
  if (stored != null && [0, 1, 2, 3].some(d => Math.abs(shown - Number(toShown(stored, kind).toFixed(d))) < 1e-9)) return stored;
  return Math.round(shown * UNIT_FACTOR[kind] * 1000) / 1000;
}
/** A volume of water given in litres: „80 l“ or „21,1 gal“ (gallons with at least one decimal). */
const waterVolume = (l, d = 0) => `${fmt(toShown(l, 'volume'), IMPERIAL ? Math.max(d, 1) : d)} ${VOLUME_UNIT}`;
/** Decimals of a volume field: gallons one more than litres. */
const volumeDecimals = d => IMPERIAL ? d + 1 : d;
// Salt amounts stay in grams; imperial adds pounds (1 lb = 453.59237 g, exact by definition)
const saltUnit = g => IMPERIAL && g != null ? `g (${fmt(g / 453.59237, g < 453.59237 ? 2 : 1)} lb)` : 'g';
/** „2.500 g“, on imperial „2.500 g (5,5 lb)“. */
const saltGrams = g => `${fmt(g, 0)} ${saltUnit(g)}`;

function backToCelsius(shown, stored) {
  if (!IMPERIAL || shown == null) return shown;
  if (stored != null && [0, 1, 2, 3].some(d => Math.abs(shown - Number(celsiusToShown(stored).toFixed(d))) < 1e-9)) return stored;
  return Math.round(shownToCelsius(shown) * 1000) / 1000;
}
/** Stored °C values of what was converted for display: measurement id → temperature, and the temperature target range. */
const CELSIUS = { measurements: new Map(), range: null };
const RANGE_KEYS = ['min', 'max', 'scaleMin', 'scaleMax'];
function rangeShown(r) {
  if (!r) return;
  if (!CELSIUS.range) CELSIUS.range = Object.fromEntries(RANGE_KEYS.map(k => [k, r[k]]));
  for (const k of RANGE_KEYS) r[k] = celsiusToShown(r[k]);
  if (r.defaults) for (const k of RANGE_KEYS) r.defaults[k] = celsiusToShown(r.defaults[k]);
  if (r.unit) r.unit = TEMPERATURE_UNIT;
}
function unitsIn(path, data) {
  if (!IMPERIAL || data == null) return data;
  const p = path.split('?')[0];
  const measurement = m => { if (m?.temperature != null) { CELSIUS.measurements.set(String(m.id), m.temperature); m.temperature = celsiusToShown(m.temperature); } };
  if (p === 'measurements' && Array.isArray(data)) data.forEach(measurement);
  else if (/^measurements\/\d+$/.test(p)) measurement(data);
  else if (p === 'overview') {
    measurement(data.latest);
    const l = data.latestPerValue?.temperature; if (l) l.value = celsiusToShown(l.value);
    CELSIUS.range = null; (data.parameters || []).filter(w => w.id === 'temperature').forEach(rangeShown);
  } else if (p === 'target-ranges' && Array.isArray(data)) { CELSIUS.range = null; data.filter(r => r.parameter === 'temperature').forEach(rangeShown); }
  return data;
}
function unitsOut(path, method, body) {
  if (!IMPERIAL || !body || method === 'GET') return body;
  const p = path.split('?')[0];
  if (/^measurements(\/|$)/.test(p) && body.temperature != null) return { ...body, temperature: backToCelsius(body.temperature, CELSIUS.measurements.get(p.split('/')[1])) };
  if (p === 'target-ranges' && Array.isArray(body)) return body.map(r => r.parameter !== 'temperature' ? r
    : { ...r, ...Object.fromEntries(RANGE_KEYS.filter(k => k in r).map(k => [k, backToCelsius(r[k], CELSIUS.range?.[k])])) });
  return body;
}
/** Display size of the web app, per device (localStorage reefvista.uiScale; since 2026-12-01). Same steps as the Mac app's font scale.
 *  Scaled through the viewport (narrower layout width, larger initial scale) like the browser's own zoom: text, icons and spacing grow
 *  together and the layout widths (600/900 px) follow. Only touch devices honor the viewport tag; on a computer the browser's zoom
 *  (⌘+ / Ctrl++) does the same, so the setting is offered on touch devices only (UI_SCALE_SUPPORTED). */
const UI_SCALES = [0.85, 0.92, 1, 1.1, 1.2, 1.35, 1.5, 1.7, 2];
const UI_SCALE_SUPPORTED = navigator.maxTouchPoints > 0;
const uiScale = () => { const v = loadLocal('uiScale'); return UI_SCALE_SUPPORTED && UI_SCALES.includes(v) ? v : 1; };
function applyUiScale() {
  const meta = document.querySelector('meta[name="viewport"]'), scale = uiScale();
  if (!meta) return;
  // window width in screen points: the visual viewport times its scale stays the same whatever the current zoom
  const vv = window.visualViewport, points = vv ? vv.width * vv.scale : window.innerWidth;
  const content = scale === 1 ? 'width=device-width, initial-scale=1, viewport-fit=cover'
    : `width=${Math.round(points / scale)}, initial-scale=${scale}, minimum-scale=${scale}, viewport-fit=cover`;
  // Only write a changed tag: rewriting it (even unchanged) resets the viewport in Safari on iPad and cancels the scroll that brings
  // a focused field above the keyboard
  if (meta.getAttribute('content') !== content) meta.setAttribute('content', content);
}
applyUiScale();
// Re-apply only when the width changes (rotation, split view), not when the keyboard changes the height
let uiScaleWidth = window.visualViewport ? window.visualViewport.width * window.visualViewport.scale : 0;
let viewportHeight = window.visualViewport?.height ?? 0;
window.visualViewport?.addEventListener('resize', () => {
  const vv = window.visualViewport, points = vv.width * vv.scale;
  // Keyboard closed (the visible height grows back): Safari, above all the home-screen app on the iPad, can leave fixed elements
  // (sidebar, bottom bar) shifted up by the keyboard height until the next rotation; a tiny scroll makes it place them again
  if (vv.height > viewportHeight + 100) setTimeout(() => { window.scrollBy(0, 1); window.scrollBy(0, -1); }, 50);
  viewportHeight = vv.height;
  if (Math.abs(points - uiScaleWidth) < 1) return;
  uiScaleWidth = points;
  clearTimeout(applyUiScale.t); applyUiScale.t = setTimeout(applyUiScale, 150);
});
/** Selected tank, per device (localStorage reefvista.tank); sent as header X-Tank. Unknown or missing: the server takes the first tank. */
let TANK = loadLocal('tank');

function valueFor(m, id) { return id === 'salinity' ? (m.salinity ?? m.salinityCalculated ?? null) : (m[id] ?? m.additional?.[id] ?? null); }
/** Active additional values from home tests (chosen in the settings). */
/** Value is switched on in the settings (fixed values can be switched off; data is kept). */
const isEnabled = id => !!S.parameters[id] && S.parameters[id].active !== false;
const additionalActive = () => Object.values(S.parameters).filter(w => w.additional).map(w => w.id);
/** Details of a value, even if it is switched off: from the overview, otherwise from the catalog of additional values. */
function valueInfo(id) {
  if (S.parameters[id]) return S.parameters[id];
  const k = S.additionalCatalog.find(z => z.key === id);
  return k ? { id, name: k.name, short: k.short, unit: k.unit, decimals: k.decimals, additional: true, active: false,
    min: k.min ?? null, max: k.max ?? null, scaleMin: k.scaleMin ?? null, scaleMax: k.scaleMax ?? null } : null;
}
/** Position of a value relative to a range: `r` = range that rates it (`rangeFor`), default the target range of the test parameters. */
function status(id, v, r = valueInfo(id)) {
  if (v == null || !valueInfo(id) || !r || (r.min == null && r.max == null)) return 'noRange';
  if (r.min != null && v < r.min) return 'low';
  if (r.max != null && v > r.max) return 'high';
  return 'ok';
}
/** Value just outside its range (since 2026-12-01, decision of the maintainer: a fixed share for all values): at most NEAR_SHARE of the
 *  range width beyond the bound; with one bound only, that share of the bound itself. Shown gold instead of bordeaux. */
const NEAR_SHARE = 0.25;
function nearRange(v, min, max) {
  if (v == null) return false;
  const width = min != null && max != null ? max - min : Math.abs(min ?? max ?? 0), tolerance = width * NEAR_SHARE;
  if (!(tolerance > 0)) return false;
  return (min != null && v < min && min - v <= tolerance) || (max != null && v > max && v - max <= tolerance);
}
/** CSS classes of a rated value: '' inside, ' off' outside (bordeaux), ' off near' just outside (gold). */
const offClass = (v, r) => !r || v == null ? '' : (r.min != null && v < r.min) || (r.max != null && v > r.max) ? (nearRange(v, r.min, r.max) ? ' off near' : ' off') : '';
const targetMid = id => { const w = S.parameters[id]; return w && w.min != null && w.max != null ? (w.min + w.max) / 2 : null; };
/** Decimals of a dosing amount: ml and g are whole numbers from 100 upward, all other units (measuring spoons etc.; the server
 *  returns the unit symbol in the language of the request) use one decimal – hence no comparison with the German word. */
/** Dosing step in ml (Settings → Agents, since 2026-11-29): 0,1 / 0,5 / 1 ml; g in 0,1 g; scoops, drops, capsules whole. */
const doseStepMl = () => S.settings?.agent?.doseStepMl || 0.1;
const amountStep = unit => unit === 'ml' ? doseStepMl() : unit === 'g' ? 0.1 : 1;
const quantize = (x, q) => Math.round(Math.round(x / q) * q * 1e6) / 1e6;
// grams to 0,1 g also above 100 g where there is a tenth (126,9 g when weighing, since 2026-12-06); whole scoops without „,0“
const amountDecimals = (x, unit) => unit === 'g' ? (Math.abs(x) >= 100 && Math.abs(x - Math.round(x)) < 1e-9 ? 0 : 1) : unit === 'ml' ? (Math.abs(x) >= 100 || amountStep(unit) >= 1 ? 0 : 1) : (Math.abs(x - Math.round(x)) < 1e-9 ? 0 : 1);

/** Pictograms of „Lösung ansetzen“ (since 2026-11-28, like MixPictogram in the Mac app): a canister, water, powder bag, stirring
 *  arrows, dropper bottle, fill mark, label. viewBox 60 × 60. */
/** Places of n small canisters within 1–59 (since 2026-12-03): up to three in a row, four as 2 × 2, more in rows of three; like
 *  MixPictogram.containerPlaces in the Mac app. [x, y, scale] of the 60 × 60 canister. */
function containerPlaces(n) {
  const cols = n <= 3 ? n : n === 4 ? 2 : 3, rows = Math.ceil(n / cols);
  const s = Math.min(0.55, (58 / cols - 2.4) / 32, (58 / rows - 2) / 49);
  return Array.from({ length: n }, (_, i) => {
    const r = Math.floor(i / cols), inRow = Math.min(cols, n - r * cols), c = i % cols;
    const cx = 30 + (c - (inRow - 1) / 2) * (58 / cols), cy = 31 + (r - (rows - 1) / 2) * (58 / rows);
    return [cx - 30 * s, cy - 32.5 * s, s];
  });
}
function mixPicto(kind, count) {
  const can = '<path class="mp-line" d="M18 14h24l4 6v34a3 3 0 0 1-3 3H17a3 3 0 0 1-3-3V20z"/><rect class="mp-line" x="24" y="8" width="12" height="6" rx="1"/>';
  const water = h => `<rect class="mp-water" x="15" y="${57 - h}" width="30" height="${h - 1}"/>`;
  const parts = {
    containers: containerPlaces(Math.max(1, count || 3)).map(([x, y, s]) => `<g transform="translate(${x.toFixed(2)},${y.toFixed(2)}) scale(${s.toFixed(3)})">${can}</g>`).join(''),
    water: can + water(19) + '<path class="mp-pour" d="M30 0v10"/>',
    measureWater: can + water(35) + '<path class="mp-mark" d="M10 22h40"/><path class="mp-pour" d="M30 0v10"/>',
    powder: can + water(19) + '<path class="mp-bag" d="M40 0l12 4-4 10-12-4z"/><circle class="mp-grain" cx="34" cy="16" r="1.4"/><circle class="mp-grain" cx="32" cy="22" r="1.4"/><circle class="mp-grain" cx="30" cy="28" r="1.4"/>',
    dissolve: can + water(19) + '<path class="mp-turn" d="M8 30a22 22 0 0 1 8-14M52 30a22 22 0 0 0-8-14M14 14l2 3 3-2M46 14l-2 3-3-2"/>',
    liquid: can + water(19) + '<path class="mp-bottle" d="M44 2h8v4l-2 2v6h-4V8l-2-2z"/><circle class="mp-drop" cx="48" cy="20" r="1.8"/>',
    fillUp: can + water(35) + '<path class="mp-mark" d="M10 22h40"/>',
    label: can + '<rect class="mp-label" x="18" y="30" width="24" height="14" rx="1"/><path class="mp-label-lines" d="M21 35h18M21 39h12"/>',
  };
  return `<svg class="mix-picto" viewBox="-2 -2 64 64" aria-hidden="true">${parts[kind] || can}</svg>`;
}
/** „5 l“, „1,5 l“, „237 ml“ (like MixRecipe.volumeText). */
const volumeText = l => l < 1 ? `${fmt(Math.round(l * 1000), 0)} ml` : `${fmt(l, Math.abs(l - Math.round(l)) < 1e-9 ? 0 : Math.abs(l * 10 - Math.round(l * 10)) < 1e-9 ? 1 : 2)} l`;
/** Batch volume of the manufacturer if it is the same for all containers (like MixRecipe.defaultLiters). */
const mixDefault = mix => { const v = [...new Set(mix.parts.map(p => p.liters))]; return v.length === 1 ? v[0] : null; };
function field(id, title, value, unit = '', { decimals = 2, info = '', dotDecimal = false, wide = false, cls = '' } = {}) {
  return `<div class="field${wide ? ' wide' : ''}${cls ? ' ' + cls : ''}"><label for="${id}">${esc(title)}</label>
    <div class="input"><input id="${id}" class="num" inputmode="decimal" autocomplete="off" data-dot-decimal="${dotDecimal ? 1 : 0}" value="${esc(inputText(value, decimals))}">${unit ? `<span class="unit">${esc(unit)}</span>` : ''}</div>
    ${info ? `<div class="info">${info}</div>` : ''}</div>`;
}
const readValue = (id, root = document) => { const el = $('#' + id, root); return el ? read(el.value, el.dataset.dotDecimal === '1') : null; };

function messages(list) { return (list || []).map(m => `<div class="message ${m.level}">${esc(m.text)}</div>`).join(''); }
// ---------- Help (since 2026-12-03) ----------
// One Markdown file per language in help/ (help-de.md …), the same the Mac app shows (ReefCore `HelpDocument`, same syntax):
// "# Title {#id}" starts a page, ##/### headings, "- "/"1. " lists, "> " note, **bold**, *italic*, `code`, [text](#help/id).
const HELP = {};
async function loadHelp() {
  if (!HELP[LANGUAGE]) {
    const r = await fetch(`help/help-${LANGUAGE}.md`, { cache: 'no-cache' });
    if (!r.ok) throw new Error(T('help.unavailable'));
    HELP[LANGUAGE] = parseHelp(await r.text());
  }
  return HELP[LANGUAGE];
}
function parseHelp(md) {
  const pages = []; let block = [], kind = '', comment = false, code = null;   // code: lines of a code block (``` … ```)
  const flush = () => {
    if (block.length && pages.length) pages[pages.length - 1].blocks.push(kind === 'ul' || kind === 'ol' ? { kind, items: block } : { kind: kind || 'p', text: block.join(' ') });
    block = [];
  };
  const add = (k, text) => { if (k !== kind || (k === 'p' && !block.length)) flush(); kind = k; block.push(text); };
  const endCode = () => { pages[pages.length - 1]?.blocks.push({ kind: 'code', text: code.join('\n') }); code = null; };
  for (const raw of md.split(/\r?\n/)) {
    const line = raw.trim();
    // a forgotten closing ``` ends the block at the next page („# Title {#id}“; a shell comment has no id) or the end of the file
    if (code && /^# .*\{#[a-z0-9-]+\}$/.test(line)) endCode();
    if (code) {
      if (line.startsWith('```')) endCode(); else code.push(raw.trimEnd());
      continue;
    }
    if (line.startsWith('```')) { flush(); kind = ''; code = []; continue; }
    if (comment) { if (line.includes('-->')) comment = false; continue; }
    if (line.startsWith('<!--')) { if (!line.includes('-->')) comment = true; continue; }
    if (!line) { flush(); kind = ''; continue; }
    let m;
    if ((m = line.match(/^# (.*?)(?:\s*\{#([a-z0-9-]+)\})?$/))) { flush(); kind = ''; pages.push({ id: m[2] || 'page' + (pages.length + 1), title: m[1], blocks: [] }); }
    else if ((m = line.match(/^(#{2,3}) (.*)$/))) { flush(); kind = ''; pages[pages.length - 1]?.blocks.push({ kind: 'h' + m[1].length, text: m[2] }); }
    else if (line.startsWith('- ')) add('ul', line.slice(2));
    else if ((m = line.match(/^\d+\.\s+(.*)$/))) add('ol', m[1]);
    else if (line.startsWith('>')) add('note', line.slice(1).trim());
    else if (kind === 'ul' || kind === 'ol') block[block.length - 1] += ' ' + line;
    else add('p', line);
  }
  if (code) endCode();
  flush();
  return pages;
}
/** Inline Markdown of the help as safe HTML: escaped first; links only to help pages or http(s). */
function helpInline(text) {
  return esc(text)
    .replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>').replace(/\*(.+?)\*/g, '<em>$1</em>').replace(/`(.+?)`/g, '<code>$1</code>')
    .replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (all, t, href) => href.startsWith('#help/') || /^https?:\/\//.test(href)
      ? `<a href="${href}"${href.startsWith('#') ? '' : ' target="_blank" rel="noopener"'}>${t}</a>` : t);
}
const helpText = p => [p.title, ...p.blocks.flatMap(b => b.items || [b.text])].join('\n');
const fold = s => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
/** Link to the help of a section, next to its heading. */
const helpLink = page => `<a class="help-link" href="#help/${page}" ${iconLabel(T('help.forSection'))}>${icon('help')}</a>`;

async function helpView(main, id) {
  main.innerHTML = `<h1>${T('help.title')}</h1><p class="loading">${T('common.loading')}</p>`;
  let pages;
  try { pages = await loadHelp(); } catch (e) { main.innerHTML = `<h1>${T('help.title')}</h1>${messages([{ level: 'warning', text: e.message }])}`; return; }
  const page = pages.find(p => p.id === id) || pages[0];
  const body = p => p.blocks.map(b => b.kind === 'h2' ? `<h2>${helpInline(b.text)}</h2>` : b.kind === 'h3' ? `<h3>${helpInline(b.text)}</h3>`
    : b.kind === 'ul' ? `<ul>${b.items.map(x => `<li>${helpInline(x)}</li>`).join('')}</ul>`
    : b.kind === 'ol' ? `<ol>${b.items.map(x => `<li>${helpInline(x)}</li>`).join('')}</ol>`
    : b.kind === 'note' ? `<div class="message info"><span>${helpInline(b.text)}</span></div>`
    : b.kind === 'code' ? `<pre class="help-code"><code>${esc(b.text)}</code></pre>`
    : `<p>${helpInline(b.text)}</p>`).join('');
  main.innerHTML = `<h1>${T('help.title')}</h1>
    <div class="help-layout">
      <aside class="help-nav"><div class="field"><div class="input"><input id="help-search" type="search" placeholder="${esc(T('help.search'))}" aria-label="${esc(T('help.search'))}" autocomplete="off"></div></div>
        <ul id="help-list"></ul>
        <div class="field help-select"><select id="help-select" aria-label="${esc(T('help.title'))}"></select></div></aside>
      <article class="card help-page"><h2 class="help-title">${esc(page.title)}</h2>${body(page)}</article>
    </div>`;
  const list = q => {
    const words = fold(q).split(/\s+/).filter(Boolean);
    const found = pages.filter(p => words.every(w => fold(helpText(p)).includes(w)));
    $('#help-list').innerHTML = found.length ? found.map(p => `<li><a href="#help/${p.id}" ${p.id === page.id ? 'aria-current="page"' : ''}>${esc(p.title)}</a></li>`).join('')
      : `<li class="muted">${T('help.notFound')}</li>`;
    // on the phone a select box instead of the list (like the sections of the settings)
    $('#help-select').innerHTML = (found.some(p => p.id === page.id) ? [] : [`<option value="" selected>${T('help.notFound')}</option>`])
      .concat(found.map(p => `<option value="${p.id}" ${p.id === page.id ? 'selected' : ''}>${esc(p.title)}</option>`)).join('');
  };
  list('');
  $('#help-search').addEventListener('input', ev => list(ev.target.value));
  $('#help-select').addEventListener('change', ev => { if (ev.target.value) location.hash = '#help/' + ev.target.value; });
}

/** Line icons for buttons, drawn like the navigation icons and matching the Mac app's SF Symbols (testtube.2,
 *  list.bullet.rectangle, square.and.arrow.down, plus). */
const ICONS = {
  icp: 'M5 3h6 M6 3v14a2 2 0 0 0 4 0V3 M13 3h6 M14 3v14a2 2 0 0 0 4 0V3 M6 11h4 M14 13h4',
  measurements: 'M6 3h9l4 4v14H6z M14 3v5h5 M9 12h7 M9 16h7',
  import: 'M8 9H5v11h14V9h-3 M12 3v11 M8.5 10.5L12 14l3.5-3.5',
  plus: 'M12 5v14 M5 12h14',
  restart: 'M4.5 12a7.5 7.5 0 1 0 2.2-5.3L4 9.4 M4 4.2v5.2h5.2',   // arrow.counterclockwise
  notes: 'M5 4h14a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-8l-4 4v-4H5a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1z M8 8.5h8 M8 12h5',   // text.bubble
  edit: 'M4 20h4L19 9l-4-4L4 16z M13.5 6.5l4 4',   // pencil
  copy: 'M9 8h10v13H9z M5 16V3h10',   // doc.on.doc
  trash: 'M4 6h16 M9 6V4h6v2 M6 6l1 14h10l1-14 M10 10v7 M14 10v7',   // trash
  help: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18z M9.6 9.3a2.5 2.5 0 1 1 3.6 2.3c-.8.4-1.2 1-1.2 1.9v.5 M12 16.8v.2',   // questionmark.circle
  band: 'M3 8h18v8H3z M3 12h18',   // target band (two-value history)
  trend: 'M4 18L20 6 M14 6h6v6',   // straight line with arrow (trend line)
  diamond: 'M12 4l7 8-7 8-7-8z',   // ICP point in the charts
  graph: 'M3 17l5-7 4 4 4-8 5 6',   // line through the points (ICP graph)
  sound: 'M4 9.5h3.5L12 5.5v13l-4.5-4H4z M15.5 9.2a4 4 0 0 1 0 5.6 M18.3 6.6a7.6 7.6 0 0 1 0 10.8',   // speaker.wave.2 (timer sound)
};
const icon = name => `<svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="${ICONS[name]}"/></svg>`;
/** Attributes of an icon-only button: the text as tooltip and for screen readers (like the Mac app's toolbar). */
const iconLabel = text => `title="${esc(text)}" aria-label="${esc(text)}"`;
/** Switch as a chip with icon (history and ICP history): a real checkbox inside, on = tinted. Below 600 px the short text;
 *  fitChips() shortens further when the chips do not fit in one row. The long text is always the tooltip and the screen reader name. */
function chipToggle(id, iconName, long, short, { checked = false, disabled = false, count = null, filled = false } = {}) {
  const longCount = count == null ? '' : ` <span class="chip-count">(${count})</span>`, shortCount = count == null ? '' : ` <span class="chip-count">${count}</span>`;
  const name = count == null ? long : `${long} (${count})`;
  return `<label class="chip-toggle" title="${esc(name)}"><input type="checkbox" id="${id}" aria-label="${esc(name)}" ${checked ? 'checked' : ''} ${disabled ? 'disabled' : ''}>${filled ? icon(iconName).replace('class="icon"', 'class="icon filled"') : icon(iconName)}<span class="chip-long">${esc(long)}${longCount}</span><span class="chip-short">${esc(short)}${shortCount}</span></label>`;
}
/** Keeps each chip row on one line: long text (from 600 px), then the short text, then the icons only. */
function fitChips() {
  const levels = matchMedia('(max-width: 599px)').matches ? ['', 'icons'] : ['', 'short', 'icons'];
  for (const row of $$('.history-options .chips')) {
    for (const level of levels) {
      row.classList.remove('short', 'icons');
      if (level) row.classList.add(level);
      const chips = [...row.children];
      if (chips.every(c => Math.abs(c.offsetTop - chips[0].offsetTop) < 3)) break;
    }
  }
}
let chipsWidth = 0;   // only a change of width matters; the observer is kept in a constant so it is not collected
const CHIPS_RO = window.ResizeObserver ? new ResizeObserver(es => { const w = Math.round(es[0].contentRect.width); if (w !== chipsWidth) { chipsWidth = w; fitChips(); } }) : null;
CHIPS_RO?.observe($('#content'));
addEventListener('resize', () => fitChips());   // also turning the device and the 600 px breakpoint
function seg(id, options, active) {
  return `<div class="seg" role="group" id="${id}">${options.map(([v, t, short]) => `<button type="button" data-v="${v}" aria-pressed="${v === active}"${short ? ` ${iconLabel(t)}` : ''}>${short ? phoneText(t, short) : esc(t)}</button>`).join('')}</div>`;
}
/** Text with a shorter form for the phone (under 600 px); give the long one as tooltip and accessible name where it is cut. */
// Longest names a user can type, as `TextLimit` in ReefCore (the server cuts anything longer; since 2026-12-05)
const MAXLEN = { tank: 40, manufacturer: 40, salt: 60, name: 80, product: 100 };
const phoneText = (long, short) => `<span class="text-long">${esc(long)}</span><span class="text-short">${esc(short)}</span>`;

// ---------- Data ----------
// Test instructions (a third of all data) come only with the views that need them (`TEST_VIEWS`, `loadTests`; since 2026-12-06)
async function loadAll() {
  const tank = TANK;
  const [u, m, mi, sa, zi, icp, ie, zk, pr] = await Promise.all([api('overview'), api('measurements'), api('agents'), api('salts'), api('target-ranges'), api('icp'), api('icp/elements'), api('additional-parameters'), api('dosing-products')]);
  if (tank !== TANK) return;   // another tank was chosen meanwhile: its own load follows
  S.agent = mi; S.salts = sa; S.targetRanges = zi; S.icpElements = ie; S.additionalCatalog = zk; S.products = pr;
  applyReadings(u, m, icp);
  // voluntary update check (since 2026-12-08): only the stored result, the server asks GitHub itself; an older server has no route
  S.update = await api('update').catch(() => null);
  // voluntary anonymous usage statistics (since 2026-12-09): the report as it would be sent; an older server has no route
  S.usage = await api('usage-stats').catch(() => null);
  // version of the server, for the notice after an update (since 2026-12-11)
  S.version = await api('version').catch(() => null);
}
/** After a measurement, test result or ICP analysis was saved or deleted (since 2026-12-06): only overview, measurements and ICP analyses
 *  again, not the catalogs (agents, products, test instructions …), which a measurement does not change. */
async function loadReadings() {
  const tank = TANK;
  const [u, m, icp] = await Promise.all([api('overview'), api('measurements'), api('icp')]);
  if (tank !== TANK) return;   // an answer for the tank shown before must not bring it back (code review 2026-12-24)
  applyReadings(u, m, icp);
}
function applyReadings(u, m, icp) {
  if (u.tankId !== TANK) { TANK = u.tankId; save('tank', TANK); }
  S.tanks = u.tanks;
  S.overview = u; S.measurements = m; S.icp = icp; S.settings = u.settings; S.settingsBase = structuredClone(u.settings);
  S.parameters = Object.fromEntries(u.parameters.map(w => [w.id, w]));
}
/** Views that show or link test instructions: these are loaded first (once, then kept). */
const TEST_VIEWS = new Set(['tests', 'test', 'test-edit', 'settings']);
async function loadTests() { if (!S.testInstructions) S.testInstructions = await api('test-instructions'); }

// ---------- Router ----------
// Keys are the URL hashes (#uebersicht …) and stay German; values are the view functions
const VIEWS = { help: helpView, overview: overviewView, history: historyView, measurements: measurementsView, measurement: measurementForm, dosing: dosingView, salt: saltView, settings: settingsView, tests: testsView, test: testRun, 'test-edit': testEditor, icp: icpView, 'icp-history': icpHistory };
/** Login page (only needed via the internet address behind the reverse proxy). Fields with autocomplete so that iCloud Keychain can fill them in. */
function loginPage(main) {
  $$('.tabs a').forEach(a => a.setAttribute('aria-current', 'false'));
  main.innerHTML = `<div class="login"><img src="icon-192.png" alt="" width="64" height="64"><h1>ReefVista</h1>
    <p class="subtitle">${T('login.pleaseSignIn')}</p>
    <form id="login" class="card">
      <div class="field"><label for="a-user">${T('login.user')}</label><div class="input"><input id="a-user" name="username" autocomplete="username" autocapitalize="off" autocorrect="off" required></div></div>
      <div class="field"><label for="a-password">${T('login.password')}</label><div class="input"><input id="a-password" name="password" type="password" autocomplete="current-password" required></div></div>
      <div id="a-message"></div>
      <button class="button primary" type="submit" style="width:100%">${T('login.signIn')}</button></form></div>`;
  $('#a-user').focus();
  $('#login').addEventListener('submit', async ev => {
    ev.preventDefault();
    const button = $('#login button'); button.disabled = true;
    try {
      await api('login', { method: 'POST', body: { user: $('#a-user').value, password: $('#a-password').value } });
      S.overview = null; await show();
    } catch (e) { $('#a-message').innerHTML = messages([{ level: 'danger', text: e.message }]); button.disabled = false; $('#a-password').select(); }
  });
}

/** First-time setup of a new server (no user yet): user and password for signing in through the internet address, the address
 *  on the home network (prefilled with the address in use) and, optionally, the internet address. Only on the home network. */
function setupPage(main) {
  $$('.tabs a').forEach(a => a.setAttribute('aria-current', 'false'));
  const home = S.setup.fromHomeNetwork;
  main.innerHTML = `<div class="login setup"><img src="icon-192.png" alt="" width="64" height="64"><h1>${T('setup.title')}</h1>
    <p class="subtitle">${T('setup.intro')}</p>
    ${home ? `<form id="setup" class="card">
      <div class="field"><label for="s-user">${T('login.user')}</label><div class="input"><input id="s-user" name="username" autocomplete="username" autocapitalize="off" autocorrect="off" required></div></div>
      <div class="field"><label for="s-pw">${T('login.password')}</label><div class="input"><input id="s-pw" name="new-password" type="password" autocomplete="new-password" required></div><div class="info">${T('setup.passwordHint')}</div></div>
      <div class="field"><label for="s-pw2">${T('setup.passwordRepeat')}</label><div class="input"><input id="s-pw2" type="password" autocomplete="new-password" required></div></div>
      <div class="field"><label for="s-home">${T('setup.homeAddress')}</label><div class="input"><input id="s-home" value="${INGRESS ? '' : esc(location.origin)}" autocapitalize="off" autocorrect="off"${INGRESS ? '' : ' required'}></div><div class="info">${T('setup.homeAddressHint')}</div></div>
      <div class="field"><label for="s-internet">${T('setup.internetAddress')}</label><div class="input"><input id="s-internet" placeholder="https://reef.example.com" autocapitalize="off" autocorrect="off"></div><div class="info">${T('setup.internetAddressHint')}</div></div>
      ${INGRESS ? '' : `<label class="switch field wide"><input type="checkbox" id="s-update"> ${T('setup.updateCheck')}</label><div class="info">${T('setup.updateCheckHint')}</div>`}
      <label class="switch field wide"><input type="checkbox" id="s-usage"> ${T('usage.enable')}</label><div class="info">${T('usage.intro')} ${T('setup.usageStatsHint')}</div>
      <div id="s-message"></div>
      <button class="button primary" type="submit" style="width:100%">${T('setup.submit')}</button></form>`
    : `<div class="errorcard">${T('setup.homeNetworkOnly')}</div>`}</div>`;
  if (!home) return;
  $('#s-user').focus();
  $('#setup').addEventListener('submit', async ev => {
    ev.preventDefault();
    if ($('#s-pw').value !== $('#s-pw2').value) { $('#s-message').innerHTML = messages([{ level: 'danger', text: T('setup.mismatch') }]); return; }
    const button = $('#setup button'); button.disabled = true;
    try {
      S.setup = await api('setup', { method: 'POST', body: { user: $('#s-user').value, password: $('#s-pw').value, homeAddress: $('#s-home').value, internetAddress: $('#s-internet').value, updateCheck: !!$('#s-update')?.checked, usageStats: $('#s-usage').checked } });
      S.overview = null; await show();
    } catch (e) { $('#s-message').innerHTML = messages([{ level: 'danger', text: e.message }]); button.disabled = false; }
  });
}

/** Marks the section of the current page in the sidebar or bottom bar. A hidden ICP entry (phone, or hidden in the settings) leaves its
 *  pages to the measurements, a hidden history entry to the overview. */
function markTab() {
  const part = (location.hash.slice(1) || 'overview').split('/')[0];
  let tab = { measurement: 'measurements', test: 'tests', 'test-edit': 'tests', 'icp-history': 'icp' }[part] || part;
  if (tab === 'icp' && !navVisible('icp')) tab = 'measurements';
  if (tab === 'history' && !navVisible('history')) tab = 'overview';
  $$('.tabs a').forEach(a => a.setAttribute('aria-current', a.dataset.tab === tab ? 'page' : 'false'));
}

/** Order and visibility of the sections in the sidebar and the bottom bar, per device (localStorage reefvista.navOrder and
 *  reefvista.navHidden; since 2026-12-15, wish of the maintainer). The overview stays first, settings (and help) last; the sections in
 *  between can be moved and hidden (Settings → Menu; on a computer also by dragging them in the sidebar). The phone's bottom bar has room
 *  for four of them, the first four shown; the others are reached via “More sections” at the top of the settings page. Without a choice
 *  of its own a phone hides history and ICP analyses, as before (history via the overview's tiles, ICP via the measurements). */
const NAV_MOVABLE = ['history', 'measurements', 'icp', 'dosing', 'tests', 'salt'];
const NAV_PHONE_SLOTS = 4;
const PHONE = matchMedia('(max-width: 599px)'), SIDEBAR = matchMedia('(min-width: 900px)');
const navOrder = () => {
  const saved = [...new Set((loadLocal('navOrder') || []).filter(id => NAV_MOVABLE.includes(id)))];
  return [...saved, ...NAV_MOVABLE.filter(id => !saved.includes(id))];
};
const navHidden = () => {
  const saved = loadLocal('navHidden');
  return Array.isArray(saved) ? saved.filter(id => NAV_MOVABLE.includes(id)) : PHONE.matches ? ['history', 'icp'] : [];
};
const navVisible = id => { const a = $(`.tabs a[data-tab="${id}"]`); return !!a && getComputedStyle(a).display !== 'none'; };
function applyNav() {
  const nav = $('.tabs'), settings = $('.tabs a[data-tab="settings"]'); if (!nav || !settings) return;
  const hidden = navHidden();
  let shown = 0;
  for (const id of navOrder()) {
    const a = $(`a[data-tab="${id}"]`, nav); if (!a) continue;
    nav.insertBefore(a, settings);
    const off = hidden.includes(id);
    a.classList.toggle('nav-hidden', off);
    a.classList.toggle('nav-phone-off', !off && shown++ >= NAV_PHONE_SLOTS);
  }
}
/** Dragging a section in the sidebar (computer, from 900 px) moves it; it can't pass the overview or the settings. */
function navDragging() {
  const nav = $('.tabs'); if (!nav) return;
  let dragged = null;
  const movable = el => { const a = el?.closest?.('a[data-tab]'); return a && NAV_MOVABLE.includes(a.dataset.tab) ? a : null; };
  nav.addEventListener('dragstart', ev => {
    const a = movable(ev.target);
    if (!a || !SIDEBAR.matches) { ev.preventDefault(); return; }
    dragged = a; a.classList.add('dragging');
    ev.dataTransfer.effectAllowed = 'move'; ev.dataTransfer.setData('text/plain', a.dataset.tab);
  });
  nav.addEventListener('dragover', ev => {
    if (!dragged) return;
    ev.preventDefault();
    const a = movable(ev.target); if (!a || a === dragged) return;
    const r = a.getBoundingClientRect();
    nav.insertBefore(dragged, ev.clientY > r.top + r.height / 2 ? a.nextSibling : a);
  });
  nav.addEventListener('drop', ev => { if (dragged) ev.preventDefault(); });
  nav.addEventListener('dragend', () => {
    if (!dragged) return;
    dragged.classList.remove('dragging'); dragged = null;
    save('navOrder', $$('a[data-tab]', nav).map(a => a.dataset.tab).filter(id => NAV_MOVABLE.includes(id)));
    applyNav(); markTab(); dispatchEvent(new Event('reefvista-nav'));   // Settings → Menu shows the new order
  });
}
PHONE.addEventListener('change', () => { applyNav(); markTab(); dispatchEvent(new Event('reefvista-nav')); });

let showRun = 0;   // only the newest call draws: a slow load must not put its view over a later one (code review 2026-12-24)
async function show() {
  const run = ++showRun;
  closeAgentMenu();
  const [part, arg] = (location.hash.slice(1) || 'overview').split('/');
  markTab();
  const f = VIEWS[part] || overviewView;
  keepAwake('test', part === 'test' && !!arg);   // screen stays on while a test instruction is open
  // Fresh element per view so that no event handlers of the previous view are left over
  const old = $('#content'), main = old.cloneNode(false);
  old.replaceWith(main);
  CHIPS_RO?.unobserve(old); CHIPS_RO?.observe(main);   // the observers follow the new element
  LONG_TEXT_OBSERVER.observe(main, { childList: true, subtree: true });
  try {
    if (!S.setup) S.setup = await api('setup');
    if (run !== showRun) return;
    if (S.setup.needsSetup) { setupPage(main); return; }
    if (!S.overview) await loadAll();
    if (run !== showRun) return;
    if (TEST_VIEWS.has(part)) await loadTests();
    if (run !== showRun) return;
    tankBar(); newsBar();
    main.innerHTML = '';
    await f(main, arg);
  } catch (e) {
    if (run !== showRun) return;
    if (e.status === 401) { loginPage(main); return; }
    main.innerHTML = `<h1>ReefVista</h1><div class="errorcard">${T('app.serverUnreachable', { error: esc(e.message) })}<br>${T('app.isServiceRunning')} <button class="button" onclick="location.reload()">${T('app.reload')}</button></div>`;
  }
  window.scrollTo(0, 0);
}
window.addEventListener('hashchange', show);

/** Values entered on another device (since 2026-12-11): back in the app after at least a minute away (home screen app, browser tab), the
 *  readings are fetched again and a view that only shows them is drawn anew at the same scroll position. Forms, tests, calculators and
 *  settings stay as they are, so nothing typed gets lost. */
const RETURN_REFRESH_MS = 60_000;
const READING_VIEWS = new Set(['overview', 'measurements', 'icp', 'history', 'icp-history']);
let hiddenSince = 0;
document.addEventListener('visibilitychange', async () => {
  if (document.visibilityState === 'hidden') { hiddenSince = Date.now(); return; }
  if (!hiddenSince || Date.now() - hiddenSince < RETURN_REFRESH_MS || !S.overview) return;
  hiddenSince = 0;
  try { await loadReadings(); } catch { return; }   // not reachable or signed out: the next action shows it
  const part = (location.hash.slice(1) || 'overview').split('/')[0];
  if (!READING_VIEWS.has(part) || arrangingTiles) return;
  const y = window.scrollY;
  await show();
  window.scrollTo(0, y);
});

// ---------- Tanks ----------
/** Switcher above the content when there is more than one tank. Measurements, ICP analyses, overview, calculators and the
 *  tank settings belong to the selected tank; test parameters, salts, products, limits and test instructions apply to all. */
/** Notice after an update (since 2026-12-11): once per device when the server runs another version than at the last visit, with a link
 *  to the help page „What's new“; the first visit only remembers the version. Closed by the link or ✕. */
const versionLabel = () => S.version?.label || S.version?.version || '';
function newsBar() {
  const bar = $('#newsbar'); if (!bar) return;
  // a later version found by the update check (since 2026-12-12): at the top of every view, with „Install now“ where the server
  // can install it itself, otherwise the way to update; ✕ hides it until the next version
  const u = S.update, later = u?.newer && u.latest && loadLocal('updateDismissed') !== u.latest.label ? u.latest : null;
  if (later) {
    const running = u.install?.state === 'running';
    bar.hidden = false;
    bar.innerHTML = `<div class="tankbar-inner"><div class="newsbar-card update-card"><span id="update-bar-text">${running ? T('update.installRunning', { version: esc(u.install.label) })
      : T('update.overview', { version: `<span class="version">${esc(later.label)}</span>` })}</span>
      ${running ? '' : u.canInstall ? `<button type="button" class="button primary" id="update-bar-install">${T('update.installNow')}</button>` : `<a href="#settings">${T('update.howTo')}</a>`}
      ${webUrl(later.url) ? `<a href="${esc(webUrl(later.url))}" target="_blank" rel="noopener">${T('update.releasePage')}</a>` : ''}
      <button type="button" class="news-close" id="update-bar-close" ${iconLabel(T('news.dismiss'))}>✕</button></div></div>`;
    return;
  }
  const v = versionLabel(), seen = loadLocal('seenVersion');
  if (v && seen == null) save('seenVersion', v);
  bar.hidden = !v || seen == null || seen === v;
  bar.innerHTML = bar.hidden ? '' : `<div class="tankbar-inner"><div class="newsbar-card"><span>${T('news.updated', { version: `<span class="version">${esc(v)}</span>` })}</span>
    <a href="#help/news" class="news-open">${T('news.show')}</a><button type="button" class="news-close" ${iconLabel(T('news.dismiss'))}>✕</button></div></div>`;
}
$('#newsbar')?.addEventListener('click', ev => {
  if (ev.target.closest('#update-bar-install')) {
    const note = text => { const t = $('#update-bar-text'); if (t) t.textContent = text; };
    if (installUpdate(note, e => { note(e.message); ev.target.disabled = false; })) ev.target.disabled = true;
    return;
  }
  if (ev.target.closest('#update-bar-close')) { save('updateDismissed', S.update?.latest?.label); newsBar(); return; }
  if (!ev.target.closest('.news-open, .news-close')) return;
  save('seenVersion', versionLabel()); $('#newsbar').hidden = true;
});

function tankBar() {
  const bar = $('#tankbar'); if (!bar) return;
  bar.hidden = S.tanks.length < 2;
  if (bar.hidden) { bar.innerHTML = ''; return; }
  bar.innerHTML = `<div class="tankbar-inner"><label class="tankbar-label" for="tank-select">${T('tanks.tank')}</label>${seg('tank-seg', S.tanks.map(t => [String(t.id), tankLabel(t)]), String(TANK))}
    <div class="field tank-select"><select id="tank-select">${S.tanks.map(t => `<option value="${t.id}" ${t.id === TANK ? 'selected' : ''}>${esc(tankLabel(t))}</option>`).join('')}</select></div></div>`;
  fitTankBar();
}
/** Buttons while all tanks fit in one row next to the label, otherwise a select box (any width, since 2026-11-27). */
function fitTankBar() {
  const bar = $('#tankbar'); if (!bar || bar.hidden) return;
  bar.classList.remove('compact');
  const label = bar.querySelector('.tankbar-label'), bs = bar.querySelectorAll('#tank-seg button');
  if (!bs.length) return;
  const wrapped = bs[bs.length - 1].offsetTop > bs[0].offsetTop + 2 || bar.querySelector('#tank-seg').offsetTop > label.offsetTop + 8;
  bar.classList.toggle('compact', wrapped);
}
{ let lastWidth = 0;   // only a change of width matters (switching to the select changes the height)
  if ($('#tankbar') && window.ResizeObserver) new ResizeObserver(es => { const w = Math.round(es[0].contentRect.width); if (w !== lastWidth) { lastWidth = w; fitTankBar(); } }).observe($('#tankbar')); }
$('#tankbar')?.addEventListener('click', ev => {
  const b = ev.target.closest('#tank-seg button'); if (b) switchTank(Number(b.dataset.v));
});
$('#tankbar')?.addEventListener('change', ev => { if (ev.target.id === 'tank-select') switchTank(Number(ev.target.value)); });
/** Shows tank `id`; detail views of the previous tank (one measurement, one analysis) go back to their list. */
function switchTank(id, hash) {
  if (id === TANK && !hash) return;
  TANK = id; save('tank', TANK);
  S.overview = null; arrangingTiles = false;
  const part = location.hash.slice(1).split('/')[0];
  const target = hash || ({ measurement: '#measurements', icp: '#measurements', 'icp-history': '#measurements' }[part]);
  if (target && target !== location.hash) location.hash = target; else show();
}

// ---------- Overview ----------
// ---------- Water change ----------
/** Share of the change volume in the effective volume in % (null without values). */
const waterChangeShare = e => e.volume > 0 && e.waterChangeLiters > 0 ? e.waterChangeLiters / e.volume * 100 : null;
/** “every 2 weeks”, “every week”, “every 10 days” */
function intervalText(t) {
  if (!(t > 0)) return '';
  if (t % 7 === 0) return t === 7 ? T('overview.everyWeek') : T('overview.everyNWeeks', { n: t / 7 });
  return t === 1 ? T('overview.daily') : T('overview.everyNDays', { n: fmt(t, 0) });
}

// ---------- Ongoing dosing ----------
const RHYTHM = { day: T('overview.perDay'), week: T('overview.perWeek') };   // "as needed" removed 2026-11-28
const amountText = v => fmt(v, Number.isInteger(v) ? 0 : Math.round(v * 10) === v * 10 ? 1 : 2);
/** Drops, scoops and capsules are stored as ID and shown in the app language (like `DosingUnitWord` in ReefCore);
 *  other units (ml, g, free text) as entered. `unitId` also accepts the words of all three languages. */
const UNIT_LABEL = { drops: 'common.drops', scoops: 'settings.scoops', capsules: 'settings.capsules' };
const unitLabel = u => UNIT_LABEL[u] ? T(UNIT_LABEL[u]) : u || '';
const UNIT_WORDS = { tropfen: 'drops', gocce: 'drops', goccia: 'drops', drops: 'drops', drop: 'drops', 'messlöffel': 'scoops', misurini: 'scoops',
  misurino: 'scoops', scoops: 'scoops', scoop: 'scoops', kapseln: 'capsules', kapsel: 'capsules', capsule: 'capsules', capsules: 'capsules' };
const unitId = text => UNIT_WORDS[String(text || '').trim().toLowerCase()] || text;
/** Unit of a reading table in the app language (catalog tables store German words such as “Tropfen”). */
const readingUnit = tab => unitLabel(unitId(tab.unit));
/** Units dosed only whole (since 2026-11-27): no decimals for scoops, capsules, drops. */
const wholeUnit = u => ['scoops', 'capsules', 'drops'].includes(unitId(u));
/** “60 ml per day”, “5 ml per week” */
function dosingText(d) {
  const amount = d.amount != null ? `${amountText(d.amount)}${d.unit ? ' ' + unitLabel(d.unit) : ''}` : '';
  return amount ? `${amount} ${RHYTHM[d.rhythm] || ''}`.trim() : RHYTHM[d.rhythm] || '';
}

/** Name of an ongoing dosing: catalog products in the app language, otherwise the name as entered. */
const agentName = d => productById(d.product)?.name || d.agent;
/** Form of an ongoing dosing (e.g. „Lösung aus Pulver“), `null` for a free product. */
const dosingForm = d => { const p = productById(d.product); return p ? p.forms.find(f => f.id === d.form) || null : null; };
/** Amounts of an ongoing dosing: one line, or one line per component (name and amount). */
function dosingPartsHtml(d) {
  const f = dosingForm(d), parts = d.parts || [];
  if (parts.length === 1) return `<dd>${esc(dosingText(parts[0]))}</dd>`;
  // Several components: the product row without amount, then one row per component
  return '<dd></dd>' + parts.map(q => `<dt class="dos-sub">${esc(f?.components.find(c => c.id === q.component)?.name || q.name)}</dt><dd>${esc(dosingText(q))}</dd>`).join('');
}

/** Tiles of the overview in the saved order (setting `tileOrder`); new values at the end. */
function tilesSorted(ids) {
  const r = S.settings.tileOrder || [];
  const pos = id => { const i = r.indexOf(id); return i < 0 ? 1000 + ids.indexOf(id) : i; };
  return [...ids].sort((a, b) => pos(a) - pos(b));
}
let arrangingTiles = false;   // Arrange mode of the overview
window.addEventListener('hashchange', () => { if (!['', '#', '#overview'].includes(location.hash)) arrangingTiles = false; });

// ---------- Update check (since 2026-12-08, voluntary) ----------
/** Starts the update on the server after a question; `note` shows the progress (Settings → Data or the bar at the top). */
function installUpdate(note, onFail) {
  const u = S.update;
  if (!confirm(T('update.installConfirm', { version: u.latest.label }))) return false;
  note(T('update.installLoading'));
  api('update/install', { method: 'POST' }).then(state => {
    S.update = state;
    note(T('update.installStarted', { version: state.install?.label || u.latest.label }));
    waitForUpdate();
  }).catch(onFail);
  return true;
}
/** Switches and state under Settings → Data; in the Home Assistant add-on only the hint that Home Assistant offers updates. */
function updateSettingsHtml(u) {
  if (!u) return '';
  if (!u.supported) return `<p class="muted small">${T('update.addon')}</p>`;
  const status = !u.enabled ? '' : !u.checkedAt ? T('update.notYet')
    : u.failed ? T('update.failed', { date: dateTime(u.checkedAt) })
    : u.newer ? `<strong>${T('update.newer', { version: `<span class="version">${esc(u.latest.label)}</span>` })}</strong> <a href="${esc(webUrl(u.latest.url) || '')}" target="_blank" rel="noopener">${T('update.releasePage')}</a><br>${u.canInstall ? T('update.installHint') : T('update.steps.' + (['docker', 'macos', 'linux'].includes(u.installation) ? u.installation : 'linux'), { tag: u.latest.stage ? 'beta' : 'latest' })}`
    : T('update.upToDate', { version: esc(u.current), date: dateTime(u.checkedAt) });
  const i = u.install;
  const install = !i ? '' : `<p class="small" id="e-update-install">${i.state === 'running' ? T('update.installRunning', { version: esc(i.label) })
    : i.state === 'installed' ? T('update.installed', { version: esc(i.label), date: dateTime(i.finishedAt) })
    : `<strong>${T('update.installFailed', { version: esc(i.label), date: dateTime(i.finishedAt) })}</strong>${i.log ? ' ' + T('update.installLog', { path: `<code>${esc(i.log)}</code>` }) : ''}`}</p>`;
  const buttons = [u.enabled ? `<button type="button" class="button" id="e-update-check">${T('update.checkNow')}</button>` : '',
    u.canInstall && i?.state !== 'running' ? `<button type="button" class="button primary" id="e-update-install-now">${T('update.installNow')}</button>` : ''].join('');
  return `<label class="switch field wide"><input type="checkbox" id="e-update-on" ${u.enabled ? 'checked' : ''}> ${T('update.enable')}</label>
    <p class="muted small">${T('update.enableHint')}</p>
    <label class="switch field wide"><input type="checkbox" id="e-update-betas" ${u.includeBetas ? 'checked' : ''} ${u.enabled ? '' : 'disabled'}> ${T('update.betas')}</label>
    ${u.enabled ? `<p class="small" id="e-update-status">${status}</p>` : ''}${install}
    ${buttons ? `<div class="actions" style="justify-content:flex-start">${buttons}</div>` : ''}
    <div id="e-update-message"></div>`;
}
function updateSettingsEvents() {
  const box = $('#e-update');
  if (!box) return;
  const show = u => { S.update = u; box.innerHTML = updateSettingsHtml(u); updateSettingsEvents(); };
  const fail = e => { const m = $('#e-update-message'); if (m) m.innerHTML = messages([{ level: 'danger', text: e.message }]); };
  $('#e-update-on')?.addEventListener('change', ev => api('update', { method: 'PUT', body: { enabled: ev.target.checked } }).then(show).catch(fail));
  $('#e-update-betas')?.addEventListener('change', ev => api('update', { method: 'PUT', body: { includeBetas: ev.target.checked } }).then(show).catch(fail));
  $('#e-update-check')?.addEventListener('click', ev => { ev.target.disabled = true; api('update/check', { method: 'POST' }).then(show).catch(e => { ev.target.disabled = false; fail(e); }); });
  $('#e-update-install-now')?.addEventListener('click', () => {
    const note = text => { const m = $('#e-update-message'); if (m) m.innerHTML = messages([{ level: 'info', text }]); };
    if (installUpdate(note, e => { show(S.update); fail(e); })) box.querySelectorAll('button, input').forEach(b => { b.disabled = true; });
  });
}
/** After the start of an update: the server stops, install.sh swaps the files and starts it again. Asks until the update has
 *  ended (the next start settles it as installed or failed), then reloads the page for the new web app. */
function waitForUpdate() {
  const until = Date.now() + 10 * 60_000;
  const ask = () => api('update').then(u => {
    if (u.install && u.install.state !== 'running') return location.reload();
    if (Date.now() < until) setTimeout(ask, 3000);
  }).catch(() => { if (Date.now() < until) setTimeout(ask, 3000); });
  setTimeout(ask, 5000);
}

// ---------- Anonymous usage statistics (since 2026-12-09, voluntary) ----------
/** Report as the server would send it, shown before anything is sent. */
function usagePreview(u) {
  return `<details class="usage-preview"><summary>${T('usage.preview')}</summary><pre class="help-code">${esc(JSON.stringify(u.report, null, 2))}</pre></details>`;
}
/** One-time question in the overview while the user has not answered (setup or this question). */
function usageQuestion() {
  const u = S.usage;
  if (!u || u.answered) return '';
  return `<div class="card" id="usage-question"><h2>${T('usage.question')}</h2><p class="muted small">${T('usage.intro')}</p>${usagePreview(u)}
    <div class="actions" style="justify-content:flex-start"><button type="button" class="button primary" data-usage="1">${T('usage.yes')}</button><button type="button" class="button" data-usage="0">${T('usage.no')}</button></div>
    <p class="muted small">${T('usage.questionHint')}</p></div>`;
}
function usageQuestionEvents() {
  $('#usage-question')?.addEventListener('click', ev => {
    const b = ev.target.closest('[data-usage]');
    if (!b) return;
    api('usage-stats', { method: 'PUT', body: { enabled: b.dataset.usage === '1' } }).then(u => { S.usage = u; $('#usage-question')?.remove(); })
      .catch(e => { $('#usage-question').insertAdjacentHTML('beforeend', messages([{ level: 'danger', text: e.message }])); });
  });
}
/** Card under Settings: switch, what is sent, state. */
function usageSettingsHtml(u) {
  if (!u) return '';
  const state = !u.receiver ? T('usage.noReceiver') : u.failed ? T('usage.failed') : u.sentAt ? T('usage.sent', { date: dateTime(u.sentAt) }) : '';
  return `<label class="switch field wide"><input type="checkbox" id="e-usage-on" ${u.enabled ? 'checked' : ''}> ${T('usage.enable')}</label>
    <p class="muted small">${T('usage.intro')}</p>${usagePreview(u)}${u.enabled && state ? `<p class="small">${state}</p>` : ''}<div id="e-usage-message"></div>`;
}
function usageSettingsEvents() {
  const box = $('#e-usage-body');
  $('#e-usage-on')?.addEventListener('change', ev => api('usage-stats', { method: 'PUT', body: { enabled: ev.target.checked } })
    .then(u => { S.usage = u; box.innerHTML = usageSettingsHtml(u); usageSettingsEvents(); })
    .catch(e => { $('#e-usage-message').innerHTML = messages([{ level: 'danger', text: e.message }]); ev.target.checked = !ev.target.checked; }));
}

function overviewView(main) {
  const u = S.overview, e = S.settings, latest = u.latest, arranging = arrangingTiles;
  // Lab-only ICP values only when an analysis (or an own measurement) has them
  const tiles = tilesSorted(MAIN_VALUES.filter(isEnabled).concat(additionalActive().filter(id => !isLabOnly(id) || overviewReading(id)))).map(id => {
    const w = S.parameters[id], st = overviewReading(id);
    // Range that rates the value: from its ICP analysis or that of its measurement, if the setting says so (rangeFor)
    const r = rangeFor(id, st?.icp || icpOf(S.measurements.find(m => m.time === st?.time)), st?.value, st?.notDetectable);
    const old = st?.icp ? `<span class="old">${T('overview.icpOn', { date: date(st.time) })}</span>`
      : st && latest && st.time < latest.time - 60 ? `<span class="old">${date(st.time)}</span>` : '<span class="old">&nbsp;</span>';
    const innerContent = `<span class="name"><span>${esc(w.name)}</span><span class="dot status-${status(id, st?.value, r)}${nearRange(st?.value, r?.min, r?.max) ? ' near' : ''}" title="${{ ok: T('overview.withinTargetRange'), low: T('overview.belowTargetRange'), high: T('overview.aboveTargetRange'), noRange: '' }[status(id, st?.value, r)]}"></span></span>
      ${gauge(id, st?.value, false, r, st?.notDetectable ? T('overview.notDetectableShort') : null)}${trend(id)}${old}
      ${sparkline(id)}`;
    return arranging
      ? `<div class="tile" data-id="${id}">${innerContent}<span class="tile-handle"><button type="button" class="arrow" data-r="-1" aria-label="${T('overview.moveForward', { name: esc(w.name) })}" title="${T('overview.moveForward', { name: esc(w.name) })}">‹</button><span class="handle" title="${T('overview.dragMove')}" aria-hidden="true">⠿</span><button type="button" class="arrow" data-r="1" aria-label="${T('overview.moveBack', { name: esc(w.name) })}" title="${T('overview.moveBack', { name: esc(w.name) })}">›</button></span></div>`
      : `<a class="tile" data-id="${id}" href="#history/${id}">${innerContent}</a>`;
  }).join('');
  main.innerHTML = `${usageQuestion()}
    ${currentTank()?.dissolvedOn ? `<div class="message info">${T('tanks.dissolvedNotice', { date: isoDate(currentTank().dissolvedOn) })}</div>` : ''}
    <div class="head"><div><h1>${esc(e.tankName)} ${helpLink('overview')}</h1><p class="subtitle">${T('common.litresEffective', { v: waterVolume(e.volume) })} · ${T('overview.measurementCount', { n: u.measurementCount })}${latest ? ` · ${T('overview.latestOn', { time: dateTime(latest.time) })}` : ''}</p></div>
    <div class="row" style="margin:0">${arranging
      ? `<button type="button" class="button" id="k-default">${T('overview.default')}</button><button type="button" class="button primary" id="k-done">${T('overview.done')}</button>`
      : `<button type="button" class="button" id="k-arrange">${T('overview.arrange')}</button>${currentTank()?.dissolvedOn ? '' : `<a class="button primary icon-only" href="#measurement/new" ${iconLabel(T('measurementForm.newMeasurement'))}>${icon('plus')}</a>`}`}</div></div>
    ${arranging ? `<p class="muted small">${T('overview.arrangeHint')}</p>` : ''}
    <div class="tiles${arranging ? ' arrange' : ''}" id="tiles">${tiles}</div>
    ${latest?.note ? `<div class="card"><h2>${T('overview.noteLatestMeasurement')}</h2><div class="note clamp" id="ov-note">${esc(latest.note)}</div><button type="button" class="more-link note-more" id="ov-note-more" aria-expanded="false" aria-controls="ov-note" hidden>${T('overview.showMore')}</button></div>` : ''}
    <div class="card"><h2>${T('common.currentDosing')} <small>${T('overview.asPerSettings')}</small></h2>
      <dl class="list dosinglist">${(e.dosings || []).map((d, i) => `<dt><a class="dos-link" href="#settings/dosing-${i}" title="${esc(T('overview.editInSettings'))}">${esc(agentName(d))}</a>${dosingForm(d) ? `<span class="remark">${esc(dosingForm(d).label)}</span>` : ''}${remarkShown(d) ? `<span class="remark">${esc(remarkShown(d))}</span>` : ''}</dt>${dosingPartsHtml(d)}`).join('')}
      <dt><a class="dos-link" href="#settings/water" title="${esc(T('overview.editInSettings'))}">${T('common.waterChange')}</a>${(a => a != null ? `<span class="remark">${T('overview.shareOfEffectiveVolume', { p: fmt(a, 1) })}${e.waterChangeIntervalDays > 0 ? `, ${T('common.sharePerWeek', { p: fmt(a * 7 / e.waterChangeIntervalDays, 1) })}` : ''}</span>` : '')(waterChangeShare(e))}</dt><dd>${waterVolume(e.waterChangeLiters)} ${intervalText(e.waterChangeIntervalDays)}, ${T('overview.mixedBatchLitres', { v: waterVolume(e.batchLiters) })}</dd></dl></div>`;
  noteWithMore($('#ov-note'), $('#ov-note-more'));
  usageQuestionEvents();
  if (arranging) enableTileArranging(main); else $('#k-arrange').addEventListener('click', () => { arrangingTiles = true; overviewView(main); });
}

/** Arrange mode: dragging the handle (pointer events, also by touch) or arrow keys; saves into the settings. */
function enableTileArranging(main) {
  const grid = $('#tiles');
  const persist = debounce(async () => {
    const e = structuredClone(S.settings), visible = $$('.tile', grid).map(k => k.dataset.id);
    e.tileOrder = visible.concat((e.tileOrder || []).filter(id => !visible.includes(id)));
    try { S.settings = await putSettings(e); S.overview.settings = S.settings; hint(T('overview.orderSaved')); }
    catch (err) { hint(err.message); }
  }, 400);
  $('#k-done').addEventListener('click', () => { arrangingTiles = false; overviewView(main); });
  $('#k-default').addEventListener('click', async () => {
    const e = structuredClone(S.settings); e.tileOrder = [];
    try { S.settings = await putSettings(e); S.overview.settings = S.settings; hint(T('overview.defaultOrder')); overviewView(main); }
    catch (err) { hint(err.message); }
  });
  grid.addEventListener('click', ev => {
    const p = ev.target.closest('.arrow'); if (!p) return;
    const k = p.closest('.tile');
    if (p.dataset.r === '-1' && k.previousElementSibling) k.previousElementSibling.before(k);
    if (p.dataset.r === '1' && k.nextElementSibling) k.nextElementSibling.after(k);
    p.focus(); persist();
  });
  let dragged = null;
  grid.addEventListener('pointerdown', ev => {
    const g = ev.target.closest('.handle'); if (!g) return;
    dragged = g.closest('.tile'); dragged.classList.add('dragging');
    g.setPointerCapture(ev.pointerId); ev.preventDefault();
  });
  grid.addEventListener('pointermove', ev => {
    if (!dragged) return;
    const target = document.elementFromPoint(ev.clientX, ev.clientY)?.closest('.tile');
    if (!target || target === dragged || target.parentElement !== grid) return;
    const allItems = [...grid.children];
    if (allItems.indexOf(dragged) < allItems.indexOf(target)) target.after(dragged); else target.before(dragged);
  });
  const end = () => { if (!dragged) return; dragged.classList.remove('dragging'); dragged = null; persist(); };
  grid.addEventListener('pointerup', end);
  grid.addEventListener('pointercancel', end);
}

// ---------- Display scale: gauge and range bar ----------
/** Position of a value on the display scale (0…1, clamped to the edge when outside); null without a scale. */
function scaleFraction(id, v) {
  const w = valueInfo(id);
  if (v == null || !w || w.scaleMin == null || w.scaleMax == null || w.scaleMax <= w.scaleMin) return null;
  return Math.min(1, Math.max(0, (v - w.scaleMin) / (w.scaleMax - w.scaleMin)));
}
const distanceToTarget = (id, v, w = S.parameters[id]) => w.min != null && v < w.min ? w.min - v : w.max != null && v > w.max ? v - w.max : 0;

/** Semicircle gauge over 270°: gray scale, green target zone, dot at the measured value, value in the middle.
 *  `r`: range that rates the value (`rangeFor`), default the target range. */
function gauge(id, v, mini = false, r = valueInfo(id), label = null) {
  const w = valueInfo(id), a = scaleFraction(id, v);
  const text = label ?? (v == null ? '–' : fmt(v, decimalsOf(v, w.decimals)));
  if (a == null) return `<span class="value">${text}<small>${esc(w.unit)}</small></span>`;
  const R = 44, CX = 60, CY = 56, W0 = -135, W1 = 135;
  const pt = g => { const r = (g - 90) * Math.PI / 180; return [CX + R * Math.cos(r), CY + R * Math.sin(r)]; };
  const arc = (g0, g1) => { const [x0, y0] = pt(g0), [x1, y1] = pt(g1); return `M${x0.toFixed(1)} ${y0.toFixed(1)}A${R} ${R} 0 ${g1 - g0 > 180 ? 1 : 0} 1 ${x1.toFixed(1)} ${y1.toFixed(1)}`; };
  const angle = x => W0 + (W1 - W0) * x;
  const z0 = scaleFraction(id, r.min ?? w.scaleMin), z1 = scaleFraction(id, r.max ?? w.scaleMax);
  const zone = r.min != null || r.max != null ? `<path class="g-target" d="${arc(angle(z0), angle(Math.max(z1, z0 + .005)))}"/>` : '';
  const [px, py] = pt(angle(a)), off = offClass(v, r);
  return `<svg class="gauge${off}" viewBox="0 0 120 100" role="img" aria-label="${esc(w.name)} ${esc(label ?? withUnit(v, decimalsOf(v, w.decimals), w.unit))}">
    <path class="g-track" d="${arc(W0, W1)}"/>${zone}
    <circle class="g-dot${off}" cx="${px.toFixed(1)}" cy="${py.toFixed(1)}" r="6.5"/>
    <text class="g-value" x="${CX}" y="${CY + (mini ? 9 : 6)}" ${mini ? `style="font-size:${text.length > 5 ? 22 : text.length > 4 ? 26 : 30}px"` : `font-size="${text.length > 5 ? 18 : 22}"`}>${text}</text>
    <text class="g-unit" x="${CX}" y="${CY + (mini ? 28 : 22)}"${mini ? ' style="font-size:15px"' : ''}>${esc(w.unit)}</text></svg>`;
}

/** Change from the previous measurement of the same value; green if the distance to the target range shrinks. */
function trend(id) {
  const w = S.parameters[id], withValue = S.measurements.filter(m => valueFor(m, id) != null);
  if (withValue.length < 2) return '<span class="trend">&nbsp;</span>';
  const newer = valueFor(withValue[0], id), old = valueFor(withValue[1], id), d = newer - old;
  const threshold = Math.pow(10, -w.decimals) / 2;
  const arrow = d > threshold ? '↑' : d < -threshold ? '↓' : '→';
  const da = distanceToTarget(id, newer, rangeFor(id, icpOf(withValue[0]), newer)) - distanceToTarget(id, old, rangeFor(id, icpOf(withValue[1]), old));
  const cssClass = da < -1e-9 ? 'better' : da > 1e-9 ? 'worse' : '';
  const previousDate = new Date(withValue[1].time * 1000).toLocaleDateString(NUMBER_LOCALE, { day: '2-digit', month: '2-digit', year: '2-digit' });
  return `<span class="trend ${cssClass}" title="${T('gauge.previouslyOn', { value: esc(withUnit(old, w.decimals, w.unit)), date: date(withValue[1].time) })}">${arrow} ${d > 0 ? '+' : ''}${fmt(d, w.decimals)} ${T('gauge.since', { date: previousDate })}</span>`;
}

/** Compact range bar for the measurement list; `r`: range that rates the value (`rangeFor`), default the target range. */
function rangeBar(id, v, short, r = valueInfo(id)) {
  const w = valueInfo(id), a = scaleFraction(id, v), off = offClass(v, r);
  const head = `<span class="vb-head"><b>${esc(short ?? w.short)}</b>${withUnit(v, decimalsOf(v, w.decimals), w.unit)}</span>`;
  if (a == null) return `<span class="vb${off}">${head}</span>`;
  const z0 = scaleFraction(id, r.min ?? w.scaleMin) * 100, z1 = scaleFraction(id, r.max ?? w.scaleMax) * 100;
  const band = r.min != null || r.max != null ? `<rect class="vb-band" x="${z0.toFixed(1)}" y="1" width="${Math.max(z1 - z0, .8).toFixed(1)}" height="6" rx="1"/>` : '';
  return `<span class="vb${off}">${head}<svg viewBox="0 0 100 8" preserveAspectRatio="none" aria-hidden="true"><rect class="vb-track" x="0" y="3" width="100" height="2" rx="1"/>${band}<rect class="vb-mark" x="${Math.min(98, Math.max(0, a * 100 - 1)).toFixed(1)}" y="0" width="2" height="8"/></svg></span>`;
}

/** Color of the name tag per value (gauge view of the measurement list); additional values get a color from the reserve. */
const VALUE_COLOR = { calcium: '#2f80c8', magnesium: '#e08a1e', kh: '#8a4fbf', potassium: '#3f9a5a', nitrate: '#c2412d', phosphate: '#cf6417',
  temperature: '#d9a21b', density: '#7a52b3', salinity: '#5b6fc4', relativeDensity: '#7a52b3', ph: '#16918a' };
const SPARE_COLORS = ['#6b7d8f', '#a0527a', '#4c8c9e', '#8c7a3a', '#5d7f3c', '#9a5a4a'];
const valueColor = id => VALUE_COLOR[id] || SPARE_COLORS[[...id].reduce((s, c) => s + c.charCodeAt(0), 0) % SPARE_COLORS.length];

/** Small gauge with a colored name tag for the gauge view of the measurement list; tag with the short name (Ca, NO₃, PO₄ …),
 *  full name as tooltip. */
function miniGauge(id, v, name, r = valueInfo(id)) {
  const w = valueInfo(id);
  return `<span class="mg${offClass(v, r)}" title="${esc(w.name)}: ${esc(withUnit(v, decimalsOf(v, w.decimals), w.unit))}">${gauge(id, v, true, r)}<span class="mg-name" style="--wf:${valueColor(id)}">${esc(name ?? w.short ?? w.name)}</span></span>`;
}

/** Points of a tile's sparkline, oldest first: own measurements and the values of the ICP analyses (a value the lab did not
 *  detect as 0, like on the tile; an analysis whose linked measurement has the value itself counts once). The last 180 days,
 *  at least the last 5 points, so values measured only now and then by a lab still get a line. */
function sparkPoints(id) {
  const p = S.measurements.map(m => ({ t: m.time, v: valueFor(m, id) })).filter(x => x.v != null);
  for (const a of S.icp) {
    const r = icpReading(a, id, true), m = a.measurementId != null ? S.measurements.find(x => x.id === a.measurementId) : null;
    if (r && !(m && valueFor(m, id) != null)) p.push({ t: a.date, v: r.v });
  }
  p.sort((x, y) => x.t - y.t);
  const end = historyEnd(), since = end - 180 * DAY;
  return p.filter(x => x.t <= end).filter((x, i, all) => x.t >= since || i >= all.length - 5);
}
function sparkline(id) {
  const p = sparkPoints(id);
  if (p.length < 2) return '<svg></svg>';
  const w = S.parameters[id];
  let lo = Math.min(...p.map(x => x.v)), hi = Math.max(...p.map(x => x.v));
  if (w.min != null) lo = Math.min(lo, w.min); if (w.max != null) hi = Math.max(hi, w.max);
  const pad = (hi - lo) * .1 || 1; lo -= pad; hi += pad;
  const t0 = p[0].t, t1 = p[p.length - 1].t || t0 + 1;
  const X = t => ((t - t0) / (t1 - t0 || 1)) * 100, Y = v => 34 - ((v - lo) / (hi - lo)) * 34;
  const band = w.min != null && w.max != null ? `<rect x="0" width="100" y="${Y(w.max)}" height="${Y(w.min) - Y(w.max)}" fill="var(--band)"/>` : '';
  return `<svg viewBox="0 0 100 34" preserveAspectRatio="none" aria-hidden="true">${band}<polyline points="${p.map(x => `${X(x.t).toFixed(2)},${Y(x.v).toFixed(2)}`).join(' ')}" fill="none" stroke="var(--accent)" stroke-width="1.6" vector-effect="non-scaling-stroke"/></svg>`;
}

// ---------- Trend ----------
// ---------- ICP values in the trend ----------
/** Element of the ICP analysis per parameter (key as in /api/icp/elements). */
const ICP_FIXED = { calcium: 'ca', magnesium: 'mg', potassium: 'k', nitrate: 'no3', phosphate: 'po4' };
/** Fixed values plus the additional values linked to an ICP element (`icp` in /api/additional-parameters). */
const icpElementOf = id => ICP_FIXED[id] || S.additionalCatalog.find(z => z.key === id)?.icp;
/** Core ICP values of the measurement list (decision 2026-11-24): shown for ICP measurements even when switched off, besides
 *  the switched-on values – consumed or dosed major elements (Ca, Mg, K, Sr, B), iodine, nutrients (NO₃, orthophosphate PO₄,
 *  total phosphate ΣPO₄), trace elements often lacking and dosed (Fe, Mn, Zn) and the most frequent pollutants (Cu, Al).
 *  All others only in the analysis itself. */
const ICP_CORE = ['calcium', 'magnesium', 'potassium', 'sr', 'boron', 'iodine', 'nitrate', 'phosphate', 'po4ges', 'fe', 'mn', 'zn', 'cu', 'al'];
/** Value measured only by a lab (block „ICP values (lab)“ in the test parameters). */
const isLabOnly = id => !!S.additionalCatalog.find(z => z.key === id)?.labOnly;
/** Silicate from silicon, if the lab reports only Si: M(SiO₄)/M(Si) = 96.08/28.09 = 3.42 (derived). */
const SIO4_PER_SI = 96.08 / 28.09;
/** ICP points for a parameter: values taken directly from the analyses (µg/l → mg/l), plus ICP measurements without a matching analysis. */
/** Value of a parameter in an ICP analysis, in the parameter's unit (µg/l of the analysis → mg/l; lab-only trace values stay µg/l). */
function icpValueOf(a, id) { return icpReading(a, id)?.v ?? null; }
/** Value of a parameter in an ICP analysis with the range that rates it (`idealMin`/`idealMax`, delivered by the server according
 *  to the setting icpRangeSource; `source` "lab" or "app"), both in the parameter's unit. */
function icpReading(a, id, notDetectable = false) {
  const el = icpElementOf(id), unit = valueInfo(id)?.unit;
  if (!el || !a?.values) return null;
  const read = (key, f = 1) => {
    const x = a.values.find(w => w.element === key);
    // `notDetectable`: a value the lab did not detect counts as 0 (overview tile, like the rating in the analysis)
    const nd = notDetectable && x?.status === 'notDetectable';
    if (!x || !nd && (x.status !== 'measured' || x.value == null)) return null;
    f *= S.icpElements.find(e => e.key === key)?.unit === 'µg/l' && unit !== 'µg/l' ? 0.001 : 1;
    return { v: nd ? 0 : x.value * f, min: x.idealMin != null ? x.idealMin * f : null, max: x.idealMax != null ? x.idealMax * f : null, source: x.idealSource };
  };
  // No ICP value counts as the home tests' silicate or phosphate: the labs' "silicate" is Si × 2.14 (as SiO₂, the app uses SiO₄)
  // and total phosphate includes organic phosphate. Both appear in the history as a series of their own (LAB_SERIES).
  // Phosphate only from orthophosphate.
  return id === 'sio4' ? null : read(el);
}
/** Lab values shown beside the home tests as a series of their own (hollow diamonds), because they are not the same quantity:
 *  phosphate ← total phosphate (P × 3.066, with organic phosphate); silicate ← silicon as SiO₄ (Si × 3.42, all silicon; derived).
 *  Rated by the lab's range of that element (converted the same way), not part of the trend line. */
const LAB_SERIES = {
  phosphate: { el: 'po4ges', f: 1, store: 'po4gesInHistory', text: 'totalPhosphate' },
  sio4: { el: 'si', f: SIO4_PER_SI, store: 'siInHistory', text: 'silicon' },
};
/** ICP analysis linked to a measurement. */
const icpOf = m => m ? S.icp.find(a => a.measurementId === m.id) : null;
/** Range that rates value `v` of a parameter (status, gauge zone, bar band): for a value from the ICP analysis `a` the lab's ideal
 *  range, if the setting icpRangeSource is "lab" (the server then marks it idealSource "lab"); otherwise the target range from
 *  the test parameters. A value counts as from the analysis if it matches the analysis value (± 0.5 %, like the linking on import). */
function rangeFor(id, a, v, notDetectable = false) {
  const r = v != null ? icpReading(a, id, notDetectable) : null;
  if (r?.source === 'lab' && Math.abs(r.v - v) <= Math.abs(v) * 0.005 + 1e-9) return { min: r.min, max: r.max };
  return valueInfo(id);
}
/** Value of a measurement, for an ICP measurement (copy of the lab values) also from its analysis (list and overview only;
 *  the form keeps the stored values). An own measurement linked by hand shows only its home test values. */
function valueWithICP(m, id) {
  const v = m ? valueFor(m, id) : null;
  return v != null || !m || m.source !== 'icp' ? v : icpValueOf(icpOf(m), id);
}
/** Value of an overview tile: the newer of the latest own measurement (`latestPerValue`) and the newest ICP analysis with this
 *  value; a value the lab did not detect counts as 0 and is shown as "n. d." (`notDetectable`). */
function overviewReading(id) {
  const own = S.overview.latestPerValue[id];
  const a = S.icp.filter(x => icpReading(x, id, true)).reduce((p, x) => !p || x.date > p.date ? x : p, null);
  // The analysis linked to the own measurement is the same sample (its date may lie up to a day later)
  if (!a || own && (own.time >= a.date || icpOf(S.measurements.find(m => m.time === own.time)) === a)) return own;
  const x = icpReading(a, id, true), notDetectable = a.values.find(w => w.element === icpElementOf(id))?.status === 'notDetectable';
  return { value: x.v, time: a.date, icp: a, notDetectable };
}
/** ICP points for a parameter: values taken directly from the analyses (µg/l → mg/l), plus ICP measurements without a matching analysis. */
function icpPoints(id) {
  const points = [], covered = new Set();
  for (const a of S.icp) {
    const v = icpValueOf(a, id);
    if (v == null) continue;
    points.push({ t: a.date, v, icp: a });
    if (a.measurementId != null) covered.add(a.measurementId);
  }
  for (const m of S.measurements) {
    if (m.source !== 'icp' || covered.has(m.id)) continue;
    const v = valueFor(m, id); if (v == null) continue;
    points.push({ t: m.time, v, m, icp: S.icp.find(a => a.measurementId === m.id) || { lab: 'ICP', id: null } });
  }
  return points;
}

/** Choice of the value in the history and the ICP history: buttons that wrap (no sideways scrolling), on the phone a select
 *  box instead (CSS .value-select), so the row does not take the screen. `items`: {href, name, current}. */
/** Values as buttons, on the phone as a select box. `placeholder`: first, unselectable entry when no value is current (a list to choose from). */
function valuePickerHtml(items, label, placeholder) {
  return `<nav class="valuepicker" aria-label="${esc(label)}">${items.map(x => `<a href="${x.href}" aria-current="${!!x.current}">${esc(x.name)}</a>`).join('')}</nav>
    <div class="field value-select"><select aria-label="${esc(label)}">${placeholder ? `<option value="" disabled selected>${esc(placeholder)}</option>` : ''}${items.map(x => `<option value="${x.href}" ${x.current ? 'selected' : ''}>${esc(x.name)}</option>`).join('')}</select></div>`;
}
document.addEventListener('change', ev => { if (ev.target.matches?.('.value-select select')) location.hash = ev.target.value; });

function historyView(main, id = 'calcium') {
  if (String(id).includes('+')) return historyPairView(main, String(id).split('+'));   // two values (since 2026-12-11)
  const values = historyValues();
  if (!values.includes(id)) id = values[0] || 'calcium';
  const w = S.parameters[id];
  const period = loadLocal('period') || '365';
  const icpAll = icpPoints(id);
  let icpOn = loadLocal('icpInHistory') !== false;
  // Connect the ICP points with a line: the same setting as in the ICP history per element (reefvista.icpLine), default off
  let icpLine = !!loadLocal('icpLine');
  // Phosphate and silicate: a lab value as a series of its own (LAB_SERIES), for comparison with the home tests
  const series = LAB_SERIES[id];
  const totalAll = series ? S.icp.flatMap(a => {
    const x = a.values.find(w => w.element === series.el), f = series.f, conv = v => v == null ? null : v * f;
    return x?.status === 'measured' && x.value != null ? [{ t: a.date, v: x.value * f, icp: a, total: series.text, r: { min: conv(x.idealMin), max: conv(x.idealMax) } }] : [];
  }) : [];
  // Remembered per device (localStorage reefvista.po4gesInHistory / reefvista.siInHistory), default on
  let totalOn = series ? loadLocal(series.store) !== false : false;
  let trendOn = loadLocal('historyTrend') === true;   // Trend line remembered per device (localStorage reefvista.historyTrend), default off
  main.innerHTML = `
    <div class="head"><div><h1>${esc(w.name)} ${helpLink('history')}</h1><p class="subtitle">${w.min != null && w.max != null ? T('history.targetRangeFromTo', { from: withUnit(w.min, w.decimals, ''), to: withUnit(w.max, w.decimals, w.unit) }) : w.max != null ? T('history.targetAtMost', { value: withUnit(w.max, w.decimals, w.unit) }) : w.min != null ? T('history.targetAtLeast', { value: withUnit(w.min, w.decimals, w.unit) }) : T('history.noTargetRange')}</p></div>
    <div class="history-options"><div class="chips">${chipToggle('history-trend', 'trend', T('common.trendLine'), T('history.trendShort'), { checked: trendOn })}${icpAll.length ? chipToggle('icp-on', 'diamond', T('common.icpAnalyses'), 'ICP', { filled: true, checked: icpOn, count: icpAll.length }) : ''}${icpAll.length > 1 ? chipToggle('icp-line', 'graph', T('history.icpGraph'), T('history.icpGraphShort'), { checked: icpLine, disabled: !icpOn }) : ''}${totalAll.length ? chipToggle('total-on', 'diamond', T('history.' + series.text), T('history.' + series.text + 'Chip'), { checked: totalOn, count: totalAll.length }) : ''}</div>
    ${seg('period', [['90', T('history.threeMonths')], ['180', T('history.sixMonths')], ['365', T('history.oneYear')], ['0', T('history.allPeriod')]], period)}</div></div>
    ${historyPickerHtml(values, id, null)}
    <div class="card"><div class="chart" id="chart"></div>${totalAll.length ? `<p class="muted small" id="total-hint">${T('history.' + series.text + 'Hint')}</p>` : ''}</div>
    <div class="card"><h2>${T('history.measuredValues')}</h2><div id="valuelist"></div></div>`;
  const render = () => {
    const days = Number(loadLocal('period') || '365');
    // up to the end of the time axis: now, or the day a dissolved tank was dissolved (since 2026-12-11)
    const end = historyEnd(), seit = days ? end - days * DAY : 0, inRange = t => t >= seit && t <= end;
    // Own measurements; measurements from ICP analyses are added only via the switch (marked)
    const custom = S.measurements.filter(m => inRange(m.time) && m.source !== 'icp').map(m => ({ t: m.time, v: valueFor(m, id), m })).filter(x => x.v != null);
    const p = custom.concat(icpOn ? icpAll.filter(x => inRange(x.t)) : []).sort((a, b) => a.t - b.t)
      .map(x => ({ ...x, r: rangeFor(id, x.icp?.values ? x.icp : icpOf(x.m), x.v) }))
      .concat(totalOn ? totalAll.filter(x => inRange(x.t)) : []).sort((a, b) => a.t - b.t);
    if ($('#total-hint')) $('#total-hint').hidden = !totalOn;
    chart($('#chart'), p, w, seit || null, { trend: trendOn, icpLine, until: end });
    const icpText = a => `<span class="icp-badge ${labClass(a.lab)}" title="${esc(a.lab)}${a.number ? ' · ' + T('common.analysisNumber', { number: esc(a.number) }) : ''}">ICP · ${esc(a.lab)}</span>`;
    const dt = x => (x.icp ? (x.icp.id ? `<a href="#icp/${encodeURIComponent(x.icp.id)}">${date(x.t)}</a> ${icpText(x.icp)}` : `${date(x.t)} ${icpText(x.icp)}`) : dateTime(x.t))
      + (x.total ? ` <span class="muted small">${T('history.' + x.total + 'Short')}</span>` : '');
    $('#valuelist').innerHTML = p.length ? `<dl class="list">${p.slice().reverse().map(x => `<dt>${dt(x)}</dt><dd class="${offClass(x.v, x.r || valueInfo(id)).trim()}">${withUnit(x.v, w.decimals, w.unit)}${id === 'salinity' && x.m && x.m.salinity == null ? ` <span class="muted small">${T('history.fromDensity')}</span>` : ''}</dd>`).join('')}</dl>` : `<p class="muted">${T('history.noValuesInPeriod')}</p>`;
  };
  $('#icp-on')?.addEventListener('change', ev => { icpOn = ev.target.checked; save('icpInHistory', icpOn); if ($('#icp-line')) $('#icp-line').disabled = !icpOn; render(); });
  $('#icp-line')?.addEventListener('change', ev => { icpLine = ev.target.checked; save('icpLine', icpLine); render(); });
  $('#total-on')?.addEventListener('change', ev => { totalOn = ev.target.checked; save(series.store, totalOn); render(); });
  $('#history-trend').addEventListener('change', ev => { trendOn = ev.target.checked; save('historyTrend', trendOn); render(); });
  $('#period').addEventListener('click', ev => {
    const b = ev.target.closest('button'); if (!b) return;
    save('period', b.dataset.v);
    $$('#period button').forEach(x => x.setAttribute('aria-pressed', x === b));
    render();
  });
  render();
  fitChips();
}

// ---------- History of two values (since 2026-12-11) ----------
/** Fixed pairs of the history (one value per axis, so each keeps a scale of its own); any two values through the free choice. */
const HISTORY_PAIRS = [['calcium', 'magnesium'], ['kh', 'calcium'], ['nitrate', 'phosphate'], ['salinity', 'temperature'], ['kh', 'ph']];
const historyValues = () => MAIN_VALUES.concat(['density'], additionalActive()).filter(isEnabled);
const pairName = (a, b) => `${S.parameters[a]?.name ?? a} · ${S.parameters[b]?.name ?? b}`;
/** Row „Compare two values“: the fixed pairs whose values are switched on, the free choice, and in the pair view the single value. */
function pairPickerHtml(values, current, single) {
  if (values.length < 2) return '';
  const pairs = HISTORY_PAIRS.filter(([a, b]) => values.includes(a) && values.includes(b));
  const fixed = current && pairs.some(([a, b]) => a === current[0] && b === current[1]);
  const freeHref = current ? current.join('+') : `${single}+${values.find(v => v !== single)}`;
  return `<nav class="valuepicker pairpicker" aria-label="${esc(T('history.compareTwo'))}"><span class="pairpicker-label">${T('history.compareTwo')}</span>
    ${current ? `<a href="#history/${current[0]}">${T('history.singleValue')}</a>` : ''}
    ${pairs.map(([a, b]) => `<a href="#history/${a}+${b}" aria-current="${!!current && a === current[0] && b === current[1]}">${esc(pairName(a, b))}</a>`).join('')}
    <a href="#history/${freeHref}" aria-current="${!!current && !fixed}">${T('history.freeChoice')}</a></nav>`;
}

/** Choice of the history (since 2026-12-11): from 600 px the value buttons (single view) and the row of pairs; on the phone one select
 *  box with both, „Single value“ and „Compare two values“ (the pairs and the free choice). */
function historyPickerHtml(values, single, pair) {
  const pairs = HISTORY_PAIRS.filter(([a, b]) => values.includes(a) && values.includes(b));
  const fixed = pair && pairs.some(([a, b]) => a === pair[0] && b === pair[1]);
  const freeHref = pair ? pair.join('+') : `${single}+${values.find(v => v !== single)}`;
  const option = (href, name, selected) => `<option value="${href}" ${selected ? 'selected' : ''}>${esc(name)}</option>`;
  return `<div class="history-picker">
    ${pair ? '' : `<nav class="valuepicker" aria-label="${esc(T('history.chooseValue'))}">${values.map(x => `<a href="#history/${x}" aria-current="${x === single}">${esc(S.parameters[x].name)}</a>`).join('')}</nav>`}
    ${pairPickerHtml(values, pair, single)}
    <div class="field value-select"><select aria-label="${esc(T('history.chooseValue'))}">
      <optgroup label="${esc(T('history.singleValue'))}">${values.map(x => option(`#history/${x}`, S.parameters[x].name, !pair && x === single)).join('')}</optgroup>
      ${values.length < 2 ? '' : `<optgroup label="${esc(T('history.compareTwo').replace(/:$/, ''))}">${pairs.map(([a, b]) => option(`#history/${a}+${b}`, pairName(a, b), fixed && a === pair[0] && b === pair[1])).join('')}
        ${option(`#history/${freeHref}`, T('history.freeChoice'), pair && !fixed)}</optgroup>`}</select></div></div>`;
}

function historyPairView(main, pair) {
  const values = historyValues();
  if (values.length < 2) return historyView(main, values[0]);   // a pair needs two switched-on values
  let [a, b] = pair;
  if (!values.includes(a)) a = values[0];
  if (!values.includes(b) || b === a) b = values.find(v => v !== a);
  const wa = S.parameters[a], wb = S.parameters[b];
  const period = loadLocal('period') || '365';
  // Axes of their own, or both as position in their target range (0 % lower, 100 % upper limit); remembered per device
  let mode = loadLocal('historyPairMode') === 'range' ? 'range' : 'axes';
  // target bands in the axes view, can be switched off (per device, default on)
  let bands = loadLocal('historyPairBands') !== false;
  const ranges = [wa, wb].every(w => w.min != null && w.max != null && w.max > w.min);
  const options = x => values.map(v => `<option value="${v}" ${v === x ? 'selected' : ''}>${esc(S.parameters[v].name)}</option>`).join('');
  main.innerHTML = `
    <div class="head"><div><h1>${esc(pairName(a, b))} ${helpLink('history')}</h1><p class="subtitle" id="pair-sub"></p></div>
    <div class="history-options"><div class="chips">${chipToggle('pair-bands', 'band', T('history.targetBands'), T('history.targetBandsShort'), { checked: bands, disabled: mode === 'range' && ranges })}</div>
    ${ranges ? seg('pair-mode', [['axes', T('history.axes')], ['range', T('history.inTargetRange'), T('history.inTargetRangeShort')]], mode) : ''}
    ${seg('period', [['90', T('history.threeMonths')], ['180', T('history.sixMonths')], ['365', T('history.oneYear')], ['0', T('history.allPeriod')]], period)}</div></div>
    ${historyPickerHtml(values, a, [a, b])}
    <div class="fields pair-fields"><div class="field"><label for="pair-a">${T('history.leftValue')}</label><select id="pair-a">${options(a)}</select></div>
      <div class="field"><label for="pair-b">${T('history.rightValue')}</label><select id="pair-b">${options(b)}</select></div></div>
    <div class="card"><div class="chart" id="chart"></div></div>
    <div class="card"><h2>${T('history.measuredValues')}</h2><div id="valuelist"></div></div>`;
  const render = () => {
    const days = Number(loadLocal('period') || '365');
    const end = historyEnd(), seit = days ? end - days * DAY : 0;
    const rows = S.measurements.filter(m => m.time >= seit && m.time <= end && m.source !== 'icp' && (valueFor(m, a) != null || valueFor(m, b) != null));
    const series = [a, b].map((id, i) => ({ id, w: S.parameters[id], i, p: rows.map(m => ({ t: m.time, v: valueFor(m, id) })).filter(x => x.v != null).sort((x, y) => x.t - y.t) }));
    $('#pair-sub').textContent = mode === 'range' && ranges ? T('history.inTargetRangeHint') : T('history.axesHint');
    pairChart($('#chart'), series, seit || null, end, mode === 'range' && ranges, bands);
    const cell = (s, m) => { const v = valueFor(m, s.id); return v == null ? '<td class="muted">–</td>' : `<td class="${offClass(v, valueInfo(s.id)).trim()}">${withUnit(v, s.w.decimals, s.w.unit)}</td>`; };
    $('#valuelist').innerHTML = rows.length ? `<table class="pair-table"><thead><tr><th>${T('settings.dataDate')}</th>${series.map(s => `<th><span class="pair-key s${s.i}"></span>${esc(s.w.name)}</th>`).join('')}</tr></thead>
      <tbody>${rows.slice().sort((x, y) => y.time - x.time).map(m => `<tr><td>${dateTime(m.time)}</td>${series.map(s => cell(s, m)).join('')}</tr>`).join('')}</tbody></table>` : `<p class="muted">${T('history.noValuesInPeriod')}</p>`;
  };
  $('#pair-mode')?.addEventListener('click', ev => {
    const x = ev.target.closest('button'); if (!x) return;
    mode = x.dataset.v; save('historyPairMode', mode); $('#pair-bands').disabled = mode === 'range';
    $$('#pair-mode button').forEach(y => y.setAttribute('aria-pressed', y === x));
    render();
  });
  $('#period').addEventListener('click', ev => {
    const x = ev.target.closest('button'); if (!x) return;
    save('period', x.dataset.v);
    $$('#period button').forEach(y => y.setAttribute('aria-pressed', y === x));
    render();
  });
  // choosing on one side the value of the other side swaps the two
  $('#pair-bands').addEventListener('change', ev => { bands = ev.target.checked; save('historyPairBands', bands); render(); });
  main.addEventListener('change', ev => {
    const v = ev.target.value;
    if (ev.target.id === 'pair-a') location.hash = `#history/${v}+${v === b ? a : b}`;
    if (ev.target.id === 'pair-b') location.hash = `#history/${v === a ? b : a}+${v}`;
  });
  render();
}

/** Chart of two values: with `ranged` both as position in their target range (0–100 % = the band, one scale), otherwise each on
 *  an axis of its own (left, right) with its target range as a band in its color. The right series is dashed with square points. */
function pairChart(target, series, seit, until, ranged, showBands = true) {
  const all = series.flatMap(s => s.p);
  if (!all.length) { target.innerHTML = `<p class="muted">${T('history.noValuesInPeriod')}</p>`; return; }
  const W = 720, H = 300, L = 56, R = 56, O = 12, U = 28;
  const t0 = seit ?? Math.min(...all.map(x => x.t)), t1 = Math.max(...all.map(x => x.t), until);
  const X = t => L + ((t - t0) / (t1 - t0 || 1)) * (W - L - R);
  const pos = (s, v) => ranged ? (v - s.w.min) / (s.w.max - s.w.min) * 100 : v;
  const span = vs => { let lo = Math.min(...vs), hi = Math.max(...vs); const pad = (hi - lo) * .08 || Math.abs(hi) * .02 || 1; return { lo: lo - pad, hi: hi + pad }; };
  const shared = ranged ? span(series.flatMap(s => s.p.map(x => pos(s, x.v))).concat([0, 100])) : null;
  // the axes always include the target range, so switching the bands off does not change them
  const sc = series.map(s => shared || span(s.p.map(x => x.v).concat([s.w.min, s.w.max].filter(v => v != null))));
  const Y = (i, v) => O + (1 - (v - sc[i].lo) / (sc[i].hi - sc[i].lo)) * (H - O - U);
  const xt = []; const d = new Date(t0 * 1000); d.setDate(1); d.setHours(0, 0, 0, 0); d.setMonth(d.getMonth() + 1);
  const months = (t1 - t0) / (30 * DAY), every = months > 24 ? 6 : months > 12 ? 3 : months > 6 ? 2 : 1;
  while (d.getTime() / 1000 <= t1) { if (d.getMonth() % every === 0) xt.push(d.getTime() / 1000); d.setMonth(d.getMonth() + 1); }
  const ticks = sc.map(s => niceSteps(s.lo, s.hi)), digits = t => Math.max(0, -Math.floor(Math.log10(t.step)));
  const bands = ranged ? `<rect class="band" x="${L}" width="${W - L - R}" y="${Y(0, 100)}" height="${Y(0, 0) - Y(0, 100)}"/>`
    : series.filter(s => showBands && s.w.min != null && s.w.max != null).map(s => `<rect class="pair-band s${s.i}" x="${L}" width="${W - L - R}" y="${Y(s.i, s.w.max)}" height="${Y(s.i, s.w.min) - Y(s.i, s.w.max)}"/>`
      + [s.w.min, s.w.max].map(v => `<line class="pair-bandline s${s.i}" x1="${L}" x2="${W - R}" y1="${Y(s.i, v)}" y2="${Y(s.i, v)}"/>`).join('')).join('');
  const axes = ranged ? ticks[0].values.map(v => `<text x="${L - 6}" y="${Y(0, v) + 4}" text-anchor="end">${fmt(v, 0)} %</text>`).join('')
    : ticks[0].values.map(v => `<text class="pair-axis s0" x="${L - 6}" y="${Y(0, v) + 4}" text-anchor="end">${fmt(v, digits(ticks[0]))}</text>`).join('')
      + ticks[1].values.map(v => `<text class="pair-axis s1" x="${W - R + 6}" y="${Y(1, v) + 4}">${fmt(v, digits(ticks[1]))}</text>`).join('');
  const mark = (s, x) => { const cx = X(x.t).toFixed(1), cy = Y(s.i, pos(s, x.v)).toFixed(1); return s.i ? `<rect class="pair-dot s1" x="${cx - 3.5}" y="${cy - 3.5}" width="7" height="7"/>` : `<circle class="pair-dot s0" r="3.5" cx="${cx}" cy="${cy}"/>`; };
  target.innerHTML = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(series.map(s => s.w.name).join(' · '))}">
    <g class="grid">${ticks[0].values.map(v => `<line x1="${L}" x2="${W - R}" y1="${Y(0, v)}" y2="${Y(0, v)}"/>`).join('')}</g>
    ${bands}<g class="axis">${axes}${xt.map(t => `<text x="${X(t)}" y="${H - 8}" text-anchor="middle">${new Date(t * 1000).toLocaleDateString(LOCALE, { month: 'short', year: '2-digit' })}</text>`).join('')}</g>
    ${series.map(s => `<polyline class="pair-line s${s.i}" points="${s.p.map(x => `${X(x.t).toFixed(1)},${Y(s.i, pos(s, x.v)).toFixed(1)}`).join(' ')}"/>${s.p.map(x => mark(s, x)).join('')}`).join('')}
    <line class="mark-line" id="brand" y1="${O}" y2="${H - U}" visibility="hidden"/>
  </svg><div class="tooltip" hidden></div><div class="legend pair-legend">${series.map(s => `<span><span class="pair-key s${s.i}"></span>${esc(s.w.name)}<span class="pair-legend-detail">${ranged ? '' : ` (${T(s.i ? 'history.rightAxis' : 'history.leftAxis')})`}${s.w.min != null && s.w.max != null ? ` · ${T('history.targetRangeFromTo', { from: withUnit(s.w.min, s.w.decimals, ''), to: withUnit(s.w.max, s.w.decimals, s.w.unit) })}` : ''}</span></span>`).join('')}</div>`;
  const svg = $('svg', target), tooltip = $('.tooltip', target), marker = $('#brand', target);
  const showTooltip = ev => {
    const r = svg.getBoundingClientRect(), x = (ev.clientX - r.left) / r.width * W;
    let best = all[0]; for (const q of all) if (Math.abs(X(q.t) - x) < Math.abs(X(best.t) - x)) best = q;
    marker.setAttribute('x1', X(best.t)); marker.setAttribute('x2', X(best.t)); marker.setAttribute('visibility', 'visible');
    // both values of that day (within 12 hours), the other one as „–“ when it was not measured then
    const at = s => s.p.find(q => Math.abs(q.t - best.t) < DAY / 2);
    tooltip.hidden = false;
    tooltip.textContent = `${date(best.t)}: ${series.map(s => `${s.w.name} ${at(s) ? withUnit(at(s).v, s.w.decimals, s.w.unit) : '–'}`).join(' · ')}`;
    tooltip.style.left = `${X(best.t) / W * r.width}px`; tooltip.style.top = `${O / H * r.height}px`;
  };
  svg.addEventListener('pointermove', showTooltip);
  svg.addEventListener('pointerdown', showTooltip);
  svg.addEventListener('pointerleave', () => { tooltip.hidden = true; marker.setAttribute('visibility', 'hidden'); });
}

function niceSteps(lo, hi, count = 5) {
  const raw = (hi - lo) / count, pot = Math.pow(10, Math.floor(Math.log10(raw)));
  const step = [1, 2, 2.5, 5, 10].map(f => f * pot).find(s => s >= raw) || raw;
  const r = []; for (let v = Math.ceil(lo / step) * step; v <= hi + 1e-9; v += step) r.push(+v.toFixed(10));
  return { values: r, step };
}

/** Linear regression (least squares) time → value for the trend line; slope per year (365.25 days) and per month
 *  (365.25/12 days, derived). null with fewer than 2 points or without a time span. Same calculation as
 *  `linearTrend` in the Mac app. */
function trendLine(p) {
  if (p.length < 2) return null;
  const n = p.length, mt = p.reduce((s, x) => s + x.t, 0) / n, mv = p.reduce((s, x) => s + x.v, 0) / n;
  let sxx = 0, sxy = 0;
  for (const x of p) { sxx += (x.t - mt) ** 2; sxy += (x.t - mt) * (x.v - mv); }
  if (!sxx) return null;
  const b = sxy / sxx;
  return { value: t => mv + b * (t - mt), perYear: b * 365.25 * DAY, perMonth: b * 365.25 / 12 * DAY, span: p.at(-1).t - p[0].t };
}

/** Trend as text: for points spanning fewer than 180 days per month (otherwise a short period would be extrapolated to a year),
 *  otherwise per year. */
function trendText(trend, decimals, unit) {
  const perMonth = trend.span < 180 * DAY, v = perMonth ? trend.perMonth : trend.perYear;
  const value = `${v > 0 ? '+' : ''}${withUnit(v, decimals, unit)}`;
  return perMonth ? T('history.trendMonth', { value }) : T('history.trendYear', { value });
}

/** Trend chart. `opt.icpLine`: connect ICP points with a line; `opt.trend`: trend line (regression over all points). */
function chart(target, p, w, seit, opt = {}) {
  if (!p.length) { target.innerHTML = `<p class="muted">${T('history.noValuesInPeriod')}</p>`; return; }
  const W = 720, H = 300, L = 52, R = 14, O = 12, U = 28;
  let lo = Math.min(...p.map(x => x.v)), hi = Math.max(...p.map(x => x.v));
  if (w.min != null) lo = Math.min(lo, w.min); if (w.max != null) hi = Math.max(hi, w.max);
  const pad = (hi - lo) * .08 || Math.abs(hi) * .02 || 1; lo -= pad; hi += pad;
  // total: lab value as a series of its own (LAB_SERIES: total phosphate, silicon as SiO₄; `total` = its text key), hollow diamonds,
  // not part of the trend line
  const custom = p.filter(x => !x.icp), icp = p.filter(x => x.icp && !x.total), total = p.filter(x => x.total);
  // Outside the range that rates the point (`x.r`, see rangeFor), default the band of the chart
  const off = x => offClass(x.v, x.r || w).trim();
  const tp = p.filter(x => !x.total), trend = opt.trend && tp.length ? trendLine(tp) : null;
  // Digits of the slope: ICP by magnitude (icpStellen), otherwise like the value
  const trendDecimals = trend ? (w.id?.startsWith('icp-') ? icpDecimals(Math.abs(trend.span < 180 * DAY ? trend.perMonth : trend.perYear)) : w.decimals ?? 1) : 0;
  const t0 = seit ?? p[0].t, t1 = Math.max(p[p.length - 1].t, opt.until ?? historyEnd());
  const X = t => L + ((t - t0) / (t1 - t0 || 1)) * (W - L - R), Y = v => O + (1 - (v - lo) / (hi - lo)) * (H - O - U);
  const yt = niceSteps(lo, hi);
  const yd = Math.max(0, -Math.floor(Math.log10(yt.step)));
  // Month marks
  const xt = []; const d = new Date(t0 * 1000); d.setDate(1); d.setHours(0, 0, 0, 0); d.setMonth(d.getMonth() + 1);
  const months = (t1 - t0) / (30 * DAY), every = months > 24 ? 6 : months > 12 ? 3 : months > 6 ? 2 : 1;
  while (d.getTime() / 1000 <= t1) { if (d.getMonth() % every === 0) xt.push(d.getTime() / 1000); d.setMonth(d.getMonth() + 1); }
  const band = w.min != null && w.max != null ? `<rect class="band" x="${L}" width="${W - L - R}" y="${Y(w.max)}" height="${Y(w.min) - Y(w.max)}"/>` : '';
  const bandLines = [w.min, w.max].filter(v => v != null).map(v => `<line class="bandline" x1="${L}" x2="${W - R}" y1="${Y(v)}" y2="${Y(v)}"/>`).join('');
  target.innerHTML = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="${T('history.nameHistory', { name: esc(w.name) })}">
    <g class="grid">${yt.values.map(v => `<line x1="${L}" x2="${W - R}" y1="${Y(v)}" y2="${Y(v)}"/>`).join('')}</g>
    ${band}${bandLines}
    <g class="axis">${yt.values.map(v => `<text x="${L - 6}" y="${Y(v) + 4}" text-anchor="end">${fmt(v, yd)}</text>`).join('')}
      ${xt.map(t => `<text x="${X(t)}" y="${H - 8}" text-anchor="middle">${new Date(t * 1000).toLocaleDateString(LOCALE, { month: 'short', year: '2-digit' })}</text>`).join('')}</g>
    <polyline class="line" points="${custom.map(x => `${X(x.t).toFixed(1)},${Y(x.v).toFixed(1)}`).join(' ')}"/>
    ${custom.map(x => `<circle r="${custom.length > 60 ? 2.5 : 3.5}" cx="${X(x.t).toFixed(1)}" cy="${Y(x.v).toFixed(1)}" class="${off(x)}"/>`).join('')}
    ${opt.icpLine && icp.length > 1 ? `<polyline class="icp-line" points="${icp.map(x => `${X(x.t).toFixed(1)},${Y(x.v).toFixed(1)}`).join(' ')}"/>` : ''}
    ${trend ? `<line class="trendline" x1="${X(tp[0].t).toFixed(1)}" y1="${Y(trend.value(tp[0].t)).toFixed(1)}" x2="${X(tp.at(-1).t).toFixed(1)}" y2="${Y(trend.value(tp.at(-1).t)).toFixed(1)}"/>` : ''}
    ${icp.map(x => { const cx = X(x.t), cy = Y(x.v), r = 7; return `<path class="icp-dot ${labClass(x.icp.lab)}" d="M${cx.toFixed(1)} ${(cy - r).toFixed(1)}l${r} ${r}l${-r} ${r}l${-r} ${-r}z"/>`; }).join('')}
    ${total.map(x => { const cx = X(x.t), cy = Y(x.v), r = 6; return `<path class="icp-dot total ${labClass(x.icp.lab)}" d="M${cx.toFixed(1)} ${(cy - r).toFixed(1)}l${r} ${r}l${-r} ${r}l${-r} ${-r}z"/>`; }).join('')}
    <line class="mark-line" id="brand" y1="${O}" y2="${H - U}" visibility="hidden"/>
  </svg><div class="tooltip" hidden></div>${icp.length || total.length || trend ? `<div class="legend">${custom.length && (icp.length || total.length) ? `<span><svg viewBox="0 0 12 12"><circle cx="6" cy="6" r="3.5" class="dot-own"/></svg>${T('history.ownMeasurement')}</span>` : ''}${[...new Map(icp.map(x => [x.icp.lab, x.icp])).values()].map(a => `<span><svg viewBox="0 0 12 12"><path class="icp-dot ${labClass(a.lab)}" d="M6 1l5 5l-5 5l-5-5z"/></svg>ICP ${esc(a.lab)}</span>`).join('')}${[...new Map(total.map(x => [x.icp.lab, x.icp])).values()].map(a => `<span><svg viewBox="0 0 12 12"><path class="icp-dot total ${labClass(a.lab)}" d="M6 1.5l4.5 4.5l-4.5 4.5l-4.5-4.5z"/></svg>${T('history.' + total[0].total + 'Legend', { lab: esc(a.lab) })}</span>`).join('')}${trend ? `<span class="trend-text"><svg viewBox="0 0 12 12"><line class="trendline" x1="0" y1="9" x2="12" y2="3"/></svg>${trendText(trend, trendDecimals, w.unit)}</span>` : ''}</div>` : ''}`;
  const svg = $('svg', target), tooltip = $('.tooltip', target), marker = $('#brand', target);
  const showTooltip = ev => {
    const r = svg.getBoundingClientRect(), x = (ev.clientX - r.left) / r.width * W;
    let best = p[0]; for (const q of p) if (Math.abs(X(q.t) - x) < Math.abs(X(best.t) - x)) best = q;
    marker.setAttribute('x1', X(best.t)); marker.setAttribute('x2', X(best.t)); marker.setAttribute('visibility', 'visible');
    tooltip.hidden = false; tooltip.textContent = `${date(best.t)}${best.icp ? ' · ICP ' + best.icp.lab : ''}${best.total ? ' · ' + T('history.' + best.total + 'Short') : ''}: ${withUnit(best.v, w.decimals, w.unit)}`;
    tooltip.classList.toggle('off', !!off(best)); tooltip.classList.toggle('near', off(best).includes('near'));
    tooltip.style.left = `${X(best.t) / W * r.width}px`; tooltip.style.top = `${Y(best.v) / H * r.height}px`;
  };
  svg.addEventListener('pointermove', showTooltip);
  svg.addEventListener('pointerdown', showTooltip);
  svg.addEventListener('pointerleave', () => { tooltip.hidden = true; marker.setAttribute('visibility', 'hidden'); });
}

// ---------- Measurements ----------
/** Rows of the measurement list drawn at a time (whole months). */
const MEAS_CHUNK = 60;
function measurementsView(main, arg, restoreY = 0) {
  // Notes shown or hidden (per device, since 2026-11-28); hidden: note-only entries disappear, the others without their note
  const notesOn = loadLocal('measurementNotes') !== false;
  const hasValues = m => FORM_VALUES.some(id => m[id] != null) || Object.keys(m.additional || {}).length > 0 || S.icp.some(a => a.measurementId === m.id);
  // Own measurements and the imported ICP analyses (since 2026-12-08: every analysis is a row of its own at its sampling date)
  const shown = [...(notesOn ? S.measurements : S.measurements.filter(hasValues)).map(m => ({ t: m.time, m })), ...S.icp.map(a => ({ t: a.date, a }))]
    .sort((x, y) => y.t - x.t);
  const groups = new Map();
  for (const x of shown) {
    const k = new Date(x.t * 1000).toLocaleDateString(LOCALE, { month: 'long', year: 'numeric' });
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(x);
  }
  const entries = [...groups], index = new Map(shown.map((x, i) => [x, i]));
  let next = 0;   // next month to draw
  // View per device: range bars (wrapping) or small gauges in one row that scrolls sideways
  const gauges = loadLocal('measurementView') === 'gauges', cell = gauges ? miniGauge : rangeBar;
  const badge = a => `<span class="icp-badge ${labClass(a.lab)}" title="${esc(a.lab)} · ${T('common.analysisNumber', { number: esc(a.number || '') })}">ICP · ${esc(a.lab)}</span>`;
  // An analysis: the switched-on values and the core ICP values (ICP_CORE), rated like in the analysis; leads to the analysis
  const analysisRow = a => {
    const ids = [...FORM_VALUES.filter(id => S.parameters[id] && ICP_FIXED[id]), ...S.additionalCatalog.map(z => z.key)]
      .filter(id => isEnabled(id) || ICP_CORE.includes(id));
    const chips = ids.map(id => [id, icpValueOf(a, id)]).filter(([, v]) => v != null).map(([id, v]) => cell(id, v, undefined, rangeFor(id, a, v))).join('');
    return `<a class="measrow icp-row ${labClass(a.lab)}" href="#icp/${encodeURIComponent(a.id)}"><div class="date"><span class="date-text">${date(a.date)}${badge(a)}</span> <span>${T('measurements.valueCount', { n: a.values.filter(w => w.status === 'measured').length })}</span></div>
      ${chips ? `<div class="${gauges ? 'mgauges' : 'bars'}">${chips}</div>` : ''}</a>`;
  };
  const row = (x, i) => x.a ? analysisRow(x.a) : measurementRow(x.m, i);
  const measurementRow = (m, i) => {
    // Same values as for a measurement entered by hand; for ICP measurements the switched-on values also from the analysis
    // Switched-off values too, if the measurement has them stored (history stays visible when a test is no longer done);
    // values from a linked ICP analysis for switched-on values and the core ICP values (ICP_CORE)
    const fromICP = id => isEnabled(id) || ICP_CORE.includes(id);
    const fixedValue = id => m[id] ?? (ICP_FIXED[id] && fromICP(id) ? valueWithICP(m, id) : null);
    const additional = S.additionalCatalog.map(z => z.key).map(k => [k, fromICP(k) ? valueWithICP(m, k) : m.additional?.[k]]).filter(([, v]) => v != null);
    const analysis = icpOf(m), rated = (id, v) => cell(id, v, undefined, rangeFor(id, analysis, v));
    const chips = FORM_VALUES.filter(id => S.parameters[id] && fixedValue(id) != null).map(id => rated(id, fixedValue(id))).join('')
      + additional.map(([k, v]) => rated(k, v)).join('');
    const sal = m.salinity == null && m.salinityCalculated != null ? cell('salinity', m.salinityCalculated, T('measurements.salinityApprox')) : '';
    // An own measurement linked to an analysis for the comparison carries the lab's badge and leads to its form
    const icp = S.icp.filter(a => a.measurementId === m.id);
    const target = `#measurement/${m.id}`;
    const marker = icp.map(badge).join('')
      // note without values (since 2026-11-27): own badge, „Dosierung“ for the automatic log of dosing changes
      + (!chips && !sal ? `<span class="icp-badge note-badge">${m.source === 'dosing' ? T('measurements.dosingNote') : m.source === 'salt' ? T('measurements.saltNote') : T('measurements.noteOnly')}</span>` : '');
    return `<a class="measrow" href="${target}"><div class="date"><span class="date-text">${date(m.time)}${marker}</span> <span>${new Date(m.time * 1000).toLocaleTimeString(NUMBER_LOCALE, { hour: HOUR, minute: '2-digit' })}</span></div>
      ${chips || sal ? `<div class="${gauges ? 'mgauges' : 'bars'}">${chips}${sal}</div>` : ''}${m.note && notesOn ? `<div class="note clamp short" id="mnote-${i}">${esc(m.note)}</div><button type="button" class="more-link note-more" data-note="mnote-${i}" aria-expanded="false" aria-controls="mnote-${i}" hidden>${T('overview.showMore')}</button>` : ''}</a>`;
  };
  main.innerHTML = `<div class="head"><div><h1>${T('common.measurements')} ${helpLink('measurements')}</h1><p class="subtitle">${T('measurements.countNewestFirst', { n: shown.length })}</p></div><div class="row" style="margin:0"><button type="button" class="button icon-only toggle" id="meas-notes" aria-pressed="${notesOn}" ${iconLabel(T('measurements.showNotes'))}>${icon('notes')}</button>${seg('meas-view', [['bars', T('measurements.bars')], ['gauges', T('measurements.gauges')]], gauges ? 'gauges' : 'bars')}<a class="button icon-only" href="#icp" ${iconLabel(`${T('common.icpAnalyses')} (${S.icp.length})`)}>${icon('icp')}</a><button type="button" class="button icon-only" id="meas-import" ${iconLabel(T('exchange.importFromFile'))}>${icon('import')}</button>${currentTank()?.dissolvedOn ? '' : `<a class="button primary icon-only" href="#measurement/new" ${iconLabel(T('measurementForm.newMeasurement'))}>${icon('plus')}</a>`}</div></div>
    <div id="meas-import-status"></div>
    <div id="meas-list">${entries.length ? '' : `<p class="muted">${T('measurements.noMeasurementsYet')}</p>`}</div><div id="meas-more" aria-hidden="true"></div>`;
  $('#meas-view').setAttribute('aria-label', T('measurements.measurementView'));
  // Drawn month by month as the list is scrolled (since 2026-12-06): hundreds of measurements are tens of thousands of elements, which
  // held up the page for a moment on every visit. About `MEAS_CHUNK` rows at a time, whole months; more when the end comes near.
  const list = $('#meas-list'), sentinel = $('#meas-more');
  const more = () => {
    let html = '', n = 0;
    while (next < entries.length && n < MEAS_CHUNK) { const [k, ms] = entries[next++]; html += `<div class="month">${esc(k)}</div><div class="measlist">${ms.map(x => row(x, index.get(x))).join('')}</div>`; n += ms.length; }
    list.insertAdjacentHTML('beforeend', html);
    // long notes shortened to 3 lines with „Show more“ like the Mac app (since 2026-12-01)
    list.querySelectorAll('.measrow .note-more:not([data-ready])').forEach(b => { b.dataset.ready = '1'; noteWithMore(document.getElementById(b.dataset.note), b); });
  };
  const near = () => sentinel.getBoundingClientRect().top < innerHeight + 1500;
  const fill = () => { while (next < entries.length && (near() || document.documentElement.scrollHeight < restoreY + innerHeight * 2)) more(); };
  fill();
  if (next < entries.length) {
    if (window.IntersectionObserver) {
      const io = new IntersectionObserver(() => { if (!sentinel.isConnected) { io.disconnect(); return; } while (next < entries.length && near()) more(); if (next >= entries.length) io.disconnect(); }, { rootMargin: '0px 0px 1500px 0px' });
      io.observe(sentinel);
    } else while (next < entries.length) more();
  }
  if (restoreY) window.scrollTo(0, restoreY);
  $('#meas-notes').addEventListener('click', () => { const y = window.scrollY; save('measurementNotes', !notesOn); measurementsView(main, arg, y); });
  $('#meas-import').addEventListener('click', () => chooseImportFile($('#meas-import-status')));
  $('#meas-view').addEventListener('click', ev => {
    const b = ev.target.closest('button'); if (!b) return;
    const y = window.scrollY; save('measurementView', b.dataset.v); measurementsView(main, arg, y);
  });
}

function localTime(t) {
  const d = new Date(t * 1000), z = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${z(d.getMonth() + 1)}-${z(d.getDate())}T${z(d.getHours())}:${z(d.getMinutes())}`;
}

/** Bar of the measurement form (decision 2026-11-27): scale, target range as band, the value as mark (bordeaux outside the target).
 *  Between name and field from 600 px width, below the row on the phone (CSS `.vrow.has-bar`). Empty without a scale. */
function formBar(id, v) {
  const w = valueInfo(id);
  if (!w || w.scaleMin == null || w.scaleMax == null || w.scaleMax <= w.scaleMin) return '';
  const a = scaleFraction(id, v), off = offClass(v, w);
  const z0 = scaleFraction(id, w.min ?? w.scaleMin) * 100, z1 = scaleFraction(id, w.max ?? w.scaleMax) * 100;
  const band = w.min != null || w.max != null ? `<rect class="vbar-band" x="${z0.toFixed(1)}" y="2" width="${Math.max(z1 - z0, .8).toFixed(1)}" height="8" rx="2"/>` : '';
  const mark = a == null ? '' : `<rect class="vbar-mark" x="${Math.min(98.5, Math.max(0, a * 100 - .75)).toFixed(1)}" y="0" width="1.5" height="12"/>`;
  return `<div class="vbar${off}" aria-hidden="true"><svg viewBox="0 0 100 12" preserveAspectRatio="none"><rect class="vbar-track" x="0" y="5" width="100" height="2" rx="1"/>${band}${mark}</svg></div>`;
}

function measurementForm(main, id) {
  const isNew = !id || id === 'new';
  const m = isNew ? { time: Date.now() / 1000 } : S.measurements.find(x => String(x.id) === id);
  if (!m) { main.innerHTML = `<h1>${T('measurementForm.measurement')}</h1><p class="muted">${T('common.notFound')}</p>`; return; }
  // One row per value, grouped like the Mac app's form (decision 2026-11-27): name with target range on the left, field and unit on the right
  const f = wid => {
    const w = S.parameters[wid], d = w.decimals;
    const z = w.min != null && w.max != null ? T('measurementForm.targetFromTo', { from: fmt(w.min, d), to: fmt(w.max, d) }) : w.max != null ? T('measurementForm.targetAtMost', { value: fmt(w.max, d) }) : w.min != null ? T('measurementForm.targetAtLeast', { value: fmt(w.min, d) }) : '';
    const v = wid === 'salinity' ? m.salinity : valueFor(m, wid), dot = wid === 'density' || wid === 'relativeDensity';
    return `<div class="vrow${formBar(wid, null) ? ' has-bar' : ''}"><label for="f-${wid}">${esc(w.name)}${z ? `<span class="info">${z}</span>` : ''}</label>
      ${formBar(wid, v)}<div class="input"><input id="f-${wid}" class="num" inputmode="decimal" autocomplete="off" data-dot-decimal="${dot ? 1 : 0}" value="${esc(inputText(v, d + 2))}"><span class="unit">${esc(w.unit || '')}</span></div></div>`;
  };
  const group = (heading, ids) => ids.length ? `${heading ? `<h2 class="vgroup-head">${heading}</h2>` : ''}<div class="card vgroup">${ids.map(f).join('')}</div>` : '';
  const analyses = isNew ? [] : S.icp.filter(a => a.measurementId === m.id);
  main.innerHTML = `<h1>${isNew ? T('measurementForm.newMeasurement') : T('measurementForm.editMeasurement')} ${helpLink('measurements')}</h1>
    ${analyses.map(a => `<p class="subtitle"><a href="#icp/${encodeURIComponent(a.id)}"><span class="icp-badge ${labClass(a.lab)}">ICP · ${esc(a.lab)}</span> ${T('icp.linkedWithAnalysis', { lab: esc(a.lab), date: date(a.date) })}</a></p>`).join('')}
    <form id="form" class="mform" autocomplete="off">
      <div class="card vgroup"><div class="vrow date-row"><label for="f-time">${T('measurementForm.dateTime')}</label><div class="input date"><input id="f-time" type="datetime-local" value="${localTime(m.time)}" required></div></div></div>
      <p class="muted small vgroup-foot">${T('measurementForm.leaveUnmeasuredEmpty')}</p>
      ${group('', ['calcium', 'magnesium', 'kh', 'potassium', 'nitrate', 'phosphate'].filter(isEnabled))}
      ${group(T('measurementForm.salinityTemperature'), ['temperature', 'density', 'salinity', 'relativeDensity', 'ph'].filter(isEnabled))}
      <p class="muted small vgroup-foot" id="salnotice"></p>
      ${group(T('measurementForm.otherValues'), additionalActive())}
      <h2 class="vgroup-head"><label for="f-note">${T('measurementForm.note')}</label></h2>
      <div class="card vgroup note"><textarea id="f-note">${esc(m.note || '')}</textarea></div>
      <div class="actions">${isNew ? '' : `<button type="button" class="button destructive left" id="delete">${T('common.delete')}</button>`}
        <a class="button" href="#measurements">${T('common.cancel')}</a><button class="button primary" type="submit">${T('common.save')}</button></div>
    </form>`;
  const salinityHint = () => {
    const d = readValue('f-density'), t = readValue('f-temperature');
    $('#salnotice').textContent = d != null ? T('measurementForm.densityToSalinity', { t: withUnit(t ?? celsiusToShown(25), 1, TEMPERATURE_UNIT) }) : '';
  };
  $('#form').addEventListener('input', salinityHint); salinityHint();
  // The note grows with its text (at least the usual height; also for a long note when the form opens)
  const note = $('#f-note'), noteHeight = () => { note.style.height = 'auto'; note.style.height = Math.max(80, note.scrollHeight + 2) + 'px'; };
  note.addEventListener('input', noteHeight); requestAnimationFrame(noteHeight);
  // The bar follows the typed value
  $('#form').addEventListener('input', ev => {
    const inp = ev.target.closest('.vrow input.num'), bar = inp?.closest('.vrow')?.querySelector('.vbar');
    if (bar) bar.outerHTML = formBar(inp.id.slice(2), readValue(inp.id));
  });
  $('#form').addEventListener('submit', async ev => {
    ev.preventDefault();
    const time = new Date($('#f-time').value).getTime() / 1000;
    if (!Number.isFinite(time)) { hint(T('measurementForm.dateMissing')); return; }
    const payload = { time, note: $('#f-note').value.trim() || null, source: m.source || 'app' };
    for (const wid of FORM_VALUES) {
      if (!$('#f-' + wid)) { payload[wid] = m[wid] ?? null; continue; }   // switched off: keep the stored value
      const raw = $('#f-' + wid).value.trim(), v = readValue('f-' + wid);
      if (raw && v == null) { hint(T('measurementForm.invalidNumber', { name: S.parameters[wid].name })); $('#f-' + wid).focus(); return; }
      payload[wid] = v;
    }
    // Additional values: keep existing ones (even inactive), take active ones from the form
    const additional = { ...(m.additional || {}) };
    for (const k of additionalActive()) {
      const raw = $('#f-' + k).value.trim(), v = readValue('f-' + k);
      if (raw && v == null) { hint(T('measurementForm.invalidNumber', { name: S.parameters[k].name })); $('#f-' + k).focus(); return; }
      if (v == null) delete additional[k]; else additional[k] = v;
    }
    payload.additional = Object.keys(additional).length ? additional : null;
    await once('measurement', async () => {
      try {
        await api(isNew ? 'measurements' : `measurements/${m.id}`, { method: isNew ? 'POST' : 'PUT', body: payload });
        await loadReadings(); hint(T('common.saved')); location.hash = '#measurements';
      } catch (e) { hint(e.message); }
    });
  });
  $('#delete')?.addEventListener('click', async () => {
    if (!confirm(T('measurementForm.deleteConfirm', { time: dateTime(m.time) }))) return;
    try { await api(`measurements/${m.id}`, { method: 'DELETE' }); await loadReadings(); hint(T('common.deleted')); location.hash = '#measurements'; }
    catch (e) { hint(e.message); }
  });
}

// ---------- Dosing ----------
function lastTwo(param) {
  const withValue = S.measurements.filter(m => m[param] != null);
  return withValue.length >= 2 ? [withValue[1], withValue[0]] : null;
}
/** Seawater density (EOS-80, kg/m³) and salt content per litre relative to 35 ‰ at 25 °C – like `Density.seawater`
 *  and `SaltCalculator.factor` in ReefCore; only for display and prefilling, the salt calculation runs on the server. */
function seawaterDensity(s, t = 25) {
  const w = 999.842594 + 6.793952e-2 * t - 9.095290e-3 * t ** 2 + 1.001685e-4 * t ** 3 - 1.120083e-6 * t ** 4 + 6.536332e-9 * t ** 5;
  const a = 8.24493e-1 - 4.0899e-3 * t + 7.6438e-5 * t ** 2 - 8.2467e-7 * t ** 3 + 5.3875e-9 * t ** 4;
  const b = -5.72466e-3 + 1.0227e-4 * t - 1.6546e-6 * t ** 2;
  return w + a * s + b * s ** 1.5 + 4.8314e-4 * s * s;
}
const saltFactor = s => seawaterDensity(s) * s / (seawaterDensity(35) * 35);
const DATA_SETS = () => [['manufacturer', T('salt.manufacturerData')], ['measured', T('salt.measuredData')]];
const SALT_FIELDS = ['calcium', 'magnesium', 'kh', 'gramsPerLiter'];
/** Values of a salt for the calculators, converted to 35 ‰: from the preferred data set (setting `saltDataSet`); each value
 *  it lacks comes from the other set (`borrowed`); without the preferred set the other one (`fallback`). Like
 *  `SaltProfile.resolved` and `SaltData.normalized` in ReefCore. */
function saltData(s, preferred = S.settings.saltDataSet || 'manufacturer') {
  if (!s) return null;
  const other = preferred === 'manufacturer' ? 'measured' : 'manufacturer';
  const norm = d => { if (!d || !((d.referenceSalinity ?? 35) > 0)) return null; const f = saltFactor(d.referenceSalinity ?? 35); return Object.fromEntries(SALT_FIELDS.map(k => [k, d[k] == null ? null : d[k] / f])); };
  const hasAny = d => d && SALT_FIELDS.some(k => d[k] != null);
  const a = hasAny(s[preferred]) ? norm(s[preferred]) : null, b = norm(s[other]);
  const main = a || b; if (!main) return null;
  const set = a ? preferred : other, r = { set, fallback: !a, data: s[set], borrowed: [], ...main };
  if (a && b) for (const k of SALT_FIELDS) if (r[k] == null && b[k] != null) { r[k] = b[k]; r.borrowed.push(k); }
  return r.gramsPerLiter > 0 ? r : null;
}
const saltFieldName = k => ({ calcium: 'Ca', magnesium: 'Mg', kh: 'KH', gramsPerLiter: T('salt.dosage') })[k];
/** One line about the data set used: values at 35 ‰, source and date, note when the other set had to be used. */
function saltDataInfo(r) {
  if (!r) return '';
  const d = r.data, ref = d.referenceSalinity ?? 35;
  // the main values larger in their own row (since 2026-12-04, like `SaltDataInfo` in the Mac app)
  const value = (name, v, d, unit, hint = '') => `<span${hint ? ` title="${esc(hint)}"` : ''}>${name ? `<span class="k">${name}</span> ` : ''}<b>${fmt(v, d)}</b>${v == null ? '' : ' ' + unit}</span>`;
  const head = `<b>${r.set === 'manufacturer' ? T('salt.manufacturerData') : T('salt.measuredData')}</b> · ${T('salt.at35')}
    <div class="salt-main">${value('Ca', r.calcium, 0, 'mg/l')}${value('Mg', r.magnesium, 0, 'mg/l')}${value('KH', r.kh, 1, '°dKH')}${value(T('common.salt'), r.gramsPerLiter, 1, 'g/l', T('salt.perLitreHint', { salinity: fmt(35, 0) }))}</div>`;
  const origin = [Math.abs(ref - 35) > 0.005 ? T('salt.statedAt', { s: fmt(ref, 1) }) : '', T('salt.sourceDate', { source: linkify(d.source || '–'), date: d.date ? isoDate(d.date) : T('salt.dateUnknown') })].filter(Boolean).join(' · ');
  const borrowed = r.borrowed?.length ? `<br>${T(r.set === 'manufacturer' ? 'salt.borrowedFromMeasured' : 'salt.borrowedFromManufacturer', { values: r.borrowed.map(saltFieldName).join(', ') })}` : '';
  return `${head}${origin}${d.remark ? ' · ' + esc(d.remark) : ''}${r.fallback ? `<br>${r.set === 'measured' ? T('salt.fallbackToMeasured') : T('salt.fallbackToManufacturer')}` : ''}${borrowed}`;
}
/** Value of the water-change salt at the target salinity, for the fresh water in the dosing calculator: one decimal (since 2026-12-11),
 *  as a test would show it – 10,787 °dKH is no value anyone measures. */
function saltValue(param) {
  const r = saltData(S.salts.find(x => x.id === S.settings.defaultSalt));
  const v = r ? r[param] * saltFactor(S.settings.targetSalinity) : null;
  return v != null && Number.isFinite(v) ? Math.round(v * 10) / 10 : null;
}
function dosingPrefill(D) {
  const p = D.parameter, st = S.overview.latestPerValue[p];
  D.actual = st?.value ?? null; D.target = targetMid(p);
  const zw = lastTwo(p);
  D.w1 = D.w2 = D.days = null;   // without two measurements no readings of another value or tank stay (code review 2026-12-24)
  if (zw) { D.w1 = zw[0][p]; D.w2 = zw[1][p]; D.days = Math.max(1, Math.round((zw[1].time - zw[0].time) / DAY * 10) / 10); }
  D.waterChangeLiters = S.settings.waterChangeLiters; D.waterChangeFresh = saltValue(p);
  return D;
}

/** Values raised along with combined products: first calcium or KH, then magnesium. */
const sideEffectsSorted = n => Object.entries(n || {}).sort(([a], [b]) => ['calcium', 'kh', 'magnesium'].indexOf(a) - ['calcium', 'kh', 'magnesium'].indexOf(b));

// Unit and manufacturer limit of an agent for one value: catalog systems have them per solution
const agentUnit = (mi, p) => mi.units?.[p] || mi.unit;
const agentLimit = (mi, p) => mi.limits ? mi.limits[p] ?? null : mi.maxPer100lPerDay;

/** Products of the dosing calculator and the ongoing dosing (since 2026-11-27): product → form → components (`/api/dosing-products`). */
const productById = id => S.products?.find(p => p.id === id);
const PARAM_ORDER = ['calcium', 'kh', 'magnesium'];
/** Product and form that contain the calculator agent `agentId` (e.g. a selection saved before products existed). */
function productOfAgent(agentId) {
  for (const p of S.products || []) for (const f of p.forms) if (Object.values(f.agents).includes(agentId) || f.id === agentId) return [p, f];
  return [];
}
/** Entries of the picker: one per product, with its forms (and „combined“) as small tags. */
const productItems = () => (S.products || []).map(p => ({ id: p.id, name: p.name, group: p.group, category: p.category, categoryRank: p.categoryRank ?? 0,
  // only the name (since 2026-12-11): no „Kombi“ and no forms in the list, the forms are chosen below the product
  favorite: (S.settings?.favoriteProducts || []).includes(p.id) }));
/** Salt of Balling Part B (since 2026-12-03): the select shows only the formula, the label the name of the chosen salt (and the tooltip),
 *  so it fits a field of the usual width. */
const SALT_B_FORMULA = { sodiumBicarbonate: 'NaHCO₃', sodiumCarbonate: 'Na₂CO₃' };
const saltBName = v => T('chemical.' + v).replace(/\s*\([^()]*\)$/, '');
function saltBField(id, current) {
  return `<div class="field"><label for="${id}">${T('settings.ballingBSalt')}: <span class="salt-name">${esc(saltBName(current))}</span></label><select id="${id}" title="${esc(T('chemical.' + current))}">${Object.entries(SALT_B_FORMULA).map(([v, f]) => `<option value="${v}" title="${esc(T('chemical.' + v))}" ${current === v ? 'selected' : ''}>${f}</option>`).join('')}</select></div>`;
}
/** After another salt was chosen: name in the label and the tooltip follow. */
/** Grams of Part B after its salt changed from `from` to `to` (since 2026-12-03): the same KH per ml. The equivalents of the server
 *  only give the ratio of the two salts, the grams are those in the field (they may be newer than the server's). */
const ballingBConverted = (eq, grams, from, to) => eq?.[from] > 0 && eq?.[to] > 0 && grams > 0 ? grams * eq[to] / eq[from] : null;
function saltBChanged(sel) {
  const n = sel.closest('.field')?.querySelector('.salt-name'); if (n) n.textContent = saltBName(sel.value);
  sel.title = T('chemical.' + sel.value);
}
/** Step of „Lösung ansetzen“ with ingredients (since 2026-12-03): the lead, then one line per container with the amounts in bold. */
const mixStepList = (x, n) => `<div><p><span class="num">${n}.</span> ${esc(x.lead || '')}</p><ul class="mix-step-items">${x.groups.map(g => `<li>${g.part ? `<span class="part">${esc(g.part)}:</span> ` : ''}${g.items.map(i => `${i.amount ? `<strong>${esc(i.amount)}</strong> ` : ''}${esc(i.name)}`).join(', ')}</li>`).join('')}</ul></div>`;
/** Own values of a form (Balling, chemical solution, scoop weight): fields with the grams, saved in the agent settings. */
function recipeFields(f) {
  const m = S.settings.agent;
  const saltB = saltBField('d-rc-ballingBSalt', m.ballingBSalt);
  // ratio of the magnesium mix in one field „2 : 1“ (since 2026-12-06, until then in Settings → Product): both parts stay together
  // whole numbers 0–99 (a mixing ratio needs no more)
  const ratioInput = (id, v) => `<div class="input"><input id="${id}" class="num" inputmode="numeric" autocomplete="off" maxlength="2" value="${esc(inputText(v, Number.isInteger(v) ? 0 : 2))}" aria-label="${esc(T('dosing.mgRatioHint'))}"></div>`;
  const mgRatio = label => `<div class="field mg-ratio" title="${esc(T('dosing.mgRatioHint'))}"><label for="d-rc-mgChloride">${label}</label>
    <div class="ratio">${ratioInput('d-rc-mgChloride', m.mgChloride)}<span aria-hidden="true">:</span>${ratioInput('d-rc-mgSulfate', m.mgSulfate)}</div></div>`;
  // own Balling: solutions A–D, or A–C as powder without NaCl-free salt (since 2026-12-03; the salt of Part B and the magnesium mix)
  if (f.id === 'ballingPowder') return saltB + mgRatio(T('dosing.mgRatioPowder'));
  // presets Original | Maximal (since 2026-12-03): fill the fields, the active one is pressed (none with own values)
  if (f.id === 'balling') return (f.presets?.length ? `<div class="field wide preset-pick"><label>${T('dosing.recipePreset')}</label><div class="seg" role="group" id="d-rc-preset">${f.presets.map(p => `<button type="button" data-v="${p.id}" aria-pressed="${p.id === f.preset}" title="${esc(p.hint)}">${esc(p.label)}</button>`).join('')}</div></div>` : '')
    + field('d-rc-ballingAGramsPerLiter', T('settings.ballingACaCl2'), m.ballingAGramsPerLiter, 'g/l', { decimals: 2 })
    + saltB
    + field('d-rc-ballingBGramsPerLiter', T('settings.ballingBSaltPerLitre'), m.ballingBGramsPerLiter, 'g/l', { decimals: 2 })
    + field('d-rc-ballingCGramsPerLiter', T('settings.ballingCPerLitre'), m.ballingCGramsPerLiter, 'g/l', { decimals: 1 })
    + mgRatio(T('dosing.mgRatioC'))
    + field('d-rc-ballingDGramsPerLiter', T('settings.ballingDPerLitre'), m.ballingDGramsPerLiter, 'g/l', { decimals: 1, info: esc(T('settings.ballingDZeroHint')) });
  // pure nitrate/phosphate chemical as an own solution (since 2026-12-02): grams per liter, default from the server
  if (f.additive && f.id.endsWith('@solution')) return field('d-rc-chemical', T('dosing.chemicalPerLitre', { name: f.additive.composition || f.additive.name }),
    f.mix?.parts?.[0]?.items?.[0]?.amount, 'g/l', { decimals: 2 });
  // dosed by measuring scoop (since 2026-12-06): weight of a level scoop per component, empty = the catalog's (if any); in one row with
  // the switch „Genau rechnen“ (exact grams to weigh instead of whole scoops, once a weight is known) and one note below for both
  const scoops = f.components.filter(c => c.unit === 'measuringScoop');
  if (!scoops.length) return '';   // e.g. an own additive: own recipe, but nothing dosed by scoop
  const several = f.components.length > 1;
  const input = c => `<div class="input"><input id="d-rc-scoop-${c.id}" class="num" inputmode="decimal" autocomplete="off" data-dot-decimal="0" value="${esc(inputText(c.scoopGrams, 2))}"><span class="unit">g</span></div>`;
  const weigh = scoops.some(c => c.scoopGrams > 0)
    ? `<label class="switch weigh"><input type="checkbox" id="d-rc-weighed" ${scoops.some(c => c.weighed) ? 'checked' : ''}> ${T('dosing.weighScoops')}</label>` : '';
  // a catalog weight measured by users (no manufacturer statement) is highlighted inside the note (rule of 2026-12-06)
  const byUsers = `<strong class="by-users">${esc(T('dosing.byUsers'))}</strong>`;
  const notes = [...new Set(scoops.map(c => c.scoopGramsDefault != null
    ? esc((several ? c.name + ': ' : '') + T(c.scoopGramsByUsers ? 'dosing.scoopWeightDefaultUsers' : 'dosing.scoopWeightDefault', { grams: inputText(c.scoopGramsDefault, 2), byUsers: '\u0000' })).replace('\u0000', byUsers)
    : esc(T('dosing.scoopWeightNone'))))];
  if (weigh) notes.push(esc(T('dosing.weighScoopsHint')));
  // the explanation opens from an ⓘ button after the switch (since 2026-12-06, the notes took much room on the phone), with the note
  // on own recipes; the button is orange while a weight in use was measured by users
  scoopInfoHtml = notes.map(n => `<p>${n}</p>`).join('') + `<p>${esc(T('dosing.ownRecipeHint'))}</p>`;
  const usersWeight = scoops.some(c => c.scoopGramsByUsers && c.scoopGrams === c.scoopGramsDefault);
  const info = `<button type="button" class="help-button${usersWeight ? ' by-users' : ''}" data-scoop-info aria-label="${esc(T('dosing.scoopInfo'))}" title="${esc(T('dosing.scoopInfo'))}">i</button>`;
  if (!several) return `<div class="field wide scoop-row"><label for="d-rc-scoop-${scoops[0].id}">${T('dosing.scoopWeight')}</label><div class="scoop-line">${input(scoops[0])}${weigh}${info}</div></div>`;
  // several components (e.g. Dupla, three scoops): on the phone the fields fold away behind a line with how many weights are entered
  // (since 2026-12-06, remembered per device); „Genau rechnen“ and ⓘ stay visible; from 600 px always open
  const open = !!loadLocal('scoopWeightsOpen'), filled = scoops.filter(c => c.scoopGrams > 0).length;
  return `<div class="field wide scoop-row several${open ? ' open' : ''}">
    <button type="button" class="scoop-toggle" aria-expanded="${open}">${esc(T('dosing.scoopWeightsSummary', { filled, count: scoops.length }))}</button>
    <div class="scoop-line scoop-fold">${scoops.map(c => `<div class="field scoop"><label for="d-rc-scoop-${c.id}">${esc(T('dosing.scoopWeightOf', { name: c.name }))}</label>${input(c)}</div>`).join('')}</div>
    <div class="scoop-line scoop-end">${weigh}${info}</div></div>`;
}
/** Explanation of the scoop weights shown by the ⓘ button (set by `recipeFields`, one scoop row per page). */
let scoopInfoHtml = '';

/** Name of a salt in the picker: the full stored name with the manufacturer, marked when it is an own salt. */
const saltLabel = x => x ? x.name + (x.isCustom ? ` (${T('salt.custom')})` : '') : '';
/** Ca · Mg · KH of a salt for the salt picker (data set chosen in the settings; hidden on the phone). */
const saltValues = x => (r => `<span>Ca ${r?.calcium != null ? fmt(r.calcium, 0) : '–'}</span><span>Mg ${r?.magnesium != null ? fmt(r.magnesium, 0) : '–'}</span><span>KH ${r?.kh != null ? fmt(r.kh, 1) : '–'}</span>`)(saltData(x, S.settings.saltDataSet));

/** Agent picker like the Mac menu (variant 2, decision 2026-11-21): a panel under the button lists the groups (pure
 *  chemicals, Balling solutions, one per manufacturer, AquaCalculator profiles); a tap on a group shows its products below
 *  it, a tap on a product picks it. Used by the dosing calculator and the ongoing dosing in the settings. */
let agentMenuClose = null, agentMenuAnchor = null;
function closeAgentMenu() { agentMenuClose?.(); }
function openAgentMenu(anchor, current, onPick, list = productItems(), { fullWidth = false } = {}) {
  if (agentMenuClose && agentMenuAnchor === anchor) { closeAgentMenu(); return; }   // second tap on the button closes it
  closeAgentMenu();
  agentMenuAnchor = anchor;
  // Grouping by manufacturer or by category (since 2026-11-28), remembered per device (localStorage reefvista.productGrouping)
  const canCategorize = list.some(x => x.category);
  let mode = canCategorize && loadLocal('productGrouping') === 'category' ? 'category' : 'manufacturer';
  const groupOf = x => mode === 'category' ? x.category : x.group;
  const sorted = () => mode === 'category' ? list.map((x, i) => [x, i]).sort((a, b) => (a[0].categoryRank - b[0].categoryRank) || (a[1] - b[1])).map(([x]) => x) : list;
  let groups, open;
  // Favourites (since 2026-12-11): own folder at the top, closed like the others (open only when the chosen product is a favourite);
  // the products stay in their groups as well
  // key of the folder: no control character, the HTML parser would replace it in data-group and the folder would no longer open
  const FAVORITES = '\u2605favorites', favorites = list.filter(x => x.favorite).sort((a, b) => a.name.localeCompare(b.name, LOCALE));
  const regroup = () => {
    groups = [...(favorites.length ? [FAVORITES] : []), ...new Set(sorted().map(groupOf))];
    open = favorites.some(x => x.id === current) ? FAVORITES : (c => c ? groupOf(c) : null)(list.find(x => x.id === current));
  };
  regroup();
  const flat = groups.every(g => g == null);   // entries without groups (salts): one list, no group headers
  const panel = document.createElement('div');
  panel.className = 'agent-menu';
  const itemHtml = x => `<button type="button" class="agent-item${x.id === current ? ' selected' : ''}" data-id="${esc(x.id)}" aria-current="${x.id === current}"><span class="agent-check" aria-hidden="true">${x.id === current ? '✓' : ''}</span><span class="agent-name">${esc(x.name)}${x.checkNotes?.length ? ` (${T('dosing.check')})` : ''}</span>${x.values ? `<span class="agent-values">${x.values}</span>` : ''}</button>`;
  // Search (since 2026-12-11): from 11 entries a field at the top; while it holds text, one list of the matches instead of the groups
  // (every word in the name or group, without case and accents). The head stays at the top while the list scrolls.
  const searchable = list.length > 10;
  let query = '';
  const fold = t => String(t ?? '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
  const matches = () => {
    const words = fold(query).split(/\s+/).filter(Boolean);
    return sorted().filter(x => { const t = fold(`${x.name} ${x.group ?? ''}`); return words.every(w => t.includes(w)); });
  };
  panel.innerHTML = `<div class="agent-head">${canCategorize ? '<div class="agent-mode"></div>' : ''}${searchable
    ? `<input type="search" class="agent-search" placeholder="${esc(T('dosing.searchProduct'))}" aria-label="${esc(T('dosing.searchProduct'))}" autocomplete="off" spellcheck="false">` : ''}</div><div class="agent-list"></div>`;
  const modeBox = panel.querySelector('.agent-mode'), listBox = panel.querySelector('.agent-list'), search = panel.querySelector('.agent-search');
  if (!modeBox && !search) panel.querySelector('.agent-head').remove();
  const render = () => {
    if (modeBox) modeBox.innerHTML = seg('agent-mode', [['manufacturer', T('dosing.byManufacturer')], ['category', T('dosing.byCategory')]], mode);
    if (query.trim()) {
      const found = matches();
      listBox.innerHTML = found.length ? found.map(itemHtml).join('') : `<p class="agent-none">${esc(T('dosing.searchNone'))}</p>`;
      return;
    }
    listBox.innerHTML = groups.map(g => {
      const items = g === FAVORITES ? favorites : sorted().filter(x => groupOf(x) === g);
      if (flat) return items.map(itemHtml).join('');
      return `<button type="button" class="agent-group" data-group="${esc(g)}" aria-expanded="${open === g}"><span>${esc(g === FAVORITES ? '★ ' + T('tests.favourites') : g)}</span><span class="agent-count">${items.length}</span><span class="agent-chevron" aria-hidden="true">${open === g ? '▴' : '▾'}</span></button>`
        + (open === g ? items.map(itemHtml).join('') : '');
    }).join('');
  };
  render();
  document.body.append(panel);
  const r = anchor.getBoundingClientRect();
  // As wide as the button (the salt picker spans the card), so long names fit on one line
  if (fullWidth) panel.style.width = `${Math.min(innerWidth - 16, Math.max(r.width, 460))}px`;
  panel.style.top = `${r.bottom + scrollY + 4}px`;
  panel.style.left = `${Math.max(scrollX + 8, Math.min(r.left + scrollX, scrollX + innerWidth - panel.offsetWidth - 8))}px`;
  // Height up to the bottom of the window, above the tab bar at the bottom on phones
  const bar = $('.tabs')?.getBoundingClientRect(), bottom = bar && bar.top > innerHeight / 2 ? bar.top : innerHeight;
  panel.style.maxHeight = `${Math.max(240, Math.min(560, bottom - r.bottom - 12))}px`;
  (panel.querySelector('.agent-item.selected') || panel.querySelector('.agent-group'))?.focus({ preventScroll: true });
  panel.querySelector('.agent-item.selected')?.scrollIntoView({ block: 'nearest' });
  // with a keyboard straight into the search; on touch devices only on a tap, so the keyboard does not cover the menu
  if (search && !matchMedia('(pointer: coarse)').matches) search.focus({ preventScroll: true });
  search?.addEventListener('input', () => { query = search.value; render(); panel.scrollTop = 0; });
  search?.addEventListener('keydown', ev => {
    if (ev.key === 'Enter') { const first = listBox.querySelector('.agent-item'); if (first) { ev.preventDefault(); first.click(); } }
  });
  panel.addEventListener('click', ev => {
    const g = ev.target.closest('.agent-group'), i = ev.target.closest('.agent-item');
    const m = ev.target.closest('#agent-mode button');
    if (m) { mode = m.dataset.v; save('productGrouping', mode); regroup(); render(); panel.querySelector('.agent-item.selected')?.scrollIntoView({ block: 'nearest' }); return; }
    if (g) {
      open = open === g.dataset.group ? null : g.dataset.group;
      render();
      const again = panel.querySelector(`.agent-group[data-group="${CSS.escape(g.dataset.group)}"]`);
      again?.focus({ preventScroll: true });
      if (open) { const items = panel.querySelectorAll('.agent-item'); items[items.length - 1]?.scrollIntoView({ block: 'nearest' }); again?.scrollIntoView({ block: 'nearest' }); }
    } else if (i) { closeAgentMenu(); anchor.focus(); onPick(i.dataset.id); }
  });
  const outside = ev => { if (!panel.contains(ev.target) && !anchor.contains(ev.target)) closeAgentMenu(); };
  // Escape empties the search first, then closes
  const key = ev => {
    if (ev.key !== 'Escape') return;
    if (query) { query = search.value = ''; render(); search.focus(); return; }
    closeAgentMenu(); anchor.focus();
  };
  document.addEventListener('pointerdown', outside, true);
  document.addEventListener('keydown', key);
  addEventListener('resize', closeAgentMenu);
  agentMenuClose = () => {
    panel.remove(); agentMenuClose = null; agentMenuAnchor = null;
    document.removeEventListener('pointerdown', outside, true); document.removeEventListener('keydown', key); removeEventListener('resize', closeAgentMenu);
  };
}

function dosingView(main) {
  const defaults = { agent: 'afrSolution', parameter: 'kh', kind: 'consumption', withWaterChange: false, withTarget: true, current: 0, previous: 0 };
  // inputs per tank (code review 41); the inputs saved before tanks had their own go to the first tank
  const dKey = 'dosing.' + TANK;
  let D = Object.assign(defaults, loadLocal(dKey) || (TANK === S.tanks?.[0]?.id ? loadLocal('dosing') : null) || {});
  // measured values again after a newer measurement (they were taken over once and never again); notes without values (once-dose,
  // dosing and salt notes) do not count, otherwise recording one would overwrite the inputs
  const newest = S.measurements.find(m => FORM_VALUES.some(id => m[id] != null) || Object.keys(m.additional || {}).length > 0)?.time ?? 0;
  if (D.actual === undefined || (D.prefilledAt ?? 0) < newest) { dosingPrefill(D); D.prefilledAt = newest; D.memo = {}; }
  // Last inputs per value (since 2026-12-02): switching product, form or value keeps them; measured values come only the first time
  // and with „Aus Messungen übernehmen“
  D.memo = D.memo || {};
  // The fresh-water values come from the water-change salt (since 2026-12-11): after another salt, target salinity or salt data set
  // they are taken from the new salt again, here and in the remembered inputs of every value
  const freshKey = [S.settings.defaultSalt, S.settings.targetSalinity, S.settings.saltDataSet].join('|');
  // inputs saved before 2026-12-11 have no key yet: they keep what was typed, only a later change of salt or salinity takes effect;
  // a salt without the value leaves the field as it is
  if (D.freshKey !== undefined && D.freshKey !== freshKey) {
    D.waterChangeFresh = saltValue(D.parameter) ?? D.waterChangeFresh;
    for (const [p, m] of Object.entries(D.memo)) if ('waterChangeFresh' in m) m.waterChangeFresh = saltValue(p) ?? m.waterChangeFresh;
  }
  D.freshKey = freshKey;
  const remember = () => { if (D.parameter) D.memo[D.parameter] = { ...D.memo[D.parameter], actual: D.actual, target: D.target, w1: D.w1, w2: D.w2, days: D.days, waterChangeFresh: D.waterChangeFresh }; };
  const showValues = () => {
    const m = D.memo[D.parameter], liters = D.waterChangeLiters;
    if (!m || !('w1' in m)) { dosingPrefill(D); if (liters != null) D.waterChangeLiters = liters; }
    if (m) Object.assign(D, m);   // also the inputs of an additive for the same value
  };
  // Product and form (since 2026-11-27); a selection saved before only knows the agent
  if (!productById(D.product)) { const [p, f] = productOfAgent(D.agent); D.product = p?.id ?? 'tropic-marin-all-for-reef'; D.form = f?.id; }
  const product = () => productById(D.product) || S.products[0];
  /** Delete button next to the product picker, only for products of the dosing catalog (since 2026-12-02). */
  /** Star next to the product picker (since 2026-12-11): marks the chosen product as favourite, group at the top of the menu. */
  const productStar = pr => { const on = (S.settings.favoriteProducts || []).includes(pr.id), label = T(on ? 'tests.removeFromFavourites' : 'tests.markAsFavourite');
    return `<button type="button" class="star${on ? ' on' : ''}" id="d-product-star" aria-pressed="${on}" title="${label}" aria-label="${label}">${on ? '★' : '☆'}</button>`; };
  const productDelete = pr => pr.catalog ? `<button type="button" class="button icon-only" id="d-product-delete" ${iconLabel(T('dosing.deleteProduct'))}>${icon('trash')}</button>` : '';
  const form = () => product().forms.find(f => f.id === D.form) || product().forms[0];
  const params = () => PARAM_ORDER.filter(p => form().agents[p]);
  /** Agent of the calculator for the chosen product, form and value. */
  const sync = () => { const f = form(); D.form = f.id; if (f.additive) return; if (!f.agents[D.parameter]) { remember(); D.parameter = params()[0]; showValues(); } D.agent = f.agents[D.parameter]; };
  const agent = () => S.agent.find(x => x.id === D.agent) || S.agent[0];
  /** Component of the chosen value. A powder dosed by scoop may be calculated in grams (`weighed`, since 2026-12-06): unit g, the
   *  limit in grams, amounts of the ongoing dosing noted in scoops (or in grams the other way round) converted. */
  const valueComponent = () => form().components.find(k => k.parameter.includes(D.parameter)) || form().components[0];
  const calcUnit = mi => valueComponent()?.weighed ? 'g' : agentUnit(mi, D.parameter);
  const calcLimit = mi => { const l = agentLimit(mi, D.parameter), c = valueComponent(); return c?.weighed && l != null ? l * c.scoopGrams : l; };
  const inCalcUnit = (c, a, u) => c?.weighed && unitId(u) === 'scoops' ? a * c.scoopGrams
    : !c?.weighed && c?.unit === 'measuringScoop' && unitId(u) === 'g' ? (c.scoopGrams > 0 ? a / c.scoopGrams : 0) : a;   // grams without a weight are not scoops
  /** Amount per day of the chosen product, form and value in the ongoing dosing (weekly amounts / 7), 0 if not dosed (since 2026-11-28). */
  const dailyFromDosing = () => {
    const d = (S.settings.dosings || []).find(z => z.product === product().id && z.form === form().id); if (!d) return 0;
    const c = valueComponent();
    const own = d.parts.filter(q => q.component === c?.id), parts = own.length ? own : d.parts.length === 1 ? d.parts : [];
    return Math.round(parts.reduce((sum, q) => sum + (q.amount == null ? 0 : inCalcUnit(c, q.rhythm === 'week' ? q.amount / 7 : q.amount, q.unit)), 0) * 100) / 100;
  };
  const fromDosing = () => {
    const daily = dailyFromDosing();
    // additives dosed per week: the current amount per week (guideline amounts are per week), since 2026-11-29
    D.current = D.previous = form().additive?.dose?.interval === 'week' ? Math.round(daily * 7 * 100) / 100 : daily;
  };
  sync(); fromDosing();

  /** Card „Lösung ansetzen“ of a form with a recipe (body filled by loadMix). */
  const mixCard = f => f.mix ? `<div class="card mix" id="mix"><h2>${T('mix.title')}</h2>
        ${batchField(f)}${contentFields(f) ? `<div class="fields">${contentFields(f)}</div>` : ''}
        <div id="mix-body"></div></div>` : '';
  /** Batch per container (since 2026-12-05 in ml, stored in litres): the field right next to its label, the manufacturer's volume and
   *  the reset below the label (on the phone below both). */
  const batchField = f => {
    const d = mixDefault(f.mix), own = S.settings.agent.batchLiters?.[f.id], liters = own ?? d;
    return `<div class="field batch-row"><label for="d-batch">${T('mix.batch')}</label>
      <div class="input"><input id="d-batch" class="num" inputmode="decimal" autocomplete="off" data-dot-decimal="0" value="${liters != null ? esc(inputText(Math.round(liters * 1000), 0)) : ''}"><span class="unit">ml</span></div>
      <div class="info"><span id="mix-default">${d != null ? T('mix.manufacturerVolume', { volume: `${fmt(Math.round(d * 1000), 0)} ml` }) : T('mix.manufacturerVaries')}</span>
        <button type="button" class="link" id="mix-reset" ${own != null ? '' : 'hidden'}>↺ ${T('mix.resetToManufacturer')}</button></div></div>`;
  };
  /** Content of the ingredients of an own recipe (since 2026-11-29, e.g. alcohol and acetic acid in %): the recipe is converted to it. */
  const contentFields = f => f.additive?.category !== 'own' ? '' : f.mix.parts.flatMap((p, pi) => p.items.map((it, ii) => it.percent == null ? '' :
    field(`d-pct-${pi}-${ii}`, T('mix.content', { name: ltextMix(it.name) }), it.actualPercent ?? it.percent, '%', { decimals: 1,
      info: T('mix.contentRecipe', { percent: fmt(it.percent, it.percent % 1 ? 1 : 0) }) }))).join('');

  /** Additive (since 2026-11-28): correction of one of its values and/or the guideline for the tank. */
  const additiveModes = a => [...(a.effects && Object.values(a.effects).some(v => v) ? [['correction', T('dosing.correction')]] : []),
    ...(a.dose || a.table?.length ? [['guideline', T('additive.guideline')]] : [])];
  const additiveParams = a => Object.keys(a.effects || {}).filter(k => a.effects[k] && (!a.leadParameters || a.leadParameters.includes(k)) && valueInfo(k));
  /** What the dosing table of an additive depends on (like Additive.inputs in ReefCore, since 2026-11-29). */
  const additiveInputs = a => {
    const i = { tankType: false, tankAge: false, calcium: false, values: [], choices: [] };
    (a.table || []).forEach((r, n) => {
      const keys = [...Object.keys(r.min || {}), ...Object.keys(r.max || {})];
      if (r.tank) i.tankType = true;
      if (r.perCalcium) i.calcium = true;
      if (!keys.length && !r.tank && !r.perCalcium) i.choices.push(n);
      for (const k of keys) { if (k === 'tankAgeYears') i.tankAge = true; else if (k === 'calciumPerDay') i.calcium = true; else if (!i.values.includes(k)) i.values.push(k); }
    });
    const order = k => ['nitrate', 'phosphate'].indexOf(k) < 0 ? 9 : ['nitrate', 'phosphate'].indexOf(k);
    i.values.sort((x, y) => order(x) - order(y));
    return i;
  };
  const ltext = w => typeof w === 'string' ? w : (w?.[LANGUAGE] || w?.en || w?.de || '');
  const TANK_TYPES = () => ['mixed', 'sps', 'ulns', 'frag'].map(v => [v, T('tankType.' + v)]);
  const tankAgeInfo = () => {
    const d = S.settings.setupDate && Date.parse(S.settings.setupDate);
    return d ? T('additive.tankAge', { years: fmt(Math.max(0, (Date.now() - d) / (365.25 * 86400000)), 1) }) : T('additive.noSetupDate');
  };
  D.avals = D.avals || {}; D.achoice = D.achoice || {}; D.aamount = D.aamount || {};
  const additivePrefill = () => {
    const k = D.aparam, w = valueInfo(k); if (!w) return;
    D.aactual = S.overview.latestPerValue[k]?.value ?? null;
    D.atarget = w.min != null && w.max != null ? Math.round((w.min + w.max) / 2 * 10000) / 10000 : null;
  };
  /** Another value of an additive: the last inputs for it, measured values only the first time. */
  const additiveShow = k => {
    if (D.aparam && D.aparam !== k) D.memo[D.aparam] = { ...D.memo[D.aparam], actual: D.aactual, target: D.atarget };
    D.aparam = k;
    const m = D.memo[k];
    if (m && 'actual' in m) { D.aactual = m.actual; D.atarget = m.target; } else additivePrefill();
  };
  /** Guideline inputs (since 2026-11-29): conditions of the table (tank type, set-up date, measured values, calcium, stage), the current
   *  amount and the amount to adopt into the ongoing dosing. */
  const guidelineFields = (a, f, u) => {
    const inp = additiveInputs(a), week = a.dose?.interval === 'week';
    const per = week ? T('additive.perWeek') : T('additive.perDay');
    let c = '';
    if (inp.tankType) c += `<div class="field"><label for="d-tanktype">${T('settings.tankType')}</label><select id="d-tanktype">${TANK_TYPES().map(([v, t]) => `<option value="${v}" ${v === (S.settings.tankType || 'mixed') ? 'selected' : ''}>${esc(t)}</option>`).join('')}</select><div class="info">${T('additive.tankTypeHint')}</div></div>`;
    if (inp.tankAge) c += `<div class="field"><label for="d-setup">${T('settings.setupDate')}</label><div class="input"><input type="date" id="d-setup" value="${esc(S.settings.setupDate || '')}"></div><div class="info">${esc(tankAgeInfo())}</div></div>`;
    if (inp.choices.length) c += `<div class="field wide"><label for="d-achoice">${T('additive.stage')}</label><select id="d-achoice"><option value="">${T('additive.chooseStage')}</option>${inp.choices.map(n => `<option value="${n}" ${D.achoice[f.id] === n ? 'selected' : ''}>${esc(ltext(a.table[n].when))}</option>`).join('')}</select></div>`;
    for (const k of inp.values) {
      const w = valueInfo(k); if (!w) continue;
      const own = D.avals[k] != null, latest = S.overview.latestPerValue[k];
      c += field('d-av-' + k, w.name, own ? D.avals[k] : latest?.value ?? null, w.unit, { decimals: (w.decimals ?? 2) + 1,
        info: own ? T('additive.ownValue') : latest ? T('additive.measuredOn', { date: date(latest.time) }) : '' });
    }
    if (inp.calcium) c += field('d-acalcium', T('additive.calciumPerDay'), D.acalcium ?? null, 'mg/l', { decimals: 2, info: '<span id="d-acalcium-info"></span>' });
    const current = field('d-current', T(week ? 'additive.currentDoseWeek' : 'additive.currentDose'), D.current, u, { decimals: a.unit === 'drops' ? 0 : 2, info: esc(T('additive.currentDoseHint')) });
    const adopt = a.dose?.interval !== 'once' ? `<h3 class="subhead">${T('additive.adoptTitle')}</h3><div class="fields">${field('d-aamount', T('additive.adoptAmount'), D.aamount[f.id] ?? null, `${u} ${per}`, { decimals: a.unit === 'drops' ? 0 : 2, info: T('additive.adoptAmountHint') })}</div>` : '';
    return (c ? `<h3 class="subhead first">${T('additive.conditions')}</h3><div class="fields">${c}</div>` : '') + `<div class="fields">${current}</div>` + adopt;
  };
  // forms of a product as segments, on the phone a select box instead (saves space, CSS .form-select)
  const formPick = (pr, f) => pr.forms.length > 1 ? seg('d-form', pr.forms.map(x => [x.id, x.label]), f.id)
    + `<select id="d-form-select" class="form-select" aria-label="${esc(T('dosing.form'))}">${pr.forms.map(x => `<option value="${esc(x.id)}" ${x.id === f.id ? 'selected' : ''}>${esc(x.label)}</option>`).join('')}</select>`
    : `<div class="form-only">${esc(f.label)}</div>`;
  const additiveForm = () => {
    const pr = product(), f = form(), a = f.additive, modes = additiveModes(a);
    if (!modes.some(([v]) => v === D.amode)) D.amode = modes[0]?.[0];
    const ps = additiveParams(a);
    if (!ps.includes(D.aparam)) additiveShow(ps[0]);
    const w = valueInfo(D.aparam), u = unitLabel(a.unit);
    const fields = D.amode === 'correction' && w
      ? field('d-aactual', T('dosing.nameMeasured', { name: w.name }), D.aactual, w.unit, { decimals: (w.decimals ?? 2) + 2 })
        + field('d-atarget', T('dosing.nameTarget', { name: w.name }), D.atarget, w.unit, { decimals: (w.decimals ?? 2) + 2 })
        + (a.maxPer100lPerDay != null ? field('d-current', T('dosing.currentDailyAmount'), D.current, u, { decimals: 1,
            info: esc(T('dosing.countsTowardsLimit', { amount: fmt(a.maxPer100lPerDay * S.settings.volume / 100, 1), unit: u })) }) : '')
      : D.amode === 'guideline' ? guidelineFields(a, f, u) : '';
    main.innerHTML = `<h1>${T('dosing.dosingCalculator')} ${helpLink('dosing')}</h1><p class="subtitle">${esc(S.settings.tankName)} · ${T('common.litresEffective', { v: waterVolume(S.settings.volume) })}</p>
      <div class="card">
        <div class="product-pick"><div class="field"><label for="d-agent">${T('common.product')}</label><div class="product-choice"><button type="button" class="agent-pick" id="d-agent" aria-haspopup="true" title="${esc(pr.name)}"><span>${esc(pr.name)}</span><span class="agent-chevron" aria-hidden="true">▾</span></button>${productStar(pr)}${productDelete(pr)}</div></div>
          <div class="field form-pick"><label>${T('dosing.form')}</label>${formPick(pr, f)}</div></div>
        ${a.hint ? `<p class="muted small recipe">${esc(a.hint)}</p>` : ''}
        ${f.ownRecipe && recipeFields(f) ? `<div class="fields own-recipe">${recipeFields(f)}</div>${recipeFields(f).includes('scoop-row') ? '' : `<p class="muted small">${T('dosing.ownRecipeHint')}</p>`}` : ''}
        ${a.composition ? `<p class="muted small">${T('additive.composition', { text: esc(a.composition) })}</p>` : ''}
        ${a.source ? `<p class="muted small">${T('dosing.sourceText', { links: sourceLinks(a.source), date: a.sourceDate ? isoDate(a.sourceDate) : '–' })}</p>` : ''}
        <div class="row" style="margin-top:12px">${modes.length > 1 ? seg('d-amode', modes, D.amode) : `<span class="muted">${esc(modes[0]?.[1] || '')}</span>`}
          ${D.amode === 'correction' && ps.length > 1 ? seg('d-aparam', ps.map(k => [k, valueInfo(k).name]), D.aparam) : ''}</div>
      </div>
      <div class="columns equal-height">${fields ? `<div class="card">${D.amode === 'guideline' ? fields : `<div class="fields">${fields}</div>`}
        ${D.amode === 'correction' ? `<div class="actions"><button class="button" type="button" id="d-apreset">${T('dosing.takeFromMeasurements')}</button></div>` : ''}</div>` : ''}
      <div id="result" class="result"><span class="muted">${T('dosing.calculating')}</span></div></div>
      ${mixCard(f)}`;
  };
  const entryForm = () => {
    sync();
    if (form().additive) return additiveForm();
    const mi = agent(), pr = product(), f = form();
    const P = PARAM[D.parameter], st = P.st + 2, e = calcUnit(mi), lim = calcLimit(mi);
    const withWaterChange = D.withWaterChange ? field('d-waterChangeLiters', T('common.waterChangeVolume'), toShown(D.waterChangeLiters, 'volume'), VOLUME_UNIT, { decimals: volumeDecimals(0) }) + field('d-waterChangeFresh', T('dosing.inFreshWater', { name: P.name }), D.waterChangeFresh, P.unit, { decimals: st, info: T('dosing.defaultStandardSalt') }) : '';
    const fields = D.kind === 'correction'
      ? field('d-actual', T('dosing.nameMeasured', { name: P.name }), D.actual, P.unit, { decimals: st }) + field('d-target', T('dosing.nameTarget', { name: P.name }), D.target, P.unit, { decimals: st })
        + (lim != null ? field('d-current', T('dosing.currentDailyAmount'), D.current, e, { decimals: 1, info: esc(T('dosing.countsTowardsLimit', { amount: fmt(lim * S.settings.volume / 100, 1), unit: e })) }) : '')
        + `<label class="switch field wide"><input type="checkbox" id="d-wc" ${D.withWaterChange ? 'checked' : ''}> ${T('dosing.waterChangeFirst')}</label>` + withWaterChange
      : field('d-previous', T('dosing.previousDailyAmount'), D.previous, e, { decimals: 1 }) + field('d-w1', T('dosing.firstMeasurement', { name: P.name }), D.w1, P.unit, { decimals: st })
        + field('d-w2', T('dosing.lastMeasurement', { name: P.name }), D.w2, P.unit, { decimals: st }) + field('d-days', T('dosing.daysBetween'), D.days, T('common.days'), { decimals: 1 })
        + `<label class="switch field wide"><input type="checkbox" id="d-wc" ${D.withWaterChange ? 'checked' : ''}> ${T('dosing.waterChangeBetween')}</label>` + withWaterChange
        + `<label class="switch field wide"><input type="checkbox" id="d-withTarget" ${D.withTarget ? 'checked' : ''}> ${T('dosing.bringToTarget')}</label>`
        + (D.withTarget ? field('d-target', T('dosing.nameTarget', { name: P.name }), D.target, P.unit, { decimals: st }) : '');
    main.innerHTML = `<h1>${T('dosing.dosingCalculator')} ${helpLink('dosing')}</h1><p class="subtitle">${esc(S.settings.tankName)} · ${T('common.litresEffective', { v: waterVolume(S.settings.volume) })}</p>
      <div class="card">
        <div class="product-pick"><div class="field"><label for="d-agent">${T('common.product')}</label><div class="product-choice"><button type="button" class="agent-pick" id="d-agent" aria-haspopup="true" title="${esc(pr.name)}"><span>${esc(pr.name)}${mi.checkNotes?.length ? ` (${T('dosing.check')})` : ''}</span><span class="agent-chevron" aria-hidden="true">▾</span></button>${productStar(pr)}${productDelete(pr)}</div></div>
          <div class="field form-pick"><label>${T('dosing.form')}</label>${formPick(pr, f)}</div></div>
        ${f.recipe ? `<p class="muted small recipe">${esc(f.recipe)}</p>` : ''}
        ${f.ownRecipe && recipeFields(f) ? `<div class="fields own-recipe">${recipeFields(f)}</div>${recipeFields(f).includes('scoop-row') ? '' : `<p class="muted small">${T('dosing.ownRecipeHint')}</p>`}` : ''}
        ${f.advice ? `<div class="form-advice">${messages([f.advice])}</div>` : ''}
        ${f.components.length > 1 ? `<div class="comp-chips"><span class="comp-label">${T('dosing.components')}</span> ${f.components.map(c => `<span class="comp-chip${(mi.solutions?.[D.parameter] ? c.name === mi.solutions[D.parameter] : c.parameter.includes(D.parameter)) ? ' on' : ''}">${esc(c.name)}</span>`).join('')}</div>` : ''}
        <div class="row" style="margin-top:12px">${params().length > 1 ? seg('d-param', params().map(p => [p, PARAM[p].name]), D.parameter) : `<span class="muted">${T('dosing.affects', { name: PARAM[D.parameter].name })}</span>`}
          ${seg('d-kind', [['correction', T('dosing.correction')], ['consumption', T('dosing.dailyDoseFromConsumption')]], D.kind)}
          <div class="field kind-select"><select id="d-kind-select" aria-label="${esc(T('dosing.correction'))} / ${esc(T('dosing.dailyDoseFromConsumption'))}">${[['correction', T('dosing.correction')], ['consumption', T('dosing.dailyDoseFromConsumption')]].map(([v, t]) => `<option value="${v}" ${v === D.kind ? 'selected' : ''}>${esc(t)}</option>`).join('')}</select></div></div>
      </div>
      <div class="columns equal-height"><div class="card"><h2>${D.kind === 'correction' ? T('dosing.currentToTarget') : T('dosing.consumptionFromTwo')}</h2><div class="fields">${fields}</div>
        ${D.kind === 'consumption' ? `<p class="muted small" style="margin:12px 0 0">${T('dosing.prefilledLastTwo')}</p>` : ''}
        <div class="actions"><button class="button" type="button" id="d-preset">${T('dosing.takeFromMeasurements')}</button></div></div>
      <div id="result" class="result"><span class="muted">${T('dosing.calculating')}</span></div></div>
      ${mixCard(f)}`;
  };

  const readAll = () => {
    for (const k of ['actual', 'target', 'current', 'waterChangeLiters', 'waterChangeFresh', 'previous', 'w1', 'w2', 'days', 'aactual', 'atarget', 'acalcium']) { const el = $('#d-' + k); if (el) D[k] = k === 'waterChangeLiters' ? fromShown(readValue('d-' + k), D[k], 'volume') : readValue('d-' + k); }
    // values of the dosing table: own value only where it differs from the latest measurement
    for (const el of main.querySelectorAll('input[id^="d-av-"]')) {
      const k = el.id.slice(5), v = readValue(el.id), latest = S.overview.latestPerValue[k]?.value;
      if (v == null || v === latest) delete D.avals[k]; else D.avals[k] = v;
    }
    if ($('#d-aamount')) { const v = readValue('d-aamount'); if (v == null) delete D.aamount[form().id]; else D.aamount[form().id] = v; }
    save(dKey, D);
  };

  /** Additive: correction and/or guideline from the server (/api/calculate/additive). */
  let calcRun = 0;   // only the newest calculation is shown (calculations run at once on switches, since 2026-12-06)
  const calculateAdditive = async box => {
    const run = calcRun;
    const f = form(), a = f.additive, w = valueInfo(D.aparam), u = unitLabel(a.unit);
    const amountText = x => `${fmt(x, a.unit === 'drops' || a.portion >= 1 ? 0 : amountDecimals(x, a.unit))} ${u}${a.portion && a.portionName ? ` (${fmt(Math.round(x / a.portion), 0)} × ${esc(ltext(a.portionName))})` : ''}`;
    const per = { day: T('additive.perDay'), week: T('additive.perWeek'), once: T('additive.once') }[a.dose?.interval] || T('additive.perDay');
    try {
      const body = { form: f.id, currentDailyAmount: D.current ?? 0 };
      if (D.amode === 'guideline') {
        const values = { ...D.avals }; if (D.acalcium != null) values.calciumPerDay = D.acalcium;
        Object.assign(body, { values, choice: D.achoice[f.id] ?? null, amount: D.aamount[f.id] ?? null });
      }
      if (D.amode === 'correction') {
        if (D.aactual == null || D.atarget == null) { box.innerHTML = `<span class="muted">${T('dosing.enterValueAndTarget')}</span>`; return; }
        Object.assign(body, { parameter: D.aparam, actual: D.aactual, target: D.atarget });
      }
      const r = await api('calculate/additive', { method: 'POST', body });
      if (run !== calcRun) return;   // a newer calculation started meanwhile
      if (D.amode === 'correction') {
        const x = r.correction, st = (w.decimals ?? 2) + 1;
        box.innerHTML = (x.totalAmount > 0 ? `<div class="large">${fmt(x.totalAmount, a.unit === 'drops' || a.portion >= 1 ? 0 : amountDecimals(x.totalAmount, a.unit))}<span class="unit">${T('dosing.unitInTotal', { unit: esc(u) })}</span></div>
          <dl class="list">${x.days > 1 ? `<dt>${T('common.spread')}</dt><dd>${T('common.daysEach', { n: x.days, amount: amountText(x.perDay) })}</dd>` : ''}
          ${x.maxAmountPerDay != null ? `<dt>${T('dosing.maximumPerDay')}</dt><dd>${amountText(x.maxAmountPerDay)}</dd>` : ''}
          <dt>${esc(w.name)}</dt><dd>${fmt(x.baseValue, st)} → ${fmt(x.baseValue + x.change, st)} ${esc(w.unit)}</dd>
          ${Object.entries(x.sideEffects || {}).map(([k, v]) => valueInfo(k) ? `<dt>${T('dosing.alsoRises', { name: esc(valueInfo(k).name) })}</dt><dd>${v > 0 ? '+' : ''}${fmt(v, (valueInfo(k).decimals ?? 2) + 1)} ${esc(valueInfo(k).unit)}</dd>` : '').join('')}</dl>
          <div class="actions"><button type="button" class="button" id="d-record-once">${T('dosing.recordOnce')}</button><button type="button" class="button" id="d-calendar">${T('calendar.addToCalendar')}</button></div><div id="d-calendar-state"></div>` : '') + messages(x.messages);
        if (x.totalAmount > 0) { lastResult = { kind: 'additiveCorrection', x, unit: u, w }; doseCalendar(); }
      } else {
        const g = r.guideline;
        const ci = $('#d-acalcium-info');
        if (ci) ci.textContent = r.calciumFromDosing != null ? T('additive.calciumFromDosing', { value: fmt(r.calciumFromDosing, 2) }) : T('additive.calciumNone');
        const adoptable = a.dose?.interval !== 'once', amount = D.aamount[f.id] ?? g.recommended;
        const aField = $('#d-aamount'); if (aField && D.aamount[f.id] == null) aField.placeholder = g.recommended != null ? inputText(g.recommended, amountDecimals(g.recommended, a.unit)) : '';
        const quick = [['start', T('additive.quickStart'), g.start], ['recommended', T('additive.quickRecommended'), g.recommended],
          ['next', T('additive.quickNext'), g.nextStep], ['max', T('additive.quickMax'), g.max]]
          .filter(([, , v], i, all) => v != null && !all.slice(0, i).some(([, , w]) => w === v));
        box.innerHTML = (g.recommended != null ? `<div class="large">${fmt(g.recommended, a.unit === 'drops' || a.portion >= 1 ? 0 : amountDecimals(g.recommended, a.unit))}<span class="unit">${esc(u)} ${esc(per)}</span></div>` : '')
          + `<dl class="list">${g.start != null ? `<dt>${T('additive.start')}</dt><dd>${amountText(g.start)} ${esc(per)}</dd>` : ''}
            ${g.max != null ? `<dt>${T('additive.max')}</dt><dd>${amountText(g.max)} ${esc(per)}</dd>` : ''}
            ${g.dailyLimit != null && g.max == null ? `<dt>${T('additive.dailyLimitRow')}</dt><dd>${amountText(g.dailyLimit)}</dd>` : ''}
            ${g.nextStep != null ? `<dt>${T('additive.nextStep')}</dt><dd>${g.stepEveryDays ? T('additive.nextStepEvery', { amount: `${amountText(g.nextStep)} ${per}`, days: fmt(g.stepEveryDays, 0) }) : `${amountText(g.nextStep)} ${esc(per)}`}</dd>` : ''}
            ${g.everyDays ? `<dt>${T('additive.rhythm')}</dt><dd>${T('additive.everyDays', { days: fmt(g.everyDays, 0) })}</dd>` : ''}</dl>`
          + (g.rows.length ? `<table class="guide-table"><tbody>${g.rows.map(x => `<tr class="${x.selected || (x.matches && !g.rows.some(y => y.selected)) ? 'on' : ''}"><td>${esc(x.when)}</td><td>${x.amount != null ? amountText(x.amount) : x.factor != null ? T('additive.factor', { factor: fmt(x.factor, 2) }) : '–'}</td></tr>`).join('')}</tbody></table>` : '')
          + messages(g.messages)
          + (adoptable ? `${quick.length ? `<div class="quick-amounts" role="group" aria-label="${esc(T('additive.adoptAmount'))}">${quick.map(([k, t, v]) => `<button type="button" class="chip${amount === v ? ' on' : ''}" data-amount="${v}">${esc(t)} · ${amountText(v)}</button>`).join('')}</div>` : ''}
            ${messages(r.amountMessages)}
            ${amount != null ? `<div class="actions"><button type="button" class="button" id="d-adopt-daily">${T('dosing.adoptAsDaily')} · ${amountText(amount)} ${esc(per)}</button></div>` : ''}` : '');
        if (adoptable && amount != null) lastResult = { kind: 'guideline', amount, unit: u, rhythm: a.dose?.interval === 'week' ? 'week' : 'day', warnings: r.amountMessages || [] };
      }
    } catch (err) { box.innerHTML = messages([{ level: 'danger', text: err.message }]); }
  };
  // Last result of the calculator, for recording it (one-off dosing as a note, daily dose into the ongoing dosing; since 2026-11-28)
  let lastResult = null;
  const calculate = debounce(async () => {
    const run = ++calcRun, mi = agent(), e = calcUnit(mi), P = PARAM[D.parameter], box = $('#result');
    lastResult = null;
    if (!box) return;
    if (form().additive) return calculateAdditive(box);
    const withWaterChange = D.withWaterChange && D.waterChangeLiters != null && D.waterChangeFresh != null ? { liters: D.waterChangeLiters, freshWater: D.waterChangeFresh } : null;
    try {
      if (D.kind === 'correction') {
        if (D.actual == null || D.target == null) { box.innerHTML = `<span class="muted">${T('dosing.enterValueAndTarget')}</span>`; return; }
        const r = await api('calculate/correction', { method: 'POST', body: { agent: D.agent, parameter: D.parameter, actual: D.actual, target: D.target, currentDailyAmount: D.current ?? 0, waterChange: withWaterChange } });
        if (run !== calcRun) return;   // a newer calculation started meanwhile
        if (r.error) { box.innerHTML = messages([{ level: 'danger', text: r.error }]); return; }
        const x = r.result, sideEffects = sideEffectsSorted(x.sideEffect);
        box.innerHTML = (x.totalAmount > 0 ? `<div class="large">${fmt(x.totalAmount, amountDecimals(x.totalAmount, e))}<span class="unit">${T('dosing.unitInTotal', { unit: esc(e) })}</span></div>
          <dl class="list">${x.days > 1 ? `<dt>${T('common.spread')}</dt><dd>${T('common.daysEach', { n: x.days, amount: `${fmt(x.perDay, amountDecimals(x.perDay, e))} ${esc(e)}` })}${x.powderGramsPerDay != null ? ` (${approxGrams(x.powderGramsPerDay)})` : ''}${x.scoopsPerDay != null ? ` (${approxScoops(x.scoopsPerDay)})` : ''}</dd>` : ''}
          <dt>${T('dosing.maximumPerDay')}</dt><dd>${fmt(x.maxAmountPerDay, amountDecimals(x.maxAmountPerDay, e))} ${esc(e)}</dd>
          ${withWaterChange ? `<dt>${T('dosing.afterWaterChange')}</dt><dd>${withUnit(x.baseValue, P.st + 1, P.unit)}</dd>` : ''}
          <dt>${T('dosing.increase')}</dt><dd>+${withUnit(x.increase, P.st + 1, P.unit)}</dd>
          ${sideEffects.map(([q, v]) => `<dt>${T('dosing.alsoRises', { name: PARAM[q].name })}</dt><dd>+${withUnit(v, PARAM[q].st + 1, PARAM[q].unit)}</dd>`).join('')}
          ${x.powderGrams != null && e !== 'g' ? `<dt>${T('dosing.powderNeeded')}</dt><dd>${approxGrams(x.powderGrams)}</dd>` : ''}
          ${x.scoops != null ? `<dt>${T('dosing.scoopsNeeded')}</dt><dd>${approxScoops(x.scoops)}</dd>` : ''}
          ${x.sodiumChlorideFreeSaltGrams != null ? `<dt>${T('dosing.naclFreeSalt')}</dt><dd>${T('dosing.approxAmount', { amount: fmt(x.sodiumChlorideFreeSaltGrams, 1) + ' g' })}</dd>` : ''}</dl>
          <div class="actions"><button type="button" class="button" id="d-record-once">${T('dosing.recordOnce')}</button><button type="button" class="button" id="d-calendar">${T('calendar.addToCalendar')}</button></div><div id="d-calendar-state"></div>` : '') + messages(x.messages);
        if (x.totalAmount > 0) { lastResult = { kind: 'correction', x, unit: e, P }; doseCalendar(); }
      } else {
        if ([D.previous, D.w1, D.w2, D.days].some(v => v == null)) { box.innerHTML = `<span class="muted">${T('dosing.fillAllFields')}</span>`; return; }
        const r = await api('calculate/consumption', { method: 'POST', body: { agent: D.agent, parameter: D.parameter, firstMeasurement: D.w1, lastMeasurement: D.w2, days: D.days, previousDailyAmount: D.previous, waterChange: withWaterChange, target: D.withTarget ? D.target : null } });
        if (run !== calcRun) return;   // a newer calculation started meanwhile
        if (r.error) { box.innerHTML = messages([{ level: 'danger', text: r.error }]); return; }
        const x = r.result, d2 = P.st + 1, sideEffects = sideEffectsSorted(x.sideEffectPerDay);
        box.innerHTML = `<div class="large">${fmt(x.recommendedDailyAmount, amountDecimals(x.recommendedDailyAmount, e))}<span class="unit">${T('dosing.unitPerDay', { unit: esc(e) })}</span></div>
          <dl class="list">${x.powderGramsPerDay != null ? `<dt>${T('dosing.powderPerDay')}</dt><dd>${approxGrams(x.powderGramsPerDay)}</dd>` : ''}${x.scoopsPerDay != null ? `<dt>${T('dosing.scoopsPerDay')}</dt><dd>${approxScoops(x.scoopsPerDay)}</dd>` : ''}<dt>${T('dosing.trend')}</dt><dd>${x.changePerDay >= 0 ? '+' : ''}${fmt(x.changePerDay, d2)} ${T('dosing.unitPerDayShort', { unit: P.unit })}</dd>
          <dt>${T('dosing.consumption')}</dt><dd>${fmt(x.consumptionPerDay, d2)} ${T('dosing.unitPerDayShort', { unit: P.unit })}</dd>
          <dt>${T('dosing.maintenanceAmount')}</dt><dd>${fmt(Math.max(x.maintenanceAmount, 0), amountDecimals(x.maintenanceAmount, e))} ${T('dosing.unitPerDayShort', { unit: esc(e) })}</dd>
          ${sideEffects.map(([q, v]) => `<dt>${T('dosing.namePerDay', { name: PARAM[q].name })}</dt><dd>+${withUnit(v, PARAM[q].st + 2, PARAM[q].unit)}</dd>`).join('')}
          ${x.maxAmountPerDay != null ? `<dt>${T('dosing.manufacturerLimit')}</dt><dd>${fmt(x.maxAmountPerDay, amountDecimals(x.maxAmountPerDay, e))} ${T('dosing.unitPerDayShort', { unit: esc(e) })}</dd>` : ''}</dl>
          <div class="actions"><button type="button" class="button" id="d-adopt-daily">${T('dosing.adoptAsDaily')}</button></div>` + messages(x.messages);
        lastResult = { kind: 'consumption', x, unit: e, P };
      }
      if (mi.hint && !box.innerHTML.includes(esc(mi.hint))) box.insertAdjacentHTML('beforeend', messages([{ level: 'info', text: mi.hint }]));
      const solution = mi.solutions?.[D.parameter];
      if (solution) box.insertAdjacentHTML('afterbegin', `<div class="muted small">${T('dosing.solutionText', { text: esc(solution) })}</div>`);
      if (mi.source) box.insertAdjacentHTML('beforeend', `<div class="muted small">${T('dosing.sourceText', { links: sourceLinks(mi.source), date: mi.sourceDate ? isoDate(mi.sourceDate) : '–' })}</div>`);
    } catch (err) { box.innerHTML = messages([{ level: 'danger', text: err.message }]); }
  });

  // „Lösung ansetzen“ (since 2026-11-28): amounts and steps from the server (/api/mix), batch volume per form saved in the settings
  let mixRun = 0;
  const loadMix = debounce(async () => {
    const run = ++mixRun;
    const f = form(), box = $('#mix-body'); if (!box || !f.mix) return;
    const liters = S.settings.agent.batchLiters?.[f.id];
    try {
      const r = await api(`mix?form=${encodeURIComponent(f.id)}${liters ? `&liters=${liters}` : ''}`);
      if (run !== mixRun) return;   // a newer calculation started meanwhile
      // warnings first (solubility, corrosive …), so they are seen before mixing
      box.innerHTML = `${messages((r.warnings || []).map(text => ({ level: 'warning', text })))}<div class="mix-parts${r.parts.length === 4 ? ' pairs' : ''}">${r.parts.map(p => `<div class="mix-part"><h3>${esc(p.name)} <span class="muted">· ${T('mix.container', { volume: volumeText(p.liters) })}</span></h3>
          <ul>${p.lines.map(x => `<li>${esc(x)}</li>`).join('')}</ul></div>`).join('')}</div>
        <h3>${T('mix.howTo')}</h3><ol class="mix-steps">${r.steps.map((x, i) => `<li><div class="pic"><div class="key">${esc(x.key || '')}</div>${mixPicto(x.picture, x.count)}</div>
          ${x.groups?.length ? mixStepList(x, i + 1) : `<p><span class="num">${i + 1}.</span> ${esc(x.text)}</p>`}</li>`).join('')}</ol>
        ${r.notes.length ? messages(r.notes.map(text => ({ level: 'info', text }))) : ''}`;
    } catch (err) { box.innerHTML = messages([{ level: 'danger', text: err.message }]); }
  }, 250);
  const saveBatch = debounce(async (v, formId) => {
    const f = { id: formId }, m = S.settings.agent;   // the form it was typed for, even if another one is shown by now
    m.batchLiters = { ...(m.batchLiters || {}) };
    if (v != null && v > 0) m.batchLiters[f.id] = v; else delete m.batchLiters[f.id];
    const reset = f.id === form().id && $('#mix-reset'); if (reset) reset.hidden = m.batchLiters[f.id] == null;
    loadMix();
    try { S.settings = await putSettings(S.settings); } catch (err) { hint(err.message); undoUnsaved(); }
  }, 500);
  /** Saves the contents into the own additive (all devices); the products are loaded again, since the mix and its strength change. */
  const saveContents = debounce(async (additive, typed) => {
    const own = (S.settings.agent.ownAdditives || []).find(x => x.id === additive); if (!own?.mix) return;
    for (const [id, v] of typed) {
      const [pi, ii] = id.slice(6).split('-').map(Number), it = own.mix.parts[pi]?.items[ii];
      if (it) it.actualPercent = v != null && v > 0 && v !== it.percent ? v : null;
    }
    try { S.settings = await putSettings(S.settings); S.overview.settings = S.settings; await reloadAgents(); calculate(); loadMix(); }
    catch (err) { hint(err.message); undoUnsaved(); }
  }, 600);
  const refresh = () => { entryForm(); calculate.now(); loadMix.now(); };
  // A change that could not be saved does not stay in the browser as if it were saved (code review 50): back to the server's state
  const undoUnsaved = () => { S.settings = structuredClone(S.settingsBase); if (main.isConnected) refresh(); };
  /** Form when a product is chosen again (since 2026-12-11): the one last chosen for it, otherwise the one of the ongoing dosing,
   *  otherwise the first. */
  const preferredForm = id => {
    const forms = productById(id)?.forms || [], has = f => f && forms.some(x => x.id === f);
    const last = D.formByProduct?.[id], dosed = (S.settings.dosings || []).find(z => z.product === id)?.form;
    return has(last) ? last : has(dosed) ? dosed : null;
  };
  const chooseAgent = id => {
    readAll(); (D.formByProduct ??= {})[D.product] = D.form;
    D.product = id; D.form = preferredForm(id); sync();
    fromDosing(); save(dKey, D); refresh();
  };
  main.addEventListener('click', ev => { const b = ev.target.closest('#d-agent'); if (b) openAgentMenu(b, D.agent, chooseAgent); });
  // scoop weights of several components folded on the phone (since 2026-12-06): open or close, remembered per device
  main.addEventListener('click', ev => {
    if (ev.target.closest('[data-scoop-info]')) { showHelp(T('dosing.scoopWeight'), scoopInfoHtml); return; }
    const b = ev.target.closest('.scoop-toggle'); if (!b) return;
    const row = b.closest('.scoop-row'), open = row.classList.toggle('open');
    b.setAttribute('aria-expanded', open); save('scoopWeightsOpen', open);
  });
  // Favourite products: saved in the settings (all tanks and devices)
  main.addEventListener('click', async ev => {
    const b = ev.target.closest('#d-product-star'); if (!b) return;
    const id = product().id, e = structuredClone(S.settings), list = e.favoriteProducts || [];
    e.favoriteProducts = list.includes(id) ? list.filter(x => x !== id) : [...list, id];
    b.disabled = true;
    try {
      S.settings = await putSettings(e); if (S.overview) S.overview.settings = S.settings;
      hint(T(e.favoriteProducts.includes(id) ? 'tests.addedToFavourites' : 'tests.removedFromFavourites')); refresh();
    } catch (err) { b.disabled = false; hint(err.message); }
  });
  // Delete a catalog product with all its forms (it can be restored in Settings → Product); refused while a running dosing uses it
  main.addEventListener('click', async ev => {
    const b = ev.target.closest('#d-product-delete'); if (!b) return;
    const pr = product();
    if (!confirm(T('dosing.deleteProductConfirm', { name: pr.name }))) return;
    b.disabled = true;
    try {
      await api(`dosing-products/${encodeURIComponent(pr.id)}`, { method: 'DELETE' });
      await reloadAgents(); hint(T('dosing.productDeleted', { name: pr.name }));
      chooseAgent(S.products[0].id);
    } catch (err) { b.disabled = false; hint(err.message); }
  });
  // Own recipe: saved in the settings (all tanks), then products and agents reloaded (recipe text, effect, limits)
  // only the fields typed in are saved: the others show rounded values (73,51 for 73,507 g/l) that must not overwrite the exact ones
  // (id → value and form as typed: the fields may show another form or be gone when the save runs, code review 2026-12-24)
  const recipeTouched = new Map(), typedValue = id => recipeTouched.get(id)?.value ?? null;
  // one save after the other: a quick second switch must not compare against the state before the first save went through
  // a 0 typed in the Mg ratio while the other part is still 0 (1 : 0 → 0 : 1): kept until the other part is above 0
  let recipeQueue = Promise.resolve(), weighedWanted = null, mgZeroWaiting = null;
  const saveRecipe = debounce(() => recipeQueue = recipeQueue.then(saveRecipeNow), 600);
  async function saveRecipeNow() {
    const m = S.settings.agent;
    if (!recipeTouched.size && !weighedWanted) return;
    // Part D may be 0 (without NaCl-free salt, since 2026-12-03), the others must be above 0
    for (const k of ['ballingAGramsPerLiter', 'ballingBGramsPerLiter', 'ballingCGramsPerLiter', 'ballingDGramsPerLiter']) { const v = typedValue('d-rc-' + k); if (recipeTouched.has('d-rc-' + k) && v != null && (v > 0 || (v === 0 && k === 'ballingDGramsPerLiter'))) m[k] = v; }
    // scoop weight per form and component; an emptied field goes back to the catalog's weight
    for (const [id, t] of recipeTouched) if (id.startsWith('d-rc-scoop-')) {
      const key = `${t.form}/${id.slice(11)}`, v = t.value, w = { ...(m.scoopWeights || {}) };
      if (v > 0) w[key] = v; else if (v == null) delete w[key]; else continue;
      m.scoopWeights = w;
    }
    // „Genau rechnen“ as clicked (a redraw after an earlier save may have reset the switch meanwhile)
    if (weighedWanted) {
      const others = (m.weighedForms || []).filter(x => x !== weighedWanted.form);
      m.weighedForms = weighedWanted.on ? [...others, weighedWanted.form] : others;
      weighedWanted = null;
    }
    // a part of the Mg ratio may be 0 (1 : 0 = magnesium chloride only), not both; whole numbers 0–99. Both parts are taken together,
    // so „1 : 0“ → „0 : 1“ works whichever field is typed first (code review 2026-12-06).
    const ratio = {};
    for (const k of ['mgChloride', 'mgSulfate']) {
      const v = typedValue('d-rc-' + k);
      ratio[k] = recipeTouched.has('d-rc-' + k) && Number.isInteger(v) && v >= 0 && v <= 99 ? v : mgZeroWaiting === k ? 0 : m[k];
    }
    if (ratio.mgChloride + ratio.mgSulfate > 0) { m.mgChloride = ratio.mgChloride; m.mgSulfate = ratio.mgSulfate; mgZeroWaiting = null; }
    else mgZeroWaiting = recipeTouched.has('d-rc-mgChloride') ? 'mgChloride' : recipeTouched.has('d-rc-mgSulfate') ? 'mgSulfate' : mgZeroWaiting;
    const salt = recipeTouched.get('d-rc-ballingBSalt'); if (salt) m.ballingBSalt = salt.text;
    const chem = recipeTouched.get('d-rc-chemical');
    recipeTouched.clear();
    if (chem?.value > 0) m.chemicalSolutions = { ...(m.chemicalSolutions || {}), [chem.form.replace(/@solution$/, '')]: chem.value };
    try { S.settings = await putSettings(S.settings); await recipeSaved(); } catch (err) { hint(err.message); undoUnsaved(); }
  }
  /** After the own recipe changed: products and agents reloaded (recipe text, effect, limits, presets), result and batch again.
   *  When the form changed shape (Part D on or off: label, components, notes) the whole view is drawn again. */
  async function recipeSaved() {
    const before = form().components.length, weighedBefore = !!valueComponent()?.weighed;
    await reloadAgents();
    if (!main.isConnected) return;   // another view is shown by now
    // in grams on or off: the amount of the ongoing dosing in the other unit, fields and result drawn again
    if (!!valueComponent()?.weighed !== weighedBefore) { fromDosing(); refresh(); return; }
    if (form().components.length !== before) { refresh(); return; }
    // the first scoop weight entered (or the last one emptied): „Genau rechnen“ and the note appear or go; only these fields drawn
    // again, the field being typed in keeps the focus
    const box = $('.own-recipe'), canWeigh = form().components.some(c => c.unit === 'measuringScoop' && c.scoopGrams > 0);
    // drawn again while the save was waiting: the fields show the saved values, unless one is being typed in
    if (box && !box.contains(document.activeElement) && !recipeTouched.size && !mgZeroWaiting) box.innerHTML = recipeFields(form());
    else if (box && $('.scoop-row', box) && canWeigh !== !!$('#d-rc-weighed', box)) {
      const focused = document.activeElement?.id;
      box.innerHTML = recipeFields(form());
      const el = focused && $('#' + focused); if (el) { el.focus(); el.setSelectionRange?.(el.value.length, el.value.length); }
    }
    const r = $('.recipe'); if (r) r.textContent = form().recipe || ''; else if (form().recipe) $('.product-pick')?.insertAdjacentHTML('afterend', `<p class="muted small recipe">${esc(form().recipe)}</p>`);
    document.querySelectorAll('#d-rc-preset button').forEach(b => b.setAttribute('aria-pressed', b.dataset.v === form().preset));
    const advice = $('.form-advice'); if (advice) advice.innerHTML = form().advice ? messages([form().advice]) : '';
    calculate.now(); loadMix.now();
  }
  /** Preset of the own Balling batch (since 2026-12-03): its values (from the server) into the settings and the fields. */
  async function applyPreset(id) {
    const p = form().presets?.find(x => x.id === id); if (!p) return;
    // the preset's values into the fields at once and in line with the other recipe saves: a value typed just before (still waiting
    // in `saveRecipe`) must not overwrite the preset afterwards (code review 2026-12-06)
    for (const [k, d] of [['ballingAGramsPerLiter', 2], ['ballingBGramsPerLiter', 2], ['ballingCGramsPerLiter', 1], ['ballingDGramsPerLiter', 1], ['mgChloride', 0], ['mgSulfate', 0]]) {
      recipeTouched.delete('d-rc-' + k);
      const el = $('#d-rc-' + k); if (el) el.value = inputText(p[k], d);
    }
    const salt = $('#d-rc-ballingBSalt'); if (salt) { salt.value = p.ballingBSalt; salt.dataset.prev = p.ballingBSalt; }
    recipeQueue = recipeQueue.then(async () => {
      const m = S.settings.agent;
      for (const k of ['ballingAGramsPerLiter', 'ballingBGramsPerLiter', 'ballingBSalt', 'ballingCGramsPerLiter', 'ballingDGramsPerLiter', 'mgChloride', 'mgSulfate']) m[k] = p[k];
      try { S.settings = await putSettings(S.settings); await recipeSaved(); } catch (err) { hint(err.message); undoUnsaved(); }
    });
    await recipeQueue;
  }
  main.addEventListener('input', ev => {
    // other salt for Part B (since 2026-12-03): the grams are converted so that Part B keeps its strength (values from the server)
    if (ev.target.id === 'd-rc-ballingBSalt') {
      saltBChanged(ev.target);
      const sel = ev.target, m = S.settings.agent, el = $('#d-rc-ballingBGramsPerLiter');
      const typed = typedValue('d-rc-ballingBGramsPerLiter');
      const g = ballingBConverted(form().ballingBEquivalents, typed > 0 ? typed : m.ballingBGramsPerLiter, sel.dataset.prev || m.ballingBSalt, sel.value);
      sel.dataset.prev = sel.value;
      if (g != null) { m.ballingBGramsPerLiter = g; recipeTouched.delete('d-rc-ballingBGramsPerLiter'); if (el) el.value = inputText(g, 2); }
    }
    // switches and select boxes are saved at once, typed values after a pause
    if (ev.target.id === 'd-rc-weighed') weighedWanted = { form: form().id, on: ev.target.checked };
    if (ev.target.closest('.own-recipe')) { recipeTouched.set(ev.target.id, { value: ev.target.matches('select, [type=checkbox]') ? null : readValue(ev.target.id), text: ev.target.value, form: form().id }); ev.target.matches('select, [type=checkbox]') ? saveRecipe.now() : saveRecipe(); return; }
    if (ev.target.id === 'd-batch') { const ml = readValue('d-batch'); saveBatch(ml != null ? ml / 1000 : null, form().id); return; }
    if (ev.target.id.startsWith('d-pct-')) { saveContents(form().additive?.id, [...main.querySelectorAll('input[id^="d-pct-"]')].map(el => [el.id, readValue(el.id)])); return; }
    if (ev.target.matches('input.num')) { readAll(); calculate(); }
  });
  /** Form of the product chosen (segments, or the select box on the phone). */
  const chooseForm = v => { readAll(); D.form = v; (D.formByProduct ??= {})[D.product] = v; sync(); fromDosing(); save(dKey, D); refresh(); };
  main.addEventListener('change', ev => {
    const t = ev.target;
    if (t.id === 'd-form-select') chooseForm(t.value);
    if (t.id === 'd-kind-select') { readAll(); D.kind = t.value; save(dKey, D); refresh(); }
    if (t.id === 'd-wc') { readAll(); D.withWaterChange = t.checked; save(dKey, D); refresh(); }
    if (t.id === 'd-withTarget') { readAll(); D.withTarget = t.checked; save(dKey, D); refresh(); }
    if (t.id === 'd-achoice') { readAll(); if (t.value === '') delete D.achoice[form().id]; else D.achoice[form().id] = Number(t.value); save(dKey, D); calculate(); }
    if (t.id === 'd-tanktype' || t.id === 'd-setup') saveTankSetting(t.id === 'd-tanktype' ? { tankType: t.value } : { setupDate: t.value || null });
  });
  /** Tank type and set-up date from the calculator into the settings of the tank (all devices). */
  const saveTankSetting = async patch => {
    readAll();
    try { S.settings = await putSettings({ ...S.settings, ...patch }); S.overview.settings = S.settings; refresh(); }
    catch (err) { hint(err.message); }
  };
  /** Name of product and form for notes („Tropic Marin – Bio-Magnesium (Pulver direkt)“), the component used for the value. */
  const productText = () => product().forms.length > 1 ? `${product().name} (${form().label})` : product().name;
  const component = () => form().components.find(c => c.parameter.includes(D.parameter)) || form().components[0];
  // One-off dosing (correction) as a note in the measurements
  const recordOnce = async () => {
    if (lastResult.kind === 'additiveCorrection') {
      const { x, unit, w } = lastResult, st = (w.decimals ?? 2) + 1;
      const spread = x.days > 1 ? T('dosing.onceSpread', { days: x.days, amount: `${fmt(x.perDay, amountDecimals(x.perDay, unit))} ${unit}` }) : '';
      const note = T('dosing.onceNote', { product: productText(), amount: `${fmt(x.totalAmount, amountDecimals(x.totalAmount, unit))} ${unit}`, spread,
        parameter: w.name, from: fmt(x.baseValue, st), to: `${fmt(x.baseValue + x.change, st)} ${w.unit}` });
      try { await api('dosing-once', { method: 'POST', body: { entry: note } }); S.measurements = await api('measurements'); hint(T('dosing.onceRecorded')); }
      catch (err) { hint(err.message); }
      return;
    }
    const { x, unit, P } = lastResult;
    const spread = x.days > 1 ? T('dosing.onceSpread', { days: x.days, amount: `${fmt(x.perDay, amountDecimals(x.perDay, unit))} ${unit}` }) : '';
    const note = T('dosing.onceNote', { product: productText(), amount: `${fmt(x.totalAmount, amountDecimals(x.totalAmount, unit))} ${unit}`, spread,
      parameter: P.name, from: fmt(x.baseValue, P.st), to: withUnit(x.baseValue + x.increase, P.st, P.unit) });
    try { await api('dosing-once', { method: 'POST', body: { entry: note } }); S.measurements = await api('measurements'); hint(T('dosing.onceRecorded')); }
    catch (err) { hint(err.message); }
  };
  // Days of the correction in the calendar: one entry per day, the last day with the rest (DosingCalculator.spread). The same
  // UID per tank, form and value, so a new correction of the same value replaces the earlier one (since 2026-12-16)
  function doseUid() { return `dose-${TANK ?? 1}-${form().id}-${lastResult.kind === 'additiveCorrection' ? D.aparam : D.parameter}`.replace(/[^A-Za-z0-9-]+/g, '-').slice(0, 80); }
  // the correction of this product and value already in a connected CalDAV calendar (since 2026-12-16), with ✕ to remove it
  async function doseCalendar() {
    const uid = doseUid(), st = await api('caldav').catch(() => null), box = $('#d-calendar-state');
    const x = box && st?.connected && st.entries.find(z => z.uid === uid);
    if (!box) return;
    box.innerHTML = x ? calDAVEntryBox(st, x) : '';
    if (x) $('[data-remove]', box).onclick = async () => {
      try { await api('caldav/entries/' + encodeURIComponent(uid), { method: 'DELETE' }); doseCalendar(); } catch (err) { hint(err.message); }
    };
  }
  const addToCalendar = () => {
    const { x, unit } = lastResult, n = Math.max(1, x.days || 1);
    const P = lastResult.kind === 'additiveCorrection' ? { name: lastResult.w.name, st: (lastResult.w.decimals ?? 2) + 1, unit: lastResult.w.unit } : lastResult.P;
    const to = x.baseValue + (x.increase ?? x.change);
    const amount = a => `${fmt(a, amountDecimals(a, unit))} ${unit}`;
    const title = a => '💧' + T(n === 1 ? 'calendar.doseTitle' : 'calendar.doseTitleDay', { amount: amount(a), product: productText(), days: n });
    calendarDialog(T('calendar.dosingHeading'), T(n === 1 ? 'calendar.dosingSummaryOne' : 'calendar.dosingSummary', { days: n, product: productText() }), {
      title: title(n === 1 ? x.totalAmount : x.perDay), lastTitle: title(x.totalAmount - x.perDay * (n - 1)),
      notes: `${P.name} ${fmt(x.baseValue, P.st)} → ${fmt(to, P.st)} ${P.unit}`, days: String(n), uid: doseUid() }, doseCalendar);
  };
  // Daily dose from consumption into the ongoing dosing (after asking), with a note naming the change
  const adoptDaily = async () => {
    const { unit } = lastResult, c = component(), raw = lastResult.kind === 'guideline' ? lastResult.amount : lastResult.x.recommendedDailyAmount;
    const rhythm = lastResult.rhythm || 'day';
    // in dosable steps (portion of an additive, dosing step for ml, 0,1 g, whole scoops and drops), as shown
    const fa = form().additive, q = fa?.portion || (fa?.unit === 'drops' ? 1 : amountStep(c?.weighed ? 'g' : { ml: 'ml', g: 'g' }[c?.unit] || (fa ? fa.unit : 'scoop')));
    const amount = quantize(raw, q);
    const amountText = `${fmt(amount, amountDecimals(amount, unit))} ${unit}`;
    if (!confirm(T(rhythm === 'week' ? 'dosing.adoptConfirmWeek' : 'dosing.adoptConfirm', { name: productText(), component: c && form().components.length > 1 ? ` – ${c.name}` : '', amount: amountText }))) return;
    // above the manufacturer's limits: asked a second time, with the warning
    const warn = (lastResult.warnings || []).map(m => m.text).join('\n');
    if (warn && !confirm(T('additive.adoptAboveConfirm', { warning: warn }))) return;
    const before = JSON.parse(JSON.stringify(S.settings.dosings || []));
    const dosings = JSON.parse(JSON.stringify(before));
    const unitId = c?.weighed ? 'g' : { ml: 'ml', g: 'g', measuringScoop: 'scoops', drops: 'drops' }[c?.unit] || 'ml';   // in grams: noted in g
    let d = dosings.find(z => z.product === product().id && z.form === form().id);
    if (!d) {
      d = { agent: product().name, product: product().id, form: form().id, parts: form().components.map(k => ({ component: k.id, name: k.name, amount: null, unit: { ml: 'ml', g: 'g', measuringScoop: 'scoops', drops: 'drops' }[k.unit] || 'ml', rhythm })) };
      dosings.push(d);
    }
    let p = d.parts.find(z => z.component === c?.id) || (d.parts.length === 1 ? d.parts[0] : null);
    if (!p) { p = { component: c?.id ?? null, name: c?.name || product().name, amount: null, unit: unitId, rhythm }; d.parts.push(p); }
    Object.assign(p, { amount, unit: unitId, rhythm });
    try {
      S.settings = await putSettings({ ...S.settings, dosings }); S.overview.settings = S.settings;
      await api('dosing-note', { method: 'POST', body: { dosings: S.settings.dosings, previous: before } });
      S.measurements = await api('measurements'); hint(T(rhythm === 'week' ? 'dosing.adoptedAsWeekly' : 'dosing.adoptedAsDaily', { amount: amountText }));
    } catch (err) { hint(err.message); }
  };
  const g0 = (b, id) => b.closest('.seg')?.id === id;
  main.addEventListener('click', ev => {
    const b = ev.target.closest('button'); if (!b) return;
    if (b.id === 'd-record-once' && (lastResult?.kind === 'correction' || lastResult?.kind === 'additiveCorrection')) { once('dosing-note', recordOnce); return; }
    if (b.id === 'd-calendar' && (lastResult?.kind === 'correction' || lastResult?.kind === 'additiveCorrection')) { addToCalendar(); return; }
    if (b.closest('#d-rc-preset')) { applyPreset(b.dataset.v); return; }
    if (b.id === 'mix-reset') { const d = mixDefault(form().mix); $('#d-batch').value = d != null ? inputText(Math.round(d * 1000), 0) : ''; saveBatch.now(null, form().id); return; }
    if (b.id === 'd-adopt-daily' && (lastResult?.kind === 'consumption' || lastResult?.kind === 'guideline')) { once('dosing-note', adoptDaily); return; }
    if (b.dataset.amount != null && b.closest('.quick-amounts')) {
      const v = Number(b.dataset.amount); D.aamount[form().id] = v; const el = $('#d-aamount'); if (el) el.value = inputText(v, 2);
      save(dKey, D); calculate(); return;
    }
    if (g0(b, 'd-amode')) { readAll(); D.amode = b.dataset.v; save(dKey, D); refresh(); return; }
    if (g0(b, 'd-aparam')) { readAll(); additiveShow(b.dataset.v); save(dKey, D); refresh(); return; }
    if (b.id === 'd-apreset') { additivePrefill(); save(dKey, D); refresh(); hint(T('dosing.valuesFromMeasurements')); return; }
    const g = b.closest('.seg');
    if (g?.id === 'd-param') { readAll(); remember(); D.parameter = b.dataset.v; showValues(); sync(); fromDosing(); save(dKey, D); refresh(); }
    if (g?.id === 'd-form') chooseForm(b.dataset.v);
    if (g?.id === 'd-kind') { readAll(); D.kind = b.dataset.v; save(dKey, D); refresh(); }
    if (b.id === 'd-preset') { dosingPrefill(D); save(dKey, D); refresh(); hint(T('dosing.valuesFromMeasurements')); }
  });
  refresh();
}

// ---------- Salt ----------
function saltView(main) {
  const e = S.settings, lastDensity = S.measurements.find(m => m.density != null || m.salinity != null || m.relativeDensity != null);
  const defaults = { salt: e.defaultSalt, liters: e.waterChangeLiters, batch: e.batchLiters, withBatch: true, target: e.targetSalinity };
  // inputs per tank (code review 41): volume, batch and target come from the tank's settings
  const zKey = 'salt.' + TANK;
  const Z = Object.assign(defaults, loadLocal(zKey) || (TANK === S.tanks?.[0]?.id ? loadLocal('salt') : null) || {});
  // Ca, Mg, KH of the tank before the change (since 2026-11-29): entered or taken from the latest measurements, only for this visit
  Z.tank = {};
  const TANK_KEYS = [['calcium', 'common.calcium', 'mg/l', 0], ['magnesium', 'common.magnesium', 'mg/l', 0], ['kh', null, '°dKH', 1]];
  /** „465 → 466,6 mg/l (+1,6)“ with a value before, otherwise only the change „+1,9 mg/l“. */
  const signed = (v, d) => (v > 0 ? '+' : v < 0 ? '−' : '±') + fmt(Math.abs(v), d);
  const beforeAfter = (before, change, d, u) => before != null
    ? `${fmt(before, d - 1)} → ${fmt(before + change, d)} ${u} (${signed(change, d)})` : `${signed(change, d)} ${u}`;
  const latestTank = () => Object.fromEntries(TANK_KEYS.map(([k]) => { const m = S.measurements.find(x => x[k] != null); return [k, m ? { value: m[k], time: m.time } : null]; }));
  if (!S.salts.some(s => s.id === Z.salt)) Z.salt = S.salts.some(s => s.id === e.defaultSalt) ? e.defaultSalt : S.salts[0]?.id;   // e.g. after the new salt IDs (2026-11-20)
  // again after a newer measurement (code review 2026-12-24: the first reading stayed for good, shown as the newest measurement)
  if (Z.measurementKind == null || (Z.prefilledAt ?? 0) < (lastDensity?.time ?? 0)) {
    Z.prefilledAt = lastDensity?.time ?? 0;
    if (lastDensity?.density != null) Object.assign(Z, { measurementKind: 'density', reading: lastDensity.density, temperature: shownToCelsius(lastDensity.temperature) ?? 25 });   // measurements arrive in the shown unit (°F on imperial)
    else if (lastDensity?.salinity != null) Object.assign(Z, { measurementKind: 'salinity', reading: lastDensity.salinity, temperature: 25 });
    else if (lastDensity?.relativeDensity != null) Object.assign(Z, { measurementKind: 'relativeDensity', reading: lastDensity.relativeDensity, temperature: shownToCelsius(lastDensity.temperature) ?? 25 });
    else Object.assign(Z, { measurementKind: 'density', reading: 1.0233, temperature: 25 });
    Z.prefilled = Z.reading;
  }
  if (!S.salts.length) { main.innerHTML = `<h1>${T('salt.saltCalculator')}</h1><div class="errorcard">${T('salt.noSaltProfiles')}</div>`; return; }
  // unchanged apart from the rounding of the field
  const asPrefilled = () => Z.reading != null && Z.prefilled != null && Math.abs(Z.reading - Z.prefilled) < (Z.measurementKind === 'salinity' ? 0.0051 : 0.000051);
  const measurementField = () => Z.measurementKind === 'density' ? field('z-reading', T('salt.density'), Z.reading, 'kg/l', { decimals: 4, dotDecimal: true })
    : Z.measurementKind === 'relativeDensity' ? field('z-reading', T('salt.relativeDensity'), Z.reading, '', { decimals: 4, dotDecimal: true })
      : field('z-reading', T('common.salinity'), Z.reading, '‰', { decimals: 2 });
  const build = () => {
    const s = S.salts.find(x => x.id === Z.salt);
    main.innerHTML = `<h1>${T('salt.saltCalculator')} ${helpLink('salt')}</h1><p class="subtitle">${esc(e.tankName)} · ${T('common.litresEffective', { v: waterVolume(e.volume) })}</p>
      <div class="card"><div class="fields">
        <div class="field wide stack"><label for="z-salt">${T('common.salt')}</label><div class="salt-choice"><button type="button" class="agent-pick" id="z-salt" aria-haspopup="true"><span>${esc(saltLabel(s))}</span><span class="agent-chevron" aria-hidden="true">▾</span></button>
        <div class="salt-tools"><button type="button" class="button icon-only" id="z-salt-edit" ${iconLabel(T('salt.editSalt'))}>${icon('edit')}</button><button type="button" class="button icon-only" id="z-salt-copy" ${iconLabel(T('salt.copySalt'))}>${icon('copy')}</button><button type="button" class="button icon-only" id="z-salt-new" ${iconLabel(T('salt.newSalt'))}>${icon('plus')}</button><button type="button" class="button icon-only" id="z-salt-delete" ${iconLabel(T('salt.deleteSalt'))}>${icon('trash')}</button></div></div>
        <div class="row" style="margin:8px 0 0">${seg('z-dataset', DATA_SETS(), e.saltDataSet || 'manufacturer')}</div>
        <div class="info">${saltDataInfo(saltData(s))}${s.comment ? '<br>' + esc(s.comment) : ''}</div></div>
        ${field('z-target', T('common.targetSalinity'), Z.target, '‰', { decimals: 2 })}</div>
        <h3 class="subhead">${T('salt.tankValues')}</h3>
        <div class="fields">${TANK_KEYS.map(([k, name, u, d]) => field('z-tank-' + k, name ? T(name) : 'KH', Z.tank[k], u, { decimals: d + 1 })).join('')}</div>
        <div class="row take-latest">${(() => {
          const l = latestTank(), have = TANK_KEYS.filter(([k]) => l[k]);
          return have.length ? `<button type="button" class="button" id="z-take-latest">${T('dosing.takeFromMeasurements')}</button>
            <span class="muted small">${T('salt.latestValues', { values: have.map(([k, name, u, d]) => `${name ? T(name) : 'KH'} ${fmt(l[k].value, d)} ${u} (${date(l[k].time)})`).join(' · ') })}</span>`
            : `<span class="muted small">${T('salt.noLatestValues')}</span>`;
        })()}</div>
        <p class="muted small">${T('salt.tankValuesHint')}</p></div>
      <div class="columns equal-height salt-columns">
        <div class="card"><h2>${T('salt.mixFreshSaltWater')}</h2><div class="inputarea"><div class="fields">
          ${field('z-liters', T('common.waterChangeVolume'), toShown(Z.liters, 'volume'), VOLUME_UNIT, { decimals: volumeDecimals(1) })}
          <label class="switch field wide"><input type="checkbox" id="z-withBatch" ${Z.withBatch ? 'checked' : ''}> ${T('salt.mixSmallerContainer')}</label>
          ${Z.withBatch ? field('z-batch', T('salt.batchInContainer'), toShown(Z.batch, 'volume'), VOLUME_UNIT, { decimals: volumeDecimals(1) }) : ''}
          <label class="switch field wide"><input type="checkbox" id="z-adjust" ${Z.adjustTank ? 'checked' : ''}> ${T('salt.adjustTank')}</label></div>
          ${Z.adjustTank ? `<p class="muted small">${T('salt.adjustTankHint', { v: waterVolume(e.volume) })}</p>` : ''}</div>
          <div class="result" id="z-fresh"></div></div>
        <div class="card"><h2>${T('salt.correctSalinity')}</h2><div class="inputarea">
          <div class="row">${seg('z-measkind', [['density', T('salt.density')], ['relativeDensity', T('salt.relDensity')], ['salinity', T('common.salinity')]], Z.measurementKind)}</div>
          <div class="fields">${measurementField()}${Z.measurementKind !== 'salinity' ? field('z-temperature', T('salt.temperature'), celsiusToShown(Z.temperature), TEMPERATURE_UNIT, { decimals: 1 }) : ''}</div>
          ${lastDensity ? `<p class="muted small" id="z-prefilled" ${asPrefilled() ? '' : 'hidden'}>${T('salt.prefilledFrom', { date: date(lastDensity.time) })}</p>` : ''}</div>
          <div class="result" id="z-corr"></div></div>
      </div>
      <details class="card"><summary>${T('salt.basisCalculation')}</summary><ul>
        <li>${T('salt.amountPerLitreBasis')}</li>
        <li>${T('salt.densitySalinityBasis')}</li>
        <li>${T('salt.maxChangePerDay', { value: fmt(e.maxSalinityPerDay, 1) })}</li></ul></details>`;
  };
  const readAll = () => {
    for (const k of ['target', 'liters', 'batch', 'reading', 'temperature']) { const el = $('#z-' + k); if (el) Z[k] = k === 'temperature' ? backToCelsius(readValue('z-' + k), Z[k]) : ['liters', 'batch'].includes(k) ? fromShown(readValue('z-' + k), Z[k], 'volume') : readValue('z-' + k); }
    for (const [k] of TANK_KEYS) { const el = $('#z-tank-' + k); if (el) { const v = readValue('z-tank-' + k); if (v != null) Z.tank[k] = v; else delete Z.tank[k]; } }
    const { tank, ...keep } = Z; save(zKey, keep);
    $('#z-prefilled')?.toggleAttribute('hidden', !asPrefilled());   // typed over: no longer the measurement
  };
  // last results, for recording them as a note (since 2026-11-29)
  // (each with the inputs it was calculated from, so a note never mixes newer inputs with an older result)
  let lastFresh = null, lastCorr = null, recording = false;
  const recordButton = (id, text) => `<div class="actions record-actions"><button type="button" class="button" id="${id}" ${iconLabel(text)}>${icon('notes')}${phoneText(text, T('salt.record'))}</button></div>`;
  /** Lines „Calcium im Becken 465 → 466,9 mg/l (+1,9)“ for the values that change. */
  const tankLines = (before, change) => [['calcium', 1, 'mg/l', T('common.calcium')], ['magnesium', 1, 'mg/l', T('common.magnesium')], ['kh', 2, '°dKH', 'KH']]
    .filter(([k]) => change?.[k] != null).map(([k, d, u, n]) => `${T('salt.inTank', { name: n })} ${beforeAfter(before?.[k], change[k], d, u)}`);
  /** Sends the note; the button stays disabled while the request runs, so a second tap does not record it twice. */
  const recordNote = async (button, kind, lines) => {
    if (recording) return;
    recording = true; button.disabled = true;
    try { await api('salt-note', { method: 'POST', body: { kind, lines } }); S.measurements = await api('measurements'); hint(T('salt.noteRecorded')); }
    catch (err) { hint(err.message); }
    finally { recording = false; button.disabled = false; }
  };
  /** Litres without „,0“ when whole: „80 l“, „11,5 l“ (gallons with one decimal). */
  const litres = v => IMPERIAL ? waterVolume(v, 1) : `${fmt(v, Math.abs(v - Math.round(v)) < 0.05 ? 0 : 1)} l`;
  const recordWaterChange = button => {
    const { x, salt, liters, target } = lastFresh;
    const lines = [T('salt.noteFresh', { liters: litres(liters), grams: saltGrams(x.grams), salt, salinity: fmt(x.freshSalinity ?? target, 1) })];
    if (x.salinityInBatch != null) lines.push(T('salt.noteBatch', { batch: litres(liters - x.roTopUp), batchSalinity: fmt(x.salinityInBatch, 1), ro: litres(x.roTopUp) }));
    if (x.freshSalinity != null) lines.push(T('salt.noteTankSalinity', { from: fmt(x.tankSalinityBefore, 2), to: fmt(x.tankSalinityAfter, 2) }));
    recordNote(button, 'waterChange', lines.concat(tankLines(x.tankValues, x.tankChange)));
  };
  const recordSalinity = button => {
    const { r, salt, target, tank } = lastCorr, x = r.result.correction, lines = [];
    if (x.addSalt) {
      const a = x.addSalt, spread = a.days > 1 ? T('dosing.onceSpread', { days: a.days, amount: saltGrams(a.gramsPerDay) }) : '';
      lines.push(T('salt.noteAddSalt', { grams: saltGrams(a.grams), salt, spread }));
    } else if (x.roExchange) {
      const a = x.roExchange, spread = a.days > 1 ? T('dosing.onceSpread', { days: a.days, amount: waterVolume(a.litersPerDay, 1) }) : '';
      lines.push(T('salt.noteRoExchange', { liters: litres(a.liters), spread }));
    }
    lines.push(T('salt.noteTankSalinity', { from: fmt(r.salinityActual, 2), to: fmt(target, 2) }));
    recordNote(button, 'salinity', lines.concat(x.addSalt ? tankLines(tank, x.addSalt.entry) : []));
  };
  let saltRun = 0;   // only the newest calculation is shown (since 2026-12-06)
  const calculate = debounce(async () => {
    const run = ++saltRun, f = $('#z-fresh'), k = $('#z-corr'); if (!f) return;
    lastFresh = lastCorr = null;
    // each box shows its own error (code review 49: an error of the fresh water appeared under the correction)
    try {
      if (Z.liters != null && Z.target != null) {
        const body = { salt: Z.salt, dataSet: e.saltDataSet, liters: Z.liters, targetSalinity: Z.target, batchLiters: Z.withBatch ? Z.batch : null, tankValues: { ...Z.tank } };
        // water change that also adjusts the tank (since 2026-11-29): reading of the correction box
        if (Z.adjustTank && Z.reading != null) Object.assign(body, { adjustTank: true, temperature: Z.temperature ?? 25, [Z.measurementKind]: Z.reading });
        const r = await api('calculate/fresh-water', { method: 'POST', body });
        if (run !== saltRun) return;   // a newer calculation started meanwhile
        if (r.error) f.innerHTML = messages([{ level: 'danger', text: r.error }]);
        else {
          const x = r.result, names = { calcium: T('common.calcium'), magnesium: T('common.magnesium'), kh: 'KH' };
          // effect on the tank: salinity and Ca, Mg, KH before → after (values given only)
          const P = [['calcium', 1, 'mg/l'], ['magnesium', 1, 'mg/l'], ['kh', 2, '°dKH']].filter(([k]) => x.tankChange?.[k] != null);
          const tank = (x.freshSalinity != null ? `<dt>${T('salt.tankBeforeAfter')}</dt><dd class="nowrap">${fmt(x.tankSalinityBefore, 2)} → ${fmt(x.tankSalinityAfter, 2)} ‰</dd>` : '')
            + P.map(([k, d, u]) => `<dt>${T('salt.inTank', { name: names[k] })}</dt><dd class="nowrap">${beforeAfter(x.tankValues[k], x.tankChange[k], d, u)}</dd>`).join('');
          // values of the container and the fresh water, folded by default (since 2026-11-29)
          const container = (x.freshSalinity != null ? `<dt>${T('salt.freshWaterSalinity')}</dt><dd>${fmt(x.freshSalinity, 1)} ‰</dd>` : '')
            + (x.salinityInBatch != null ? `<dt>${T('salt.inContainer')}</dt><dd>${fmt(x.salinityInBatch, 1)} ‰</dd><dt>${T('salt.roWaterToAdd')}</dt><dd>${waterVolume(x.roTopUp, 1)}</dd>` : '')
            + `<dt>${T('salt.inFreshWater', { name: T('common.calcium') })}</dt><dd>${fmt(x.values.calcium, 0)} mg/l</dd><dt>${T('salt.inFreshWater', { name: T('common.magnesium') })}</dt><dd>${fmt(x.values.magnesium, 0)} mg/l</dd><dt>${T('salt.inFreshWater', { name: 'KH' })}</dt><dd>${fmt(x.values.kh, 1)} °dKH</dd>`;
          f.innerHTML = `<div class="large">${fmt(x.grams, 0)}<span class="unit">${saltUnit(x.grams)} ${esc(r.salt.name)}</span></div>
            ${tank ? `<dl class="list values-right">${tank}</dl>` : ''}
            <details class="container-values" ${loadLocal('saltContainerOpen') ? 'open' : ''}><summary>${T('salt.containerValues')}</summary><dl class="list values-right">${container}</dl></details>
            ${messages(x.messages.filter(m => m.level !== 'info'))}${recordButton('z-record-fresh', T('salt.recordWaterChange'))}`;
          lastFresh = { x, salt: r.salt.name, liters: body.liters, target: body.targetSalinity };
          f.querySelector('.container-values').addEventListener('toggle', ev => save('saltContainerOpen', ev.target.open));
        }
      } else f.innerHTML = `<span class="muted">${T('salt.enterVolumeAndTarget')}</span>`;
    } catch (err) { f.innerHTML = messages([{ level: 'danger', text: err.message }]); }
    try {
      if (Z.reading != null && Z.target != null) {
        const body = { salt: Z.salt, dataSet: e.saltDataSet, targetSalinity: Z.target, temperature: Z.temperature ?? 25 }; body[Z.measurementKind] = Z.reading;
        const r = await api('calculate/salt-correction', { method: 'POST', body });
        if (run !== saltRun) return;   // a newer calculation started meanwhile
        if (r.error) { k.innerHTML = messages([{ level: 'danger', text: r.error }]); return; }
        const x = r.result.correction, head = `<dl class="list"><dt>${T('salt.salinityInTank')}</dt><dd>${fmt(r.salinityActual, 2)} ‰</dd></dl>`;
        let mainPart = '';
        if (x.addSalt) { const a = x.addSalt; mainPart = `<div class="large">${fmt(a.grams, 0)}<span class="unit">${T('salt.gramsSaltToAdd', { unit: saltUnit(a.grams) })}</span></div><dl class="list values-right">${a.days > 1 ? `<dt>${T('common.spread')}</dt><dd>${T('common.daysEach', { n: a.days, amount: saltGrams(a.gramsPerDay) })}</dd>` : ''}${[[T('common.calcium'), a.entry.calcium, 1, 'mg/l', 'calcium'], [T('common.magnesium'), a.entry.magnesium, 1, 'mg/l', 'magnesium'], ['KH', a.entry.kh, 2, '°dKH', 'kh']].filter(([, v]) => v != null).map(([n, v, d, u, k]) => `<dt>${T('salt.inTank', { name: n })}</dt><dd class="nowrap">${beforeAfter(Z.tank[k], v, d, u)}</dd>`).join('')}</dl>`; }
        else if (x.roExchange) { const a = x.roExchange; mainPart = `<div class="large">${fmt(toShown(a.liters, 'volume'), volumeDecimals(1))}<span class="unit">${T('salt.tankWaterToReplace', { unit: VOLUME_UNIT })}</span></div>${a.days > 1 ? `<dl class="list"><dt>${T('common.spread')}</dt><dd>${T('common.daysEach', { n: a.days, amount: waterVolume(a.litersPerDay, 1) })}</dd></dl>` : ''}`; }
        if (mainPart) lastCorr = { r, salt: r.salt?.name ?? S.salts.find(s => s.id === Z.salt)?.name ?? '', target: body.targetSalinity, tank: { ...Z.tank } };
        k.innerHTML = mainPart + head + messages(r.result.messages) + (mainPart ? recordButton('z-record-corr', T('salt.recordSalinity')) : '');
      } else k.innerHTML = `<span class="muted">${T('salt.enterMeasuredValue')}</span>`;
    } catch (err) { k.innerHTML = messages([{ level: 'danger', text: err.message }]); }
  });
  const refresh = () => { build(); calculate.now(); };
  main.addEventListener('input', ev => { if (ev.target.matches('input.num')) { readAll(); calculate(); } });
  main.addEventListener('change', ev => {
    if (ev.target.id === 'z-withBatch') { readAll(); Z.withBatch = ev.target.checked; save(zKey, Z); refresh(); }
    if (ev.target.id === 'z-adjust') { readAll(); Z.adjustTank = ev.target.checked; save(zKey, Z); refresh(); }
  });
  main.addEventListener('click', async ev => {
    const saltPick = ev.target.closest('#z-salt');
    if (saltPick) { openAgentMenu(saltPick, Z.salt, id => { Z.salt = id; save(zKey, Z); refresh(); }, S.salts.map(x => ({ id: x.id, name: saltLabel(x), values: saltValues(x) })), { fullWidth: true }); return; }
    // Salts are edited here (since 2026-12-02; before in Settings → Salts): edit, copy, new, delete
    const pick = id => { Z.salt = id; save(zKey, Z); refresh(); };
    const current = S.salts.find(x => x.id === Z.salt);
    if (ev.target.closest('#z-salt-edit') && current) { editSalt(current, pick); return; }
    if (ev.target.closest('#z-salt-copy') && current) { editSalt(saltCopy(current), pick); return; }
    if (ev.target.closest('#z-salt-new')) { editSalt(null, pick); return; }
    if (ev.target.closest('#z-salt-delete') && current) {
      if (current.id === e.defaultSalt) { hint(T('settings.saltUsedForWaterChange')); return; }
      if (S.salts.length < 2 || !confirm(T('settings.deleteSaltConfirm', { name: current.name }))) return;
      try { await api(`salts/${encodeURIComponent(current.id)}`, { method: 'DELETE' }); S.salts = await api('salts'); hint(T('common.deleted')); }
      catch (err) { hint(err.message); return; }
      pick(S.salts.some(x => x.id === e.defaultSalt) ? e.defaultSalt : S.salts[0].id); return;
    }
    const ds = ev.target.closest('#z-dataset button');
    if (ds) {   // Data set for all calculations (setting, applies on all devices)
      try { S.settings = await putSettings({ ...S.settings, saltDataSet: ds.dataset.v }); S.overview.settings = S.settings; Object.assign(e, S.settings); }
      catch (err) { hint(err.message); }
      refresh(); return;
    }
    { const b = ev.target.closest('#z-record-fresh'); if (b && lastFresh) { recordWaterChange(b); return; } }
    { const b = ev.target.closest('#z-record-corr'); if (b && lastCorr) { recordSalinity(b); return; } }
    if (ev.target.closest('#z-take-latest')) {   // tank values from the latest measurements (each value its own latest)
      readAll(); const l = latestTank(); for (const [k] of TANK_KEYS) if (l[k]) Z.tank[k] = l[k].value; refresh(); return;
    }
    const b = ev.target.closest('#z-measkind button'); if (!b) return;
    readAll();
    const old = Z.measurementKind; Z.measurementKind = b.dataset.v;
    if (old !== Z.measurementKind) Z.reading = Z.measurementKind === 'salinity' ? 35 : Z.measurementKind === 'density' ? 1.0233 : 1.0264;
    save(zKey, Z); refresh();
  });
  refresh();
}

// ---------- Settings ----------
const HELP_BUTTON = cssClass => `<button type="button" class="help-button ${cssClass}" data-help="deduction" aria-label="${T('settings.helpDeductionLabel')}" title="${T('settings.helpDeduction')}">i</button>`;
/** Help text on the deduction (Settings → Tank). Research 2026-11-13, sources are given in the text:
 *  - Density of aragonite 2.93–2.95 g/cm³ (Handbook of Mineralogy, webmineral) → solid 0.34 l/kg (derived).
 *  - Displacement of reef rock 0.35–0.55 l/kg (derived: lower bound solid; upper bound forum values Reef Central
 *    130–140 lb/ft³ or 155 lb ≈ 10 gal). Pore water counts as system water.
 *  - Usual amount of rock 0.75–1.5 lb/gal ≈ 9–18 kg/100 l (Bulk Reef Supply; Reef Builders 2015) → 3–10 % (derived).
 *  - Bulk density of aragonite sand 1.36–1.54 kg/l (Bulk Reef Supply, CaribSea table) → about 50 % pores, 1 cm of sand on 1 m²
 *    ≈ 5 l solid (derived).
 *  - Gross/net through glass and overflow about 15 % (Reef Builders 2020); salt method ±2 % (Reef Builders 2020, Fish Geeks).
 *  - Equipment: skimmer and pump housings are filled with system water inside; heater rod 300 W (Eheim, Ø 36 mm,
 *    length 496 mm) ≈ 0.5 l (derived).
 *  - Salt method: g salt per ‰ from the salt profile (Coral Pro 38.2 g/l for 35 ‰ per the Red Sea manual → about 1.09 g/l per ‰).
 *  - When in doubt, deduct more: smaller volume → smaller dose (the more cautious direction). */
// One text per language (Italian and English translated by meaning, same sources); chosen by LANGUAGE.
const HELP_DEDUCTION_TEXTS = { de: `
  <p>Der Abzug schätzt, wie viel Wasser in diesem Teil <b>durch festes Material verdrängt</b> wird. Wasser in den Poren von Gestein und Sand gehört zum Systemwasser – es tauscht sich mit dem Becken aus. Abgezogen wird also nur das Material selbst, nicht das äußere Volumen der Steine.</p>
  <h3>Richtwerte je Bereich</h3>
  <table><thead><tr><th>Bereich</th><th>Abzug</th><th>Begründung</th></tr></thead><tbody>
    <tr><td>Schaubecken mit Riffaufbau und Sand</td><td>5–10 %</td><td>Üblich sind 9–18 kg Gestein je 100 l; 1 kg verdrängt 0,35–0,55 l. Sand kommt mit etwa 0,5 % je cm Sandbett dazu.</td></tr>
    <tr><td>Filterkammer mit Gestein, Bruch oder Keramik</td><td>25–35 %</td><td>Bezogen auf den gefüllten Teil: Schüttungen sind etwa zur Hälfte Hohlraum, das Material selbst ist porös.</td></tr>
    <tr><td>Filterkammer mit Schwamm oder Watte</td><td>0–5 %</td><td>Besteht fast nur aus Wasser.</td></tr>
    <tr><td>Pumpen- und Technikkammer</td><td>5–15 %</td><td>Abschäumer, Pumpe und Heizer verdrängen zusammen meist nur 2–5 l, weil ihre Gehäuse innen mit Beckenwasser gefüllt sind.</td></tr>
    <tr><td>Leere Kammer (Rücklauf, Nachfüllung)</td><td>0 %</td><td>Nichts verdrängt Wasser.</td></tr>
  </tbody></table>
  <h3>Selbst ausrechnen</h3>
  <ul>
    <li><b>Gestein:</b> Gewicht in kg × 0,35 bis 0,55 = verdrängte Liter. Beispiel: 60 kg → 21 bis 33 l. (Aragonit hat 2,93 g/cm³, daher mindestens 0,34 l je kg.)</li>
    <li><b>Sand:</b> 1 cm Sandbett auf 1 m² Bodenfläche verdrängt etwa 5 l (Schüttdichte rund 1,4 kg/l, etwa die Hälfte sind Poren).</li>
    <li><b>Technik:</b> Ein 300-W-Heizstab verdrängt etwa 0,5 l, ein Abschäumer meist nur wenige Liter (Wände, Pumpe, Luft im Reaktor).</li>
    <li><b>Abzug in %</b> = verdrängte Liter ÷ Brutto-Volumen dieses Teils × 100.</li>
  </ul>
  <h3>Oft wichtiger als der Abzug</h3>
  <ul>
    <li>Mit dem <b>Wasserstand im Betrieb</b> rechnen, nicht mit der Beckenhöhe, und bei Außenmaßen die Wandstärke angeben. Glas, Überlauf und Füllhöhe machen oft mehr aus als die Einrichtung (in einem Beispiel von Reef Builders rund 15 %).</li>
  </ul>
  <h3>Genau messen statt schätzen</h3>
  <ul>
    <li><b>Mit Salz (ca. ±2 %):</b> Salinität mit einer Leitwert-Sonde messen, eine gewogene Menge Salz gelöst zugeben (z. B. so viel, dass die Salinität um etwa 1 ‰ steigt), gut durchmischen lassen und erneut messen. Volumen in l ≈ Gramm Salz ÷ (Anstieg in ‰ × Gramm Salz je Liter für 1 ‰). Den letzten Wert liefert das Salzprofil: Red Sea Coral Pro braucht laut Hersteller 38,2 g/l für 35 ‰, also etwa 1,09 g/l je ‰. Das Ergebnis als Wassermenge eintragen.</li>
    <li><b>Mit Magnesium (nur grob, ca. ±20 %):</b> Volumen ≈ dosierte mg Magnesium ÷ gemessener Anstieg in mg/l. Ungenau, weil Heimtests nur auf etwa ±20 mg/l genau sind.</li>
  </ul>
  <h3>Bei Unsicherheit</h3>
  <p>Eher <b>etwas mehr</b> abziehen als zu wenig: Ein kleineres Volumen ergibt kleinere Dosiermengen – das ist die vorsichtigere Richtung. Alle Pauschalen sind Schätzungen mit etwa ±5 Prozentpunkten.</p>
  <p class="sources">Quellen: Dichte Aragonit – <a href="https://www.handbookofmineralogy.org/pdfs/aragonite.pdf" target="_blank" rel="noopener">Handbook of Mineralogy</a>, <a href="http://webmineral.com/data/Aragonite.shtml" target="_blank" rel="noopener">webmineral</a>; Gesteinsmenge – <a href="https://www.bulkreefsupply.com/marco-reef-saver-dry-aquarium-live-rock.html" target="_blank" rel="noopener">Bulk Reef Supply</a>, <a href="https://reefbuilders.com/2015/08/21/how-much-live-rock-do-you-really-need" target="_blank" rel="noopener">Reef Builders 2015</a>; Sand – <a href="https://www.bulkreefsupply.com/natural-reef-arag-alive-live-sand-caribsea.html" target="_blank" rel="noopener">Bulk Reef Supply (CaribSea)</a>; Salzmethode und Glas/Überlauf – <a href="https://reefbuilders.com/2020/11/05/measuring-actual-tank-volume-using-pre-measured-salt-mix" target="_blank" rel="noopener">Reef Builders 2020</a>, <a href="https://fishgeeks.com/?p=17368" target="_blank" rel="noopener">Fish Geeks</a>; Heizstab – <a href="https://eheim.com/ca_CA/detail/01909d3654d17116a26bb57e02d905b8" target="_blank" rel="noopener">Eheim</a>. Verdrängung je kg Gestein und die Prozent-Richtwerte sind daraus abgeleitet (keine Herstellerangabe).</p>`,
  it: `
  <p>La detrazione stima quanta acqua viene <b>spostata da materiale solido</b> in questa parte. L'acqua nei pori di rocce e sabbia fa parte dell'acqua di sistema – si scambia con la vasca. Si detrae quindi solo il materiale stesso, non il volume esterno delle rocce.</p>
  <h3>Valori indicativi per zona</h3>
  <table><thead><tr><th>Zona</th><th>Detrazione</th><th>Motivazione</th></tr></thead><tbody>
    <tr><td>Vasca espositiva con rocce e sabbia</td><td>5–10 %</td><td>Di solito 9–18 kg di roccia ogni 100 l; 1 kg sposta 0,35–0,55 l. La sabbia aggiunge circa lo 0,5 % per ogni cm di fondo.</td></tr>
    <tr><td>Camera filtro con rocce, frammenti o ceramica</td><td>25–35 %</td><td>Riferito alla parte riempita: i materiali sfusi sono vuoti per circa la metà e il materiale stesso è poroso.</td></tr>
    <tr><td>Camera filtro con spugna o lana</td><td>0–5 %</td><td>È fatta quasi solo di acqua.</td></tr>
    <tr><td>Camera pompe e tecnica</td><td>5–15 %</td><td>Schiumatoio, pompa e riscaldatore insieme spostano di solito solo 2–5 l, perché i loro corpi sono pieni d'acqua della vasca.</td></tr>
    <tr><td>Camera vuota (risalita, rabbocco)</td><td>0 %</td><td>Nulla sposta acqua.</td></tr>
  </tbody></table>
  <h3>Calcolarla da sé</h3>
  <ul>
    <li><b>Rocce:</b> peso in kg × da 0,35 a 0,55 = litri spostati. Esempio: 60 kg → da 21 a 33 l. (L'aragonite ha 2,93 g/cm³, quindi almeno 0,34 l per kg.)</li>
    <li><b>Sabbia:</b> 1 cm di fondo su 1 m² di superficie sposta circa 5 l (densità apparente circa 1,4 kg/l, circa metà sono pori).</li>
    <li><b>Tecnica:</b> un riscaldatore da 300 W sposta circa 0,5 l, uno schiumatoio di solito solo pochi litri (pareti, pompa, aria nel reattore).</li>
    <li><b>Detrazione in %</b> = litri spostati ÷ volume lordo di questa parte × 100.</li>
  </ul>
  <h3>Spesso conta più della detrazione</h3>
  <ul>
    <li>Calcolare con il <b>livello dell'acqua in esercizio</b>, non con l'altezza della vasca, e con le misure esterne indicare lo spessore delle pareti. Vetro, troppopieno e altezza di riempimento spesso pesano più dell'allestimento (in un esempio di Reef Builders circa il 15 %).</li>
  </ul>
  <h3>Misurare invece di stimare</h3>
  <ul>
    <li><b>Con il sale (ca. ±2 %):</b> misurare la salinità con una sonda di conducibilità, aggiungere una quantità pesata di sale già disciolto (ad es. quanto basta ad alzare la salinità di circa 1 ‰), lasciar miscelare bene e misurare di nuovo. Volume in l ≈ grammi di sale ÷ (aumento in ‰ × grammi di sale per litro per 1 ‰). L'ultimo valore viene dal profilo del sale: Red Sea Coral Pro secondo il produttore richiede 38,2 g/l per 35 ‰, quindi circa 1,09 g/l per ‰. Inserire il risultato come quantità d'acqua.</li>
    <li><b>Con il magnesio (solo indicativo, ca. ±20 %):</b> volume ≈ mg di magnesio dosati ÷ aumento misurato in mg/l. Impreciso, perché i test domestici sono precisi solo a circa ±20 mg/l.</li>
  </ul>
  <h3>In caso di dubbio</h3>
  <p>Meglio detrarre <b>un po' di più</b> che troppo poco: un volume minore dà dosi minori – è la direzione più prudente. Tutti i valori forfettari sono stime con un margine di circa ±5 punti percentuali.</p>
  <p class="sources">Fonti: densità dell'aragonite – <a href="https://www.handbookofmineralogy.org/pdfs/aragonite.pdf" target="_blank" rel="noopener">Handbook of Mineralogy</a>, <a href="http://webmineral.com/data/Aragonite.shtml" target="_blank" rel="noopener">webmineral</a>; quantità di roccia – <a href="https://www.bulkreefsupply.com/marco-reef-saver-dry-aquarium-live-rock.html" target="_blank" rel="noopener">Bulk Reef Supply</a>, <a href="https://reefbuilders.com/2015/08/21/how-much-live-rock-do-you-really-need" target="_blank" rel="noopener">Reef Builders 2015</a>; sabbia – <a href="https://www.bulkreefsupply.com/natural-reef-arag-alive-live-sand-caribsea.html" target="_blank" rel="noopener">Bulk Reef Supply (CaribSea)</a>; metodo del sale e vetro/troppopieno – <a href="https://reefbuilders.com/2020/11/05/measuring-actual-tank-volume-using-pre-measured-salt-mix" target="_blank" rel="noopener">Reef Builders 2020</a>, <a href="https://fishgeeks.com/?p=17368" target="_blank" rel="noopener">Fish Geeks</a>; riscaldatore – <a href="https://eheim.com/ca_CA/detail/01909d3654d17116a26bb57e02d905b8" target="_blank" rel="noopener">Eheim</a>. Lo spostamento per kg di roccia e le percentuali indicative sono derivati da queste fonti (non sono dati del produttore).</p>`,
  en: `
  <p>The deduction estimates how much water in this part is <b>displaced by solid material</b>. Water in the pores of rock and sand counts as system water – it exchanges with the tank. So only the material itself is deducted, not the outer volume of the rocks.</p>
  <h3>Guide values by area</h3>
  <table><thead><tr><th>Area</th><th>Deduction</th><th>Reason</th></tr></thead><tbody>
    <tr><td>Display tank with rockwork and sand</td><td>5–10%</td><td>Typically 9–18 kg of rock per 100 l; 1 kg displaces 0.35–0.55 l. Sand adds about 0.5% per cm of sand bed.</td></tr>
    <tr><td>Filter chamber with rock, rubble or ceramics</td><td>25–35%</td><td>Relative to the filled part: loose media are about half empty space, and the material itself is porous.</td></tr>
    <tr><td>Filter chamber with sponge or floss</td><td>0–5%</td><td>Consists almost entirely of water.</td></tr>
    <tr><td>Pump and equipment chamber</td><td>5–15%</td><td>Skimmer, pump and heater together usually displace only 2–5 l, because their housings are filled with tank water.</td></tr>
    <tr><td>Empty chamber (return, top-off)</td><td>0%</td><td>Nothing displaces water.</td></tr>
  </tbody></table>
  <h3>Working it out yourself</h3>
  <ul>
    <li><b>Rock:</b> weight in kg × 0.35 to 0.55 = litres displaced. Example: 60 kg → 21 to 33 l. (Aragonite has a density of 2.93 g/cm³, so at least 0.34 l per kg.)</li>
    <li><b>Sand:</b> 1 cm of sand bed on 1 m² of floor area displaces about 5 l (bulk density around 1.4 kg/l, roughly half is pore space).</li>
    <li><b>Equipment:</b> a 300 W heater displaces about 0.5 l, a skimmer usually only a few litres (walls, pump, air in the reactor).</li>
    <li><b>Deduction in %</b> = litres displaced ÷ gross volume of this part × 100.</li>
  </ul>
  <h3>Often more important than the deduction</h3>
  <ul>
    <li>Use the <b>water level in operation</b>, not the tank height, and enter the wall thickness when using external dimensions. Glass, overflow and fill height often matter more than the aquascape (around 15% in an example from Reef Builders).</li>
  </ul>
  <h3>Measuring instead of estimating</h3>
  <ul>
    <li><b>With salt (approx. ±2%):</b> measure the salinity with a conductivity probe, add a weighed amount of dissolved salt (e.g. enough to raise the salinity by about 1 ‰), let it mix thoroughly and measure again. Volume in l ≈ grams of salt ÷ (rise in ‰ × grams of salt per litre for 1 ‰). The last value comes from the salt profile: Red Sea Coral Pro needs 38.2 g/l for 35 ‰ according to the manufacturer, i.e. about 1.09 g/l per ‰. Enter the result as the water volume.</li>
    <li><b>With magnesium (rough only, approx. ±20%):</b> volume ≈ mg of magnesium dosed ÷ measured rise in mg/l. Imprecise, because home tests are only accurate to about ±20 mg/l.</li>
  </ul>
  <h3>If in doubt</h3>
  <p>Deduct <b>a little more</b> rather than too little: a smaller volume gives smaller doses – the more cautious direction. All flat rates are estimates with a margin of about ±5 percentage points.</p>
  <p class="sources">Sources: density of aragonite – <a href="https://www.handbookofmineralogy.org/pdfs/aragonite.pdf" target="_blank" rel="noopener">Handbook of Mineralogy</a>, <a href="http://webmineral.com/data/Aragonite.shtml" target="_blank" rel="noopener">webmineral</a>; amount of rock – <a href="https://www.bulkreefsupply.com/marco-reef-saver-dry-aquarium-live-rock.html" target="_blank" rel="noopener">Bulk Reef Supply</a>, <a href="https://reefbuilders.com/2015/08/21/how-much-live-rock-do-you-really-need" target="_blank" rel="noopener">Reef Builders 2015</a>; sand – <a href="https://www.bulkreefsupply.com/natural-reef-arag-alive-live-sand-caribsea.html" target="_blank" rel="noopener">Bulk Reef Supply (CaribSea)</a>; salt method and glass/overflow – <a href="https://reefbuilders.com/2020/11/05/measuring-actual-tank-volume-using-pre-measured-salt-mix" target="_blank" rel="noopener">Reef Builders 2020</a>, <a href="https://fishgeeks.com/?p=17368" target="_blank" rel="noopener">Fish Geeks</a>; heater – <a href="https://eheim.com/ca_CA/detail/01909d3654d17116a26bb57e02d905b8" target="_blank" rel="noopener">Eheim</a>. The displacement per kg of rock and the percentage guide values are derived from these (not manufacturer data).</p>`,
};
const HELP_DEDUCTION = HELP_DEDUCTION_TEXTS[LANGUAGE] || HELP_DEDUCTION_TEXTS.de;

/** Help popup (native <dialog>: Esc and ✕ close it, so does a tap outside the window; focus stays in the dialog). */
function showHelp(title, html) {
  let d = $('#help');
  if (!d) {
    d = document.createElement('dialog'); d.id = 'help'; d.className = 'help'; d.setAttribute('aria-labelledby', 'help-title');
    document.body.append(d);
    d.addEventListener('click', ev => { if (ev.target === d || ev.target.closest('[data-close]')) d.close(); });
  }
  d.innerHTML = `<div class="help-content"><div class="help-head"><h2 id="help-title">${esc(title)}</h2><button type="button" class="button help-close" data-close aria-label="${T('settings.closeHelp')}" title="${T('settings.closeHelp')}">✕</button></div>${html}</div>`;
  d.showModal();
  d.querySelector('.help-content').scrollTop = 0;
  d.querySelector('[data-close]').focus();
}

/** „Add to calendar“ (since 2026-12-16): first day, time and alert, then the server sends a calendar file (api/calendar.ics) that
 *  the device opens with its calendar (iOS: „Add all“). `params` are the texts and the repetition, built in the app's language. */
async function calendarDialog(heading, summary, params, done) {
  // a connected CalDAV calendar (since 2026-12-16): the server writes the entries there; the file stays as the other way
  const cal = await api('caldav').catch(() => null), connected = cal?.connected;
  let d = $('#calendar-dialog');
  if (!d) {
    d = document.createElement('dialog'); d.id = 'calendar-dialog'; d.className = 'help'; d.setAttribute('aria-labelledby', 'calendar-title');
    document.body.append(d);
    d.addEventListener('click', ev => { if (ev.target === d || ev.target.closest('[data-close]')) d.close(); });
  }
  const pad = n => String(n).padStart(2, '0'), now = new Date();
  const today = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
  d.innerHTML = `<div class="help-content"><div class="help-head"><h2 id="calendar-title">${esc(heading)}</h2><button type="button" class="button help-close" data-close ${iconLabel(T('common.close'))}>✕</button></div>
    <p class="muted">${esc(summary)}</p>
    <div class="fields"><div class="field"><label for="cal-day">${T('calendar.firstDay')}</label><input type="date" id="cal-day" value="${today}"></div>
    <div class="field"><label for="cal-time">${T('calendar.time')}</label><input type="time" id="cal-time" value="${esc(loadLocal('calendarTime') || '10:00')}"></div></div>
    <label class="switch"><input type="checkbox" id="cal-alarm" ${loadLocal('calendarAlarm') === false ? '' : 'checked'}> ${T('calendar.alarm')}</label>
    <p class="muted small">${connected ? T('caldav.dialogHint', { calendar: esc(cal.calendar) }) : T('calendar.fileHint')}</p>
    <div class="actions"><button type="button" class="button" data-close>${T('common.cancel')}</button>${connected ? `<button type="button" class="button" id="cal-file">${T('caldav.asFile')}</button>` : ''}<button type="button" class="button primary" id="cal-add">${connected ? T('caldav.addTo', { calendar: esc(cal.calendar) }) : T('calendar.add')}</button></div></div>`;
  const chosen = () => {
    const day = $('#cal-day', d).value, time = $('#cal-time', d).value || '10:00', alarm = $('#cal-alarm', d).checked;
    if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) { hint(T('calendar.chooseDay')); return null; }
    save('calendarTime', time); save('calendarAlarm', alarm);
    return { day, time, alarm };
  };
  const toFile = () => {
    const c = chosen(); if (!c) return;
    const { day, time, alarm } = c;
    // encodeURIComponent, not URLSearchParams: the server reads „+“ as a plus, not as a space
    const q = Object.entries({ ...params, start: `${day}T${time}`, alarm: alarm ? '1' : '0' }).map(([k, v]) => `${k}=${encodeURIComponent(v)}`).join('&');
    d.close();
    location.href = 'api/calendar.ics?' + q;   // the session cookie goes along; the page stays (a file, not a new page)
  };
  const toCalDAV = async () => {
    const c = chosen(); if (!c) return;
    const body = { ...params, start: `${c.day}T${c.time}`, alarm: c.alarm, days: params.days ? Number(params.days) : undefined, every: params.every ? Number(params.every) : undefined };
    try {
      const st = await api('caldav/entries', { method: 'POST', body });
      d.close();
      // a failure only briefly here; why it failed stays next to the entry (calDAVEntryBox)
      hint(st.error ? T('caldav.notSent') : T('caldav.written', { calendar: cal.calendar }));
      done?.();
    } catch (err) { hint(err.message); }
  };
  $('#cal-add', d).addEventListener('click', connected ? toCalDAV : toFile);
  if (connected) $('#cal-file', d).addEventListener('click', toFile);
  d.showModal();
  $('#cal-day', d).focus();
}

/** Editor of a salt profile as a dialog (since 2026-12-02 in the salt calculator instead of Settings → Salts): an existing salt,
 *  a copy (id '') or a new one (null). Salts apply to all tanks. Calls `done(id)` after saving. */
function editSalt(salt, done) {
  const s = salt || { id: '', name: '', manufacturer: null, measured: { calcium: 440, magnesium: 1320, kh: 8, gramsPerLiter: 36, referenceSalinity: 35 }, comment: '', isCustom: true };
  let d = $('#salt-editor');
  if (!d) {
    d = document.createElement('dialog'); d.id = 'salt-editor'; d.className = 'help'; d.setAttribute('aria-labelledby', 'salt-editor-title');
    document.body.append(d);
    d.addEventListener('click', ev => { if (ev.target.closest('[data-close]')) d.close(); });
  }
  const title = !salt ? T('salt.newSalt') : s.id ? T('salt.editSalt') : T('salt.copySalt');
  // Two data sets: manufacturer statements and measured values, each with its own reference salinity, source and date
  // the manufacturer statements of a catalog salt come from the catalog and cannot be changed (since 2026-12-04)
  const locked = k => k === 'manufacturer' && s.catalog && s.id;
  const dataSetFields = (k, v, head) => `<fieldset class="dataset" data-set="${k}" ${locked(k) ? 'disabled' : ''}><legend><label class="switch"><input type="checkbox" id="s-${k}-on" ${v ? 'checked' : ''} ${locked(k) ? 'disabled' : ''}> ${head}</label></legend>
    ${locked(k) ? `<p class="muted small locked-hint">${T('salt.manufacturerLocked')}</p>` : ''}
    <div class="fields" ${v ? '' : 'hidden'}>
    ${field(`s-${k}-calcium`, T('common.calcium'), v?.calcium, 'mg/l', { decimals: 1 })}${field(`s-${k}-magnesium`, T('common.magnesium'), v?.magnesium, 'mg/l', { decimals: 1 })}
    ${field(`s-${k}-kh`, 'KH', v?.kh, '°dKH', { decimals: 2 })}${field(`s-${k}-gramsPerLiter`, T('settings.saltPerLitreReference'), v?.gramsPerLiter, 'g', { decimals: 3 })}
    ${field(`s-${k}-referenceSalinity`, T('settings.referenceSalinity'), v?.referenceSalinity ?? 35, '‰', { decimals: 2, info: T('settings.referenceSalinityInfo'), wide: true })}
    <div class="field wide"><label for="s-${k}-source">${T('settings.dataSource')}</label><div class="input"><input id="s-${k}-source" value="${esc(v?.source || '')}"></div></div>
    <div class="field"><label for="s-${k}-date">${T('settings.dataDate')}</label><div class="input"><input id="s-${k}-date" type="date" value="${esc(v?.date || '')}"></div></div>
    <div class="field wide"><label for="s-${k}-remark">${T('settings.dataRemark')}</label><div class="input"><input id="s-${k}-remark" value="${esc(v?.remark || '')}"></div></div>
    </div></fieldset>`;
  d.innerHTML = `<div class="help-content"><div class="help-head"><h2 id="salt-editor-title">${esc(title)}</h2><button type="button" class="button help-close" data-close ${iconLabel(T('common.close'))}>✕</button></div>
    <p class="muted small">${T('salt.allTanksHint')}</p>
    <form id="s-form"><div class="fields">
    <div class="field wide"><label for="s-name">${T('common.name')}</label><div class="input"><input id="s-name" value="${esc(s.name)}" maxlength="${MAXLEN.salt}" required></div></div></div>
    ${dataSetFields('manufacturer', s.manufacturer, T('salt.manufacturerData'))}
    ${dataSetFields('measured', s.measured, T('salt.measuredData'))}
    <div class="fields"><div class="field wide"><label for="s-comment">${T('settings.comment')}</label><div class="input"><textarea id="s-comment" rows="3" style="min-height:80px">${esc(s.comment || '')}</textarea></div></div></div>
    <div class="actions"><button type="button" class="button" data-close>${T('common.cancel')}</button><button class="button primary" type="submit">${T('common.save')}</button></div></form></div>`;
  $$('#s-form .dataset legend input', d).forEach(c => c.addEventListener('change', () => { $('.fields', c.closest('fieldset')).hidden = !c.checked; }));
  const dataSet = k => {
    if (!$(`#s-${k}-on`, d).checked) return null;
    const v = id => readValue(`s-${k}-${id}`, d), t = id => $(`#s-${k}-${id}`, d).value.trim() || null;
    return { calcium: v('calcium'), magnesium: v('magnesium'), kh: v('kh'), gramsPerLiter: v('gramsPerLiter'), referenceSalinity: v('referenceSalinity'),
      source: t('source'), date: t('date'), remark: t('remark'), saltFactor: s[k]?.saltFactor ?? null };
  };
  // Values may be missing (the source does not state them); each data set needs at least one value and the reference
  // salinity, and one of them the salt per litre
  const filled = x => x && x.referenceSalinity != null && SALT_FIELDS.some(k => x[k] != null);
  let saving = false;
  $('#s-form', d).addEventListener('submit', async ev => {
    ev.preventDefault();
    if (saving) return;
    const body = { id: s.id, name: $('#s-name', d).value.trim(), manufacturer: dataSet('manufacturer'), measured: dataSet('measured'), comment: $('#s-comment', d).value.trim() || null, isCustom: s.isCustom };
    const sets = [body.manufacturer, body.measured].filter(Boolean);
    if (!body.name) { hint(T('settings.fillAllFields')); return; }
    if (!sets.length || !sets.every(filled) || !sets.some(x => x.gramsPerLiter > 0)) { hint(T('settings.fillOneDataSet')); return; }
    saving = true;
    try {
      const r = s.id ? await api(`salts/${encodeURIComponent(s.id)}`, { method: 'PUT', body }) : await api('salts', { method: 'POST', body });
      S.salts = await api('salts'); d.close(); hint(T(salt && !s.id ? 'settings.copyCreated' : 'settings.saltSaved')); done(r.id);
    } catch (err) { hint(err.message); }
    finally { saving = false; }
  });
  d.showModal();
  $('#s-name', d).focus();
}
/** A copy of a salt for the editor: no ID yet, name with „(copy)“, an own salt. */
const saltCopy = s => ({ ...structuredClone(s), id: '', name: (s.name.slice(0, MAXLEN.salt - T('settings.copySuffix').length - 3).trim() + ` (${T('settings.copySuffix')})`), isCustom: true, catalog: undefined });

// ---------- Import from AquaCalculator ----------
const IMPORT_FILES = ['aCalc.sqlite', 'aCalc.sqlite-wal', 'aCalc.sqlite-shm'];
/** Uploads the chosen copy of the AquaCalculator database (one request per file) and opens the selection dialog. */
async function importAquaCalculator(files) {
  const status = $('#i-status');
  const list = files.filter(f => IMPORT_FILES.includes(f.name));
  if (!list.some(f => f.name === 'aCalc.sqlite')) { status.innerHTML = messages([{ level: 'warning', text: T('import.needMainFile') }]); return; }
  if (!list.some(f => f.name === 'aCalc.sqlite-wal')) status.innerHTML = messages([{ level: 'info', text: T('import.withoutWal') }]);
  else status.innerHTML = '';
  status.insertAdjacentHTML('beforeend', `<p class="muted small" id="i-progress">${T('import.uploading')}</p>`);
  try {
    const { id } = await api('import/aquacalculator', { method: 'POST' });
    for (const f of list) {
      const r = await fetch(`api/import/aquacalculator/${id}/${encodeURIComponent(f.name)}`, { method: 'PUT', body: f, headers: { 'X-Language': LANGUAGE, 'X-Locale': REGION } });
      if (!r.ok) { let m = T('app.errorCode', { n: r.status }); try { m = (await r.json())?.error?.message || m; } catch { } throw new Error(m); }
    }
    const preview = await api('import/aquacalculator/' + id);
    $('#i-progress')?.remove();
    importDialog(id, preview);
  } catch (e) { status.innerHTML = messages([{ level: 'danger', text: e.message }]); }
}

/** Selection dialog: tanks (each into a new or an existing tank) and the kinds of data; then the result. */
function importDialog(id, p) {
  let d = $('#import');
  if (!d) { d = document.createElement('dialog'); d.id = 'import'; d.className = 'help'; d.setAttribute('aria-labelledby', 'import-title'); document.body.append(d); }
  let done = false, running = false;
  // While the import runs the dialog stays open (closing would delete the uploaded files the server is reading)
  const close = async () => { if (running) return; d.close(); if (!done) { try { await api('import/aquacalculator/' + id, { method: 'DELETE' }); } catch { } } };
  const tankRow = t => `<tr><td><input type="checkbox" data-acalc="${t.acalcId}" ${t.measurementCount ? 'checked' : ''} aria-label="${esc(t.name)}"></td>
    <td><b>${esc(t.name || '–')}</b><br><span class="muted small">${T('import.tankInfo', { n: t.measurementCount, icp: t.icpCount })}${t.first ? ` · ${date(t.first)} – ${date(t.last)}` : ''}${t.volume ? ` · ${fmt(t.volume, 0)} l` : ''}</span></td>
    <td><select data-target="${t.acalcId}" aria-label="${T('import.target')}"><option value="">${T('import.newTank', { name: esc(t.name || '–') })}</option>
      ${p.reefTanks.map(r => `<option value="${r.id}" ${r.id === t.suggestedTankId ? 'selected' : ''}>${T('import.intoTank', { name: esc(r.name) })}</option>`).join('')}</select></td></tr>`;
  const check = (k, label, on, hint = '') => `<label class="import-check"><input type="checkbox" data-opt="${k}" ${on ? 'checked' : ''}><span>${label}${hint ? `<br><span class="muted small">${hint}</span>` : ''}</span></label>`;
  d.innerHTML = `<div class="help-content"><div class="help-head"><h2 id="import-title">${T('import.title')}</h2><button type="button" class="button help-close" data-close aria-label="${T('common.cancel')}" title="${T('common.cancel')}">✕</button></div>
    <h3>${T('import.tanks')}</h3><table class="import-tanks"><tbody>${p.tanks.map(tankRow).join('')}</tbody></table>
    <h3>${T('import.what')}</h3>
    ${check('measurements', T('import.measurements'), true)}
    ${check('icp', T('import.icp'), true)}
    ${check('convertCaMg', T('import.convertCaMg'), false, T('import.convertCaMgHint'))}
    ${check('salts', T('import.salts', { n: p.salts }), p.salts > 0, T('import.saltsHint'))}
    ${check('dosingProfiles', T('import.dosingProfiles', { n: p.dosingProfiles }), p.dosingProfiles > 0)}
    ${p.outdatedDosingProfiles > 0 ? check('outdatedDosingProfiles', T('import.outdatedProfiles', { n: p.outdatedDosingProfiles }), false, T('import.outdatedProfilesHint')) : ''}
    <p class="muted small">${T('import.existingStay')}</p>
    <div id="import-message"></div>
    <div class="actions"><button type="button" class="button" data-close>${T('common.cancel')}</button><button type="button" class="button primary" id="import-go">${T('import.apply')}</button></div></div>`;
  d.onclick = ev => { if (ev.target === d || ev.target.closest('[data-close]')) close(); };
  d.oncancel = ev => { ev.preventDefault(); close(); };
  const profilesBox = $('[data-opt=dosingProfiles]', d), outdatedBox = $('[data-opt=outdatedDosingProfiles]', d);
  if (outdatedBox) { const sync = () => { outdatedBox.disabled = !profilesBox.checked; }; profilesBox.onchange = sync; sync(); }
  $('#import-go', d).onclick = async ev => {
    const opt = k => $(`[data-opt=${k}]`, d).checked;
    const body = { tanks: $$('[data-acalc]', d).filter(c => c.checked).map(c => ({ acalcId: +c.dataset.acalc, tankId: $(`[data-target="${c.dataset.acalc}"]`, d).value ? +$(`[data-target="${c.dataset.acalc}"]`, d).value : null })),
      measurements: opt('measurements'), icp: opt('icp'), convertCaMg: opt('convertCaMg'), salts: opt('salts'), dosingProfiles: opt('dosingProfiles'),
      outdatedDosingProfiles: !!$('[data-opt=outdatedDosingProfiles]', d)?.checked };
    ev.target.disabled = true; running = true;
    try {
      const r = await api('import/aquacalculator/' + id, { method: 'POST', body });
      running = false; done = true;
      $('.help-content', d).innerHTML = `<div class="help-head"><h2 id="import-title">${T('import.done')}</h2></div>
        <ul>${r.tanks.map(t => `<li>${T('import.resultTank', { name: esc(t.tankName), n: t.newMeasurements, icp: t.icp })}${t.skippedMeasurements ? ` ${T('import.resultSkipped', { n: t.skippedMeasurements })}` : ''}</li>`).join('')}
        ${body.salts ? `<li>${T('import.resultSalts', { n: r.salts })}</li>` : ''}${body.dosingProfiles ? `<li>${T('import.resultProfiles', { n: r.dosingProfiles })}</li>` : ''}</ul>
        <div class="actions"><button type="button" class="button primary" data-close>${T('import.finish')}</button></div>`;
      d.onclick = ev2 => { if (ev2.target === d || ev2.target.closest('[data-close]')) { d.close(); S.overview = null; show(); } };
      d.oncancel = () => { S.overview = null; show(); };
    } catch (e) { running = false; $('#import-message', d).innerHTML = messages([{ level: 'danger', text: e.message }]); ev.target.disabled = false; }
  };
  d.showModal();
}

// ---------- Export and import (CSV, Excel, XML, JSON) ----------
/** Request with a raw body or a file as answer; errors with the server's message. */
async function rawRequest(path, opts = {}) {
  const r = await fetch('api/' + path, { method: opts.method || 'GET', body: opts.body,
    headers: Object.assign({ 'X-Language': LANGUAGE, 'X-Locale': REGION }, TANK != null ? { 'X-Tank': String(TANK) } : {}) });
  if (!r.ok) { let m = T('app.errorCode', { n: r.status }); try { m = (await r.json())?.error?.message || m; } catch { } throw new Error(m); }
  return r;
}

/** Export: downloads the file the server builds (name from Content-Disposition). */
// Backup card (since 2026-12-04): state of the daily backup, back up now, download without login data. Deleting and restoring
// stay on the server on purpose.
async function backupCard(all = false) {
  const state = $('#b-state'), list = $('#b-list');
  if (!state) return;
  let o;
  try { o = await api('backups'); } catch (err) { state.textContent = err.message; return; }
  if (!state.isConnected) return;   // the settings page was left meanwhile
  state.innerHTML = [o.daily ? T('backup.daily', { time: o.at, keep: o.keep }) : T('backup.noDaily'),
    T('backup.manualKeep', { keep: o.keepManual }), `${T('backup.folder')} <code>${esc(o.folder)}</code>`].join(' ');
  // Counts kept (since 2026-12-10): saved on change, at least 7 (the server checks it too); not while a field has the focus
  const keepBox = $('#b-keep');
  if (keepBox && !keepBox.contains(document.activeElement)) {
    keepBox.innerHTML = `<div class="fields">${o.daily ? field('b-keep-daily', T('backup.keepDailyField'), o.keep, '', { decimals: 0 }) : ''}
      ${field('b-keep-manual', T('backup.keepManualField'), o.keepManual, '', { decimals: 0 })}</div>
      <p class="muted small">${T('backup.keepHint', { min: o.keepMinimum })}</p><p class="small" id="b-keep-message"></p>`;
    for (const [id, key, max] of [['b-keep-daily', 'daily', o.keepMaximum], ['b-keep-manual', 'manual', o.keepManualMaximum]]) {
      const input = $('#' + id); if (!input) continue;
      input.addEventListener('change', async () => {
        const v = read(input.value), message = $('#b-keep-message');
        message.textContent = '';
        if (v == null || !Number.isInteger(v) || v < o.keepMinimum || v > max) {
          message.textContent = T('backup.keepRangeHint', { min: o.keepMinimum, max });
          input.value = inputText(key === 'daily' ? o.keep : o.keepManual, 0);
          return;
        }
        try { await api('backups', { method: 'PUT', body: { [key]: v } }); input.blur(); await backupCard(all); $('#b-keep-message').textContent = T('backup.keepSaved'); }
        catch (err) { message.textContent = err.message; input.value = inputText(key === 'daily' ? o.keep : o.keepManual, 0); }
      });
    }
  }
  const kinds = { daily: T('backup.kindDaily'), manual: T('backup.kindManual'), update: T('backup.kindUpdate') };
  const shown = all ? o.backups : o.backups.slice(0, 5);
  list.innerHTML = !o.backups.length ? `<p class="muted small">${T('backup.none')}</p>` : `<ul class="backup-list">${shown.map(b =>
    `<li><span>${dateTime(b.time)}</span><span class="muted">${kinds[b.kind] || ''}</span><span class="muted">${fmt(b.size / 1048576, 1)} MB</span>
      <a class="button icon-only" href="api/backups/${encodeURIComponent(b.name)}" download="${esc(b.name)}" ${iconLabel(T('backup.download'))}>${icon('import')}</a></li>`).join('')}</ul>
    ${shown.length < o.backups.length ? `<button type="button" class="button" id="b-all">${T('backup.showAll', { n: o.backups.length })}</button>` : ''}`;
  const more = $('#b-all');
  if (more) more.onclick = () => backupCard(true);
  $('#b-now').onclick = async () => {
    const button = $('#b-now'), message = $('#b-message');
    button.disabled = true; message.textContent = '';
    try { await api('backups', { method: 'POST' }); message.textContent = T('backup.saved'); await backupCard(all); }
    catch (err) { message.textContent = err.message; }
    finally { button.disabled = false; }
  };
}

async function exportData() {
  const msg = $('#x-export-message'), button = $('#x-export');
  const format = $('#x-format').value, content = $('#x-content').value, scope = $('#x-scope')?.value || 'tank';
  button.disabled = true; msg.textContent = T('exchange.exporting');
  try {
    const r = await rawRequest(`export?format=${format}&content=${content}&scope=${scope}`);
    const cd = r.headers.get('Content-Disposition') || '';
    const m = /filename\*=UTF-8''([^;]+)/.exec(cd) || /filename="([^"]+)"/.exec(cd);
    const name = m ? decodeURIComponent(m[1]) : `ReefVista.${format}`;
    const url = URL.createObjectURL(await r.blob());
    const a = document.createElement('a'); a.href = url; a.download = name; document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
    msg.textContent = T('exchange.exported', { name });
  } catch (e) { msg.textContent = e.message; }
  button.disabled = false;
}

/** CSV holds one table: „Measurements and ICP analyses“ only with Excel, XML or JSON. */
function exchangeFormatChanged() {
  const csv = $('#x-format').value === 'csv', all = $('#x-content option[value=all]');
  all.disabled = csv;
  if (csv && $('#x-content').value === 'all') $('#x-content').value = 'measurements';
}

/** Import: sends the file for a preview and opens the dialog (tanks, kinds, recognised columns, warnings).
 *  `status` is the box of the calling page for progress and errors (settings, measurements, ICP analyses). */
async function importFile(file, status = $('#x-status')) {
  status.innerHTML = `<p class="muted small">${T('exchange.reading', { name: esc(file.name) })}</p>`;
  try {
    const p = await (await rawRequest('import/file/preview?name=' + encodeURIComponent(file.name), { method: 'POST', body: file })).json();
    status.innerHTML = '';
    importFileDialog(file, p);
  } catch (e) { status.innerHTML = messages([{ level: 'danger', text: e.message }]); }
}

/** File import from the measurements and ICP pages: opens the file chooser, then the same preview dialog as in the settings. */
const IMPORT_FILE_TYPES = '.csv,.tsv,.txt,.xlsx,.xml,.json,text/csv,application/json,application/xml,text/xml,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
function chooseImportFile(status) {
  const input = Object.assign(document.createElement('input'), { type: 'file', accept: IMPORT_FILE_TYPES });
  input.addEventListener('change', () => { const f = input.files[0]; if (f) importFile(f, status); });
  input.click();
}

function importFileDialog(file, p) {
  let d = $('#import-file');
  if (!d) { d = document.createElement('dialog'); d.id = 'import-file'; d.className = 'help'; d.setAttribute('aria-labelledby', 'import-file-title'); document.body.append(d); }
  const tanks = S.tanks?.length ? S.tanks : (S.overview?.tanks || []);
  const span = part => part.first ? ` · ${date(part.first)} – ${date(part.last)}` : '';
  const tankRow = (t, i) => `<tr><td><b>${t.name ? esc(t.name) : T('exchange.noTankInFile')}</b><br><span class="muted small">${T('exchange.tankCounts', { n: t.measurementCount, icp: t.icpCount })}</span></td>
    <td><select data-tank="${i}" aria-label="${T('import.target')}">
      <option value="">${T('import.newTank', { name: esc(t.name || T('exchange.newTankDefault')) })}</option>
      ${tanks.map(r => `<option value="${r.id}" ${r.id === t.suggestedTankId ? 'selected' : ''}>${T('import.intoTank', { name: esc(r.name) })}</option>`).join('')}</select></td></tr>`;
  const check = (k, label, n, dup, part) => n ? `<label class="import-check"><input type="checkbox" data-opt="${k}" checked><span>${label}<br><span class="muted small">${T('exchange.partInfo', { n, dup })}${span(part)}</span></span></label>` : '';
  const columns = p.columns.map(c => `<tr><td>${esc(c.header)}${p.columns.some(x => x.table !== c.table) ? ` <span class="muted small">(${esc(c.table)})</span>` : ''}</td>
    <td>${c.target ? esc(c.target) + (c.conversion ? ` <span class="muted small">(${esc(c.conversion)})</span>` : '') : `<span class="muted">${T('exchange.ignored')}</span>`}</td></tr>`).join('');
  const warnings = p.warningCount ? `<h3>${T('exchange.warnings')}</h3><ul class="small">${p.warnings.map(w => `<li>${esc(w)}</li>`).join('')}</ul>
    ${p.warningCount > p.warnings.length ? `<p class="muted small">${T('exchange.moreWarnings', { n: p.warningCount - p.warnings.length })}</p>` : ''}` : '';
  d.innerHTML = `<div class="help-content"><div class="help-head"><h2 id="import-file-title">${T('exchange.importTitle')}</h2><button type="button" class="button help-close" data-close aria-label="${T('common.cancel')}" title="${T('common.cancel')}">✕</button></div>
    <p class="small"><b>${esc(file.name)}</b> <span class="muted">(${p.format.toUpperCase()})</span></p>
    <h3>${T('import.what')}</h3>
    ${check('measurements', T('exchange.measurements'), p.measurements.count, p.measurements.duplicates, p.measurements)}
    ${check('icp', T('exchange.icp'), p.icp.count, p.icp.duplicates, p.icp)}
    <h3>${T('import.tanks')}</h3><table class="import-tanks exchange"><tbody>${p.tanks.map(tankRow).join('')}</tbody></table>
    <details class="import-columns"><summary>${T('exchange.columns')}</summary><table class="import-tanks exchange"><tbody>${columns}</tbody></table></details>
    ${warnings}
    <p class="muted small">${T('exchange.existingStay')}</p>
    <div id="import-file-message"></div>
    <div class="actions"><button type="button" class="button" data-close>${T('common.cancel')}</button><button type="button" class="button primary" id="import-file-go">${T('import.apply')}</button></div></div>`;
  let running = false;
  d.onclick = ev => { if (!running && (ev.target === d || ev.target.closest('[data-close]'))) d.close(); };
  d.oncancel = ev => { if (running) ev.preventDefault(); };
  $('#import-file-go', d).onclick = async ev => {
    const opt = k => $(`[data-opt=${k}]`, d)?.checked || false;
    const options = { measurements: opt('measurements'), icp: opt('icp'),
      tanks: p.tanks.map((t, i) => ({ name: t.name, tankId: $(`[data-tank="${i}"]`, d).value ? +$(`[data-tank="${i}"]`, d).value : null })) };
    if (!options.measurements && !options.icp) return;
    ev.target.disabled = true; running = true;
    try {
      const r = await (await rawRequest(`import/file?name=${encodeURIComponent(file.name)}&options=${encodeURIComponent(JSON.stringify(options))}`, { method: 'POST', body: file })).json();
      running = false;
      $('.help-content', d).innerHTML = `<div class="help-head"><h2 id="import-file-title">${T('import.done')}</h2></div>
        <ul>${options.measurements ? `<li>${T('exchange.resultMeasurements', { n: r.measurementsCreated, skipped: r.measurementsSkipped })}</li>` : ''}
        ${options.icp ? `<li>${T('exchange.resultICP', { n: r.icpCreated, skipped: r.icpSkipped })}</li>` : ''}
        ${r.tanksCreated.length ? `<li>${T('exchange.resultTanks', { names: r.tanksCreated.map(esc).join(', ') })}</li>` : ''}</ul>
        <div class="actions"><button type="button" class="button primary" data-close>${T('import.finish')}</button></div>`;
      d.onclick = ev2 => { if (ev2.target === d || ev2.target.closest('[data-close]')) { d.close(); S.overview = null; show(); } };
      d.oncancel = () => { S.overview = null; show(); };
    } catch (e) { running = false; $('#import-file-message', d).innerHTML = messages([{ level: 'danger', text: e.message }]); ev.target.disabled = false; }
  };
  d.showModal();
}

/** Read keys for the MCP server (AI agents, read only): list, create (key shown once), revoke. */
async function mcpKeys() {
  const box = $('#mcp-keys'); if (!box) return;
  const render = list => {
    box.innerHTML = list.length ? `<ul class="mcp-keys">${list.map(k => `<li><span><b>${esc(k.name)}</b><br><span class="muted small">${T('mcp.created', { date: date(k.createdAt) })} · ${k.lastUsed ? T('mcp.lastUsed', { date: date(k.lastUsed) }) : T('mcp.neverUsed')}</span></span>
      <button type="button" class="button destructive" data-revoke="${esc(k.id)}" data-name="${esc(k.name)}">${T('mcp.revoke')}</button></li>`).join('')}</ul>`
      : `<p class="muted small">${T('mcp.noKeys')}</p>`;
  };
  try { render(await api('mcp-tokens')); } catch (err) { box.innerHTML = messages([{ level: 'danger', text: err.message }]); return; }
  box.onclick = async ev => {
    const b = ev.target.closest('[data-revoke]'); if (!b) return;
    if (!confirm(T('mcp.revokeConfirm', { name: b.dataset.name }))) return;
    try { await api('mcp-tokens/' + b.dataset.revoke, { method: 'DELETE' }); $('#mcp-created').innerHTML = ''; render(await api('mcp-tokens')); }
    catch (err) { box.insertAdjacentHTML('beforeend', messages([{ level: 'danger', text: err.message }])); }
  };
  $('#mcp-new').onclick = async () => {
    const name = prompt(T('mcp.keyName'), 'Claude'); if (!name?.trim()) return;
    try {
      const k = await api('mcp-tokens', { method: 'POST', body: { name: name.trim() } });
      const example = `claude mcp add --transport http reefvista ${INGRESS ? 'http://<home-assistant>:8585' : location.origin}/mcp --header "Authorization: Bearer ${k.token}"`;
      $('#mcp-created').innerHTML = `<div class="mcp-created"><p class="small"><b>${T('mcp.keyOnce')}</b></p>
        <p class="mcp-token"><code id="mcp-token">${esc(k.token)}</code> <button type="button" class="button" data-copy="mcp-token">${T('mcp.copy')}</button></p>
        <p class="small muted">${T('mcp.example')}</p><p class="mcp-token"><code id="mcp-example">${esc(example)}</code> <button type="button" class="button" data-copy="mcp-example">${T('mcp.copy')}</button></p></div>`;
      $('#mcp-created').onclick = async ev => {
        const c = ev.target.closest('[data-copy]'); if (!c) return;
        try { await navigator.clipboard.writeText($('#' + c.dataset.copy).textContent); c.textContent = T('mcp.copied'); } catch { getSelection().selectAllChildren($('#' + c.dataset.copy)); }
      };
      render(await api('mcp-tokens'));
    } catch (err) { $('#mcp-created').innerHTML = messages([{ level: 'danger', text: err.message }]); }
  };
}

/** Calendar over CalDAV (since 2026-12-16): connect an account (address, user, app password) and choose or make a calendar; the
 *  server then writes „Add to calendar“ there. The password is sent once and never comes back. */
/** One entry of the CalDAV calendar as a list row (settings card, water change, dosing calculator): title, the next appointment
 *  in the region format (series: the next one; correction: the day that is today or ahead, „day 2 of 3“), ✕ to remove it. */
function calDAVEntryItem(e) {
  const local = s => { const [d, t] = s.split('T'), [y, m, day] = d.split('-').map(Number), [h, min] = (t || '0:0').split(':').map(Number);
    return dateTime(new Date(y, m - 1, day, h, min).getTime() / 1000); };
  const when = e.every ? `${T('caldav.next', { date: local(e.next || e.start) })} · ${T('caldav.every', { days: e.every })}`
    : e.next ? local(e.next) + (e.day && !e.title.includes('{day}') ? ' · ' + T('caldav.dayOf', { day: e.day, days: e.days }) : '')
    : local(e.start) + (e.days > 1 ? ' · ' + T('caldav.days', { days: e.days }) : '');
  return `<li><span>${esc(e.title.replace('{day}', e.day || '1'))}<br><span class="muted small">${esc(when)}</span></span>
    <button type="button" class="button" data-remove="${esc(e.uid)}" ${iconLabel(T('caldav.removeEntry'))}>✕</button></li>`;
}
/** „In the calendar …“ with one entry and, if the last run failed, why (stays visible, unlike the short notice). */
function calDAVEntryBox(st, e) {
  return (st.error ? messages([{ level: 'warning', text: T('caldav.error.' + st.error) }]) : '')
    + `<p class="muted small">${T('caldav.inCalendar', { calendar: esc(st.calendar) })}</p><ul class="mcp-keys">${calDAVEntryItem(e)}</ul>`;
}
const CALDAV_SERVICES = { icloud: 'https://caldav.icloud.com', nextcloud: '', fastmail: 'https://caldav.fastmail.com', other: '' };
async function calDAVCard(editing = false) {
  const box = $('#caldav-box'); if (!box) return;
  let st;
  try { st = await api('caldav'); } catch (err) { box.innerHTML = messages([{ level: 'danger', text: err.message }]); return; }
  if (st.connected && !editing) {
    const status = st.error ? messages([{ level: 'warning', text: T('caldav.error.' + st.error) }])
      : `<p class="muted small">${st.pending ? T('caldav.pending', { n: st.pending }) : st.syncedAt ? T('caldav.syncedAt', { date: date(st.syncedAt) }) : ''}</p>`;
    box.innerHTML = `<p>${T('caldav.connectedTo', { calendar: esc(st.calendar), user: esc(st.user) })}</p>${status}
      ${st.entries.length ? `<ul class="mcp-keys">${st.entries.map(calDAVEntryItem).join('')}</ul>` : `<p class="muted small">${T('caldav.noEntries')}</p>`}
      <div class="actions" style="justify-content:flex-start"><button type="button" class="button" id="caldav-change">${T('caldav.change')}</button><button type="button" class="button destructive" id="caldav-disconnect">${T('caldav.disconnect')}</button></div>`;
    box.onclick = async ev => {
      const b = ev.target.closest('button'); if (!b) return;
      try {
        if (b.dataset.remove) { await api('caldav/entries/' + encodeURIComponent(b.dataset.remove), { method: 'DELETE' }); calDAVCard(); }
        else if (b.id === 'caldav-change') calDAVCard(true);
        else if (b.id === 'caldav-disconnect' && confirm(T('caldav.disconnectConfirm'))) {
          const remove = confirm(T('caldav.removeEventsConfirm'));
          await api('caldav' + (remove ? '' : '?events=keep'), { method: 'DELETE' }); calDAVCard();
        }
      } catch (err) { box.insertAdjacentHTML('beforeend', messages([{ level: 'danger', text: err.message }])); }
    };
    return;
  }
  const service = Object.entries(CALDAV_SERVICES).find(([, u]) => u && u === st.url)?.[0]
    || (st.url?.includes('/remote.php/dav') ? 'nextcloud' : st.url ? 'other' : 'icloud');
  box.innerHTML = `<div class="fields">
      <div class="field"><label for="cd-service">${T('caldav.service')}</label><select id="cd-service">${Object.keys(CALDAV_SERVICES).map(k => `<option value="${k}" ${k === service ? 'selected' : ''}>${T('caldav.service.' + k)}</option>`).join('')}</select></div>
      <div class="field wide"><label for="cd-url">${T('caldav.address')}</label><div class="input"><input id="cd-url" autocomplete="off" spellcheck="false" value="${esc(st.url || CALDAV_SERVICES[service])}" placeholder="https://cloud.example.com/remote.php/dav"></div></div>
    </div><div class="fields caldav-login">
      <div class="field"><label for="cd-user">${T('caldav.user')}</label><div class="input"><input id="cd-user" autocomplete="off" spellcheck="false" value="${esc(st.user || '')}"></div></div>
      <div class="field"><label for="cd-password">${T('caldav.password')}</label><div class="input"><input id="cd-password" type="password" autocomplete="new-password" ${st.connected ? `placeholder="${esc(T('caldav.passwordKept'))}"` : ''}></div></div></div>
    <p class="muted small">${T('caldav.appPasswordHint')}</p>
    <div class="actions" style="justify-content:flex-start">${st.connected ? `<button type="button" class="button" id="cd-cancel">${T('common.cancel')}</button>` : ''}<button type="button" class="button" id="cd-find">${T('caldav.findCalendars')}</button></div>
    <div id="cd-calendars"></div>`;
  const account = () => ({ url: $('#cd-url').value.trim(), user: $('#cd-user').value.trim(), password: $('#cd-password').value });
  $('#cd-service').onchange = ev => { $('#cd-url').value = CALDAV_SERVICES[ev.target.value]; $('#cd-url').focus(); };
  if ($('#cd-cancel')) $('#cd-cancel').onclick = () => calDAVCard();
  $('#cd-find').onclick = async () => {
    const out = $('#cd-calendars'); out.innerHTML = `<p class="muted small">${T('caldav.searching')}</p>`;
    try {
      const list = await api('caldav/calendars', { method: 'POST', body: account() });
      out.innerHTML = `<div class="fields"><div class="field"><label for="cd-calendar">${T('caldav.calendar')}</label><select id="cd-calendar">
          <option value="" selected disabled>${T('caldav.chooseCalendar')}</option>${list.map((c, i) => `<option value="${i}">${esc(c.name)}</option>`).join('')}<option value="new">${T('caldav.newCalendar')}</option></select></div>
        <div class="field" id="cd-new-field" hidden><label for="cd-new">${T('caldav.newCalendarName')}</label><div class="input"><input id="cd-new" maxlength="${MAXLEN.name}" value="ReefVista"></div></div></div>
        <div class="actions" style="justify-content:flex-start"><button type="button" class="button primary" id="cd-connect" disabled>${T('caldav.connect')}</button></div>`;
      $('#cd-calendar').onchange = ev => { $('#cd-new-field').hidden = ev.target.value !== 'new'; $('#cd-connect').disabled = false; };
      $('#cd-connect').onclick = () => once('caldav-connect', async () => {
        const v = $('#cd-calendar').value, body = account();
        if (v === 'new') body.newCalendar = $('#cd-new').value.trim(); else body.calendar = list[Number(v)];
        try {
          const r = await api('caldav', { method: 'PUT', body });
          await calDAVCard();
          if (r.error) $('#caldav-box').insertAdjacentHTML('beforeend', messages([{ level: 'warning', text: T('caldav.error.' + r.error) }]));
        } catch (err) { out.insertAdjacentHTML('beforeend', messages([{ level: 'danger', text: err.message }])); }
      });
    } catch (err) { out.innerHTML = messages([{ level: 'danger', text: err.message }]); }
  };
}

/** Always-visible jump bar to the cards of the settings (built from the headings, current section highlighted). */
// Keys are the (translated) card headings, so the short names work in every language
const SECTION_SHORT = { [T('common.currentDosing')]: T('settings.dosing'), [T('settings.maxRisePerDay')]: T('settings.limits'), [T('settings.saltProfiles')]: T('settings.salts') };
function sectionNavigation(main) {
  const nav = $('#e-nav'); if (!nav) return;
  const cards = $$('.card', main).filter(k => !k.hidden && k.querySelector(':scope > h2'));
  const title = k => k.querySelector(':scope > h2').firstChild.textContent.trim();
  cards.forEach(k => { if (!k.id) k.id = 'section-' + title(k).toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '-'); });
  const label = k => esc(SECTION_SHORT[title(k)] || title(k));
  collapsibleCards(cards, nav);
  // buttons on iPad and desktop (one tap); on the phone a select instead of a row that has to be scrolled sideways (CSS by width)
  nav.innerHTML = cards.map(k => `<button type="button" data-target="${k.id}">${label(k)}</button>`).join('')
    + `<div class="field sections-pick"><select class="sections-select" aria-label="${esc(T('settings.settingsSections'))}">${cards.map(k => `<option value="${k.id}">${label(k)}</option>`).join('')}</select></div>`
    + `<button type="button" class="sections-all"></button>`;
  updateCollapseAll(nav);
  if (nav.dataset.ready) return;
  nav.dataset.ready = '1';
  // A jump opens a collapsed section first
  const jump = id => {
    const k = document.getElementById(id); if (!k) return;
    if (k.classList.contains('collapsed')) setCollapsed(k, false, nav);
    k.scrollIntoView({ behavior: 'smooth', block: 'start' });
  };
  nav.addEventListener('click', ev => {
    if (ev.target.closest('.sections-all')) {
      const all = $$('.card.collapsible', main).filter(k => !k.hidden), close = !all.some(k => k.classList.contains('collapsed'));
      all.forEach(k => setCollapsed(k, close, nav));
      return;
    }
    const b = ev.target.closest('button[data-target]'); if (!b) return;
    jump(b.dataset.target);
  });
  nav.addEventListener('change', ev => { if (ev.target.matches('.sections-select')) jump(ev.target.value); });
  // Highlight the current section: last card whose top edge has reached the bar
  const highlight = () => {
    if (!document.body.contains(nav)) { window.removeEventListener('scroll', onScroll); return; }
    const limit = nav.getBoundingClientRect().bottom + 40, buttons = $$('button[data-target]', nav);
    let active = buttons[0];
    for (const b of buttons) { const k = document.getElementById(b.dataset.target); if (k && k.getBoundingClientRect().top <= limit) active = b; }
    if (window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4) active = buttons[buttons.length - 1];
    for (const b of buttons) {
      const isEnabled = b === active;
      if ((b.getAttribute('aria-current') === 'true') !== isEnabled) {
        b.setAttribute('aria-current', isEnabled);
        if (isEnabled) { const sel = nav.querySelector('.sections-select'); if (sel && document.activeElement !== sel) sel.value = b.dataset.target; }
        if (isEnabled) nav.scrollTo({ left: b.offsetLeft - nav.clientWidth / 2 + b.offsetWidth / 2, behavior: 'smooth' });
      }
    }
  };
  const onScroll = () => highlight();   // directly: few cards, cheap; rAF is paused in background tabs
  window.addEventListener('scroll', onScroll, { passive: true });
  highlight();
}

/** Jump from the overview (`#settings/dosing-2`, `#settings/water`): opens the section, scrolls to it and marks the dosing block
 *  briefly; the address goes back to `#settings`, so a reload does not jump again. */
function settingsTarget(main) {
  const arg = location.hash.split('/')[1]; if (!arg) return;
  history.replaceState(null, '', '#settings');
  const [section, index] = arg.split('-');
  const id = { dosing: '#e-dosing', water: '#e-water' }[section], card = id && $(id, main); if (!card) return;
  if (card.classList.contains('collapsed')) setCollapsed(card, false, $('#e-nav'));
  const block = index != null ? $(`#dos-list .dos-block[data-i="${+index}"]`, main) : null;
  (block || card).scrollIntoView({ block: block ? 'center' : 'start' });
  if (block) { block.classList.add('flash'); setTimeout(() => block.classList.remove('flash'), 1600); }
}

/** Collapsible settings sections: the heading (or the chevron in it) opens and closes a card; which cards are closed is kept per
 *  device in localStorage by the card's id. All open at first. */
const COLLAPSED_KEY = 'reefvista.settingsCollapsed';
function collapsedSections() {
  try { const v = JSON.parse(localStorage.getItem(COLLAPSED_KEY)); return new Set(Array.isArray(v) ? v : []); } catch { return new Set(); }
}
function setCollapsed(card, closed, nav) {
  card.classList.toggle('collapsed', closed);
  const b = card.querySelector(':scope > h2 > .collapse-toggle');
  if (b) {
    b.setAttribute('aria-expanded', String(!closed));
    const text = T(closed ? 'settings.expandSection' : 'settings.collapseSection');
    b.title = text; b.setAttribute('aria-label', text);
  }
  const set = collapsedSections();
  if (closed) set.add(card.id); else set.delete(card.id);
  try { localStorage.setItem(COLLAPSED_KEY, JSON.stringify([...set])); } catch { }
  if (nav) updateCollapseAll(nav);
}
function updateCollapseAll(nav) {
  const b = nav.querySelector('.sections-all'); if (!b) return;
  const anyClosed = $$('.card.collapsible').some(k => !k.hidden && k.classList.contains('collapsed'));
  b.textContent = T(anyClosed ? 'settings.expandAll' : 'settings.collapseAll');
}
function collapsibleCards(cards, nav) {
  const closed = collapsedSections();
  for (const k of cards) {
    if (k.classList.contains('collapsible')) continue;
    k.classList.add('collapsible');
    const h = k.querySelector(':scope > h2');
    h.insertAdjacentHTML('beforeend', `<button type="button" class="collapse-toggle" aria-controls="${k.id}"><span aria-hidden="true">▾</span></button>`);
    h.addEventListener('click', ev => {
      if (ev.target.closest('a, input, select') || (ev.target.closest('button') && !ev.target.closest('.collapse-toggle'))) return;
      setCollapsed(k, !k.classList.contains('collapsed'), nav);
    });
    setCollapsed(k, closed.has(k.id), null);
  }
}

/** Phone width (under 600 px), for texts that are shortened there; one listener for the whole app (not one per settings view). */
const PHONE_WIDTH = matchMedia('(max-width: 599px)');
PHONE_WIDTH.addEventListener('change', () => document.querySelectorAll('select[data-k="basis"] option').forEach(o => {
  o.textContent = T(PHONE_WIDTH.matches ? (o.value === 'water' ? 'settings.ownBasisWaterShort' : 'settings.ownBasisSolutionShort')
    : (o.value === 'water' ? 'settings.ownBasisWater' : 'settings.ownBasisSolution'));
}));

/** Settings → Menu (per device): order and visibility of the sections, and “More sections” at the top of the page for the sections the
 *  sidebar or bottom bar doesn't show (see applyNav). */
function menuSettings() {
  const list = $('#e-nav-list'); if (!list) return;
  const label = id => esc(TABS[id]);
  const svg = id => $(`.tabs a[data-tab="${id}"] svg`)?.outerHTML || '';
  const render = () => {
    const order = navOrder(), hidden = navHidden();
    // Phone: once four sections are shown, the others can't be switched on (the bottom bar has no room), with a note instead of an error
    const full = PHONE.matches && order.filter(id => !hidden.includes(id)).length >= NAV_PHONE_SLOTS;
    list.innerHTML = order.map((id, i) => `<li data-id="${id}"><span class="nav-name">${svg(id)}${label(id)}</span>
      <span class="dos-move"><button type="button" class="nav-up" ${i === 0 ? 'disabled' : ''} ${iconLabel(T('settings.menuMoveUp', { name: TABS[id] }))}>↑</button><button type="button" class="nav-down" ${i === order.length - 1 ? 'disabled' : ''} ${iconLabel(T('settings.menuMoveDown', { name: TABS[id] }))}>↓</button></span>
      <label class="switch"><input type="checkbox" class="nav-show" ${hidden.includes(id) ? (full ? 'disabled' : '') : 'checked'}> ${T('settings.menuShow')}</label></li>`).join('');
    $('#e-nav-full').hidden = !full;
    $('#e-nav-reset').hidden = loadLocal('navOrder') == null && loadLocal('navHidden') == null;
    const more = NAV_MOVABLE.filter(id => !navVisible(id)), box = $('#e-more');
    box.hidden = !more.length;
    box.innerHTML = more.length ? `<span class="title">${T('settings.moreSections')}</span>${more.map(id => `<a class="button" href="#${id}">${svg(id)}${label(id)}</a>`).join('')}` : '';
  };
  const changed = () => { applyNav(); markTab(); render(); };
  list.addEventListener('click', ev => {
    const b = ev.target.closest('.nav-up, .nav-down'); if (!b) return;
    const order = navOrder(), i = order.indexOf(b.closest('li').dataset.id), j = i + (b.classList.contains('nav-up') ? -1 : 1);
    [order[i], order[j]] = [order[j], order[i]];
    save('navOrder', order); changed();
    $(`li[data-id="${order[j]}"] .${b.classList.contains('nav-up') ? 'nav-up' : 'nav-down'}`, list)?.focus();
  });
  list.addEventListener('change', ev => {
    if (!ev.target.classList.contains('nav-show')) return;
    const id = ev.target.closest('li').dataset.id, hidden = navHidden().filter(x => x !== id);
    if (!ev.target.checked) hidden.push(id);
    else if (PHONE.matches && NAV_MOVABLE.filter(x => !hidden.includes(x)).length > NAV_PHONE_SLOTS) { render(); return; }
    save('navHidden', hidden); changed();
  });
  $('#e-nav-reset').addEventListener('click', () => {
    try { localStorage.removeItem('reefvista.navOrder'); localStorage.removeItem('reefvista.navHidden'); } catch { }
    changed();
  });
  const redraw = () => { if (list.isConnected) render(); else removeEventListener('reefvista-nav', redraw); };
  addEventListener('reefvista-nav', redraw);
  render();
}

function settingsView(main) {
  const e = structuredClone(S.settings);
  let eBase = structuredClone(S.settings);   // state of the last save (see putSettings)
  const pageTank = TANK;   // the tank these settings belong to, even if another tank is chosen before a delayed save runs
  // Saves one after the other (a later one never overtakes an earlier one), each with a copy of what is sent: edits made while it
  // runs stay different from `eBase` and go with the next save (code review 18)
  let saving = Promise.resolve();
  const saveSettings = after => saving = saving.then(async () => {
    const sent = structuredClone(e);
    const r = await putSettings(sent, eBase, pageTank);
    eBase = sent;
    if (pageTank === TANK) { S.settings = r; if (S.overview) S.overview.settings = r; }
    await after?.(r);
  }).catch(err => hint(err.message));
  const m = e.agent, g = e.limits;
  main.innerHTML = `<h1>${T('common.settings')} ${helpLink('settings')}</h1><p class="subtitle">${T('settings.changesSavedImmediately')}</p>
    <div class="more-areas" id="e-more" hidden></div>
    <nav class="sections" id="e-nav" aria-label="${T('settings.settingsSections')}"></nav>
    <div class="card" id="e-device"><h2>${T('settings.languageAndDisplay')}</h2><div class="fields spread device-fields">
      <div class="field"><label for="e-language">${T('settings.appLanguage')}</label><select id="e-language">${[['auto', T('settings.automaticLanguage')], ...Object.entries(LANGUAGES).map(([k, s]) => [k, s.name])].map(([k, n]) => `<option value="${k}" ${k === LANGUAGE_CHOICE ? 'selected' : ''}>${esc(n)}</option>`).join('')}</select>
        <p class="muted small">${T('settings.ownEntriesUntranslated')}</p></div>
      <div class="field"><label for="e-units">${T('settings.units')}</label><select id="e-units">${['metric', 'imperial'].map(k => `<option value="${k}" ${(k === 'imperial') === IMPERIAL ? 'selected' : ''}>${T('settings.units.' + k)}</option>`).join('')}</select>
        <p class="muted small">${T('settings.unitsHelp')}</p></div>
      <div class="field format-info"><span class="title">${T('settings.numberFormat')}</span>
        <p class="format-sample">${fmt(1234.5, 1)} · ${dateTime(Date.now() / 1000)}</p><p class="muted small">${T('settings.numberFormatHelp')}</p></div>
      ${UI_SCALE_SUPPORTED ? `<div class="field"><label for="e-uiScale">${T('settings.displaySize')}</label><select id="e-uiScale">${UI_SCALES.map(f => `<option value="${f}" ${f === uiScale() ? 'selected' : ''}>${fmt(f * 100, 0)} %${f === 1 ? ` (${T('settings.displaySizeStandard')})` : ''}</option>`).join('')}</select>
        <p class="muted small">${T('settings.displaySizeHelp')}</p></div>` : `<div class="field text-only"><span class="title">${T('settings.displaySize')}</span><p class="muted small">${T('settings.displaySizeComputer')}</p></div>`}</div>
      <p class="muted small">${T('settings.appliesToDevice')}</p></div>
    <div class="card" id="e-menu"><h2>${T('settings.menu')}</h2><ul class="nav-list" id="e-nav-list"></ul>
      <div class="message info" id="e-nav-full" hidden>${T('settings.menuPhoneLimit')}</div>
      <p class="muted small">${T('settings.menuHelp')}</p>
      <button type="button" class="button" id="e-nav-reset" hidden>${T('settings.menuReset')}</button></div>
    <div class="card" id="e-timer"><h2>${T('settings.timer')}</h2><div class="fields spread timer-fields">
      <div class="field"><label for="e-timerSound">${T('settings.alarmSound')}</label><select id="e-timerSound">${TIMER_SOUND_IDS.map(k => `<option value="${k}" ${k === timerSound() ? 'selected' : ''}>${T('sound.' + k)}</option>`).join('')}</select></div>
      <div class="field"><label for="e-timerVolume">${T('settings.soundVolume')} <span id="e-timerVolumeValue">${fmt(timerVolume(), 0)} %</span></label><input type="range" id="e-timerVolume" min="0" max="100" step="5" value="${timerVolume()}"></div>
      <div class="field"><label class="spacer">&nbsp;</label><button type="button" class="button" id="e-timerPlay">${icon('sound')}${T('settings.playSound')}</button></div></div>
      <p class="muted small">${T('settings.timerSoundHelp')}</p></div>
    <div class="card" id="e-tanks"><h2>${T('tanks.title')} <small>${S.tanks.length}</small></h2>
      <div class="tanklist">${S.tanks.map(t => `<div class="tankrow${t.id === TANK ? ' current' : ''}"><span class="tankrow-name">${esc(t.name)}</span>
        <span class="muted small">${t.dissolvedOn ? `${T('tanks.dissolvedOn', { date: isoDate(t.dissolvedOn) })} · ` : ''}${T('common.litresEffective', { v: waterVolume(t.volume) })} · ${T('overview.measurementCount', { n: t.measurementCount })}${t.icpCount ? ` · ${T('tanks.icpCount', { n: t.icpCount })}` : ''}</span>
        ${t.id === TANK ? `<span class="badge">${T('tanks.shown')}</span>` : `<button type="button" class="button" data-tank="${t.id}">${T('tanks.show')}</button>`}</div>`).join('')}</div>
      <div class="actions" style="justify-content:flex-start"><button type="button" class="button" id="t-new">${T('tanks.newTank')}</button>
        ${e.dissolvedOn ? `<button type="button" class="button" id="t-reactivate">${T('tanks.reactivate', { name: esc(e.tankName) })}</button>`
          : `<button type="button" class="button" id="t-dissolve">${T('tanks.dissolve', { name: esc(e.tankName) })}</button>`}
        ${S.tanks.length > 1 ? `<button type="button" class="button destructive" id="t-delete">${T('tanks.deleteTank', { name: esc(e.tankName) })}</button>` : ''}</div>
      <div id="t-dissolve-form" hidden><p class="muted small">${T('tanks.dissolveHint')}</p><div class="fields spread">
        <div class="field"><label for="t-dissolved-on">${T('tanks.dissolvedOnLabel')}</label><div class="input"><input type="date" id="t-dissolved-on" value="${new Date().toLocaleDateString('sv')}"></div></div></div>
        <div class="actions" style="justify-content:flex-start"><button type="button" class="button primary" id="t-dissolve-save">${T('tanks.dissolveConfirm')}</button><button type="button" class="button" id="t-dissolve-cancel">${T('common.cancel')}</button></div></div>
      <div id="t-form" hidden><div class="fields spread">
        <div class="field"><label for="t-name">${T('common.name')}</label><div class="input"><input id="t-name" autocomplete="off" maxlength="${MAXLEN.tank}"></div></div>
        ${field('t-volume', T('settings.effectiveVolume'), null, VOLUME_UNIT, { decimals: volumeDecimals(1) })}</div>
        <div id="t-message"></div>
        <div class="actions"><button type="button" class="button" id="t-cancel">${T('common.cancel')}</button><button type="button" class="button primary" id="t-create">${T('tanks.create')}</button></div></div>
      <p class="muted small">${T('tanks.scopeHint')}</p></div>
    <form id="settings" autocomplete="off">
    <div class="card" id="e-tank"><h2>${T('settings.tank')}${S.tanks.length > 1 ? ` <small>${esc(e.tankName)}</small>` : ''}</h2><div class="fields spread tank-fields">
      <div class="field"><label for="e-tankName">${T('common.name')}</label><div class="input"><input id="e-tankName" value="${esc(e.tankName)}" maxlength="${MAXLEN.tank}"></div></div>
      <div class="field"><label for="e-volumeKind">${T('settings.totalVolume')}</label><select id="e-volumeKind"><option value="calculated" ${e.volumeCalculated !== false ? 'selected' : ''}>${T('settings.calculatedFromParts')}</option><option value="manual" ${e.volumeCalculated === false ? 'selected' : ''}>${T('settings.enteredManually')}</option></select></div>
      ${field('e-volume', T('settings.effectiveVolume'), toShown(e.volume, 'volume'), VOLUME_UNIT, { decimals: volumeDecimals(1), info: '<span id="e-volume-info"></span>' })}
      <div class="field"><label for="e-tankType">${T('settings.tankType')}</label><select id="e-tankType">${['mixed', 'sps', 'ulns', 'frag'].map(v => `<option value="${v}" ${v === (e.tankType || 'mixed') ? 'selected' : ''}>${T('tankType.' + v)}</option>`).join('')}</select><div class="info">${T('settings.tankTypeHint')}</div></div>
      <div class="field"><label for="e-setupDate">${T('settings.setupDate')}</label><div class="input"><input type="date" id="e-setupDate" value="${esc(e.setupDate || '')}"></div></div></div>
      <h3 class="subhead">${T('settings.tankParts')}</h3>
      <div id="part-list"></div>
      <datalist id="part-names">${[T('settings.displayTank'), T('settings.mainTank'), T('settings.sump'), T('settings.pumpChamber'), T('settings.filterChamber'), T('settings.topOffChamber'), T('settings.refugium'), T('settings.algaeRefugium'), T('settings.roReservoir')].map(x => `<option value="${esc(x)}">`).join('')}</datalist>
      <div class="actions" style="justify-content:flex-start"><button type="button" class="button" id="part-new">${T('settings.addPart')}</button></div>
      <p class="muted small">${T('settings.partsHint')}</p></div>
    <div class="card" id="e-dosing"><h2>${T('common.currentDosing')}${S.tanks.length > 1 ? ` <small>${esc(e.tankName)}</small>` : ''}</h2>
      <div id="dos-list"></div>
      <datalist id="dos-units">${['ml', 'g', T('common.drops'), T('settings.scoops'), T('settings.capsules')].map(x => `<option value="${esc(x)}">`).join('')}</datalist>
      <div class="actions dos-actions" style="justify-content:flex-start"><button type="button" class="button" id="dos-new" aria-haspopup="true">${T('settings.addFromCatalogue')}</button><button type="button" class="button" id="dos-new-free">${T('settings.addOwnProduct')}</button><button type="button" class="button" id="dos-note" title="${esc(T('settings.recordDosingNoteHint'))}">${T('settings.recordDosingNote')}</button></div>
      <p class="muted small">${T('settings.dosingHint')}</p></div>
    <div class="card" id="e-water"><h2>${T('common.waterChange')}${S.tanks.length > 1 ? ` <small>${esc(e.tankName)}</small>` : ''}</h2><div class="fields spread water-fields">
      ${field('e-waterChangeLiters', T('common.waterChangeVolume'), toShown(e.waterChangeLiters, 'volume'), VOLUME_UNIT, { decimals: volumeDecimals(1), info: '<span id="wc-share"></span>' })}
      ${field('e-waterChangeIntervalDays', T('settings.interval'), e.waterChangeIntervalDays, T('common.days'), { decimals: 0, info: '<span id="wc-week"></span>' })}
      ${field('e-batchLiters', T('settings.mixedBatch'), toShown(e.batchLiters, 'volume'), VOLUME_UNIT, { decimals: volumeDecimals(1) })}
      ${field('e-targetSalinity', T('common.targetSalinity'), e.targetSalinity, '‰', { decimals: 2 })}
      <div class="field wide"><label for="e-defaultSalt">${T('common.salt')}</label><select id="e-defaultSalt">${S.salts.map(s => `<option value="${esc(s.id)}" ${s.id === e.defaultSalt ? 'selected' : ''}>${esc(s.name)}</option>`).join('')}</select></div></div>
      <div class="actions" style="justify-content:flex-start"><button type="button" class="button" id="e-calendar">${T('calendar.addToCalendar')}</button></div>
      <div id="e-calendar-state"></div></div>
    <div class="card" id="e-params"><h2>${T('settings.testParameters')} <small>${T('settings.testParametersSubtitle')}</small></h2>
      <p class="muted small">${T('settings.testParametersHint')}</p>
      <div class="field wide"><label>${T('settings.icpRangeSource')}</label>${seg('e-icpRangeSource', [['lab', T('settings.icpRangeLab'), T('settings.icpRangeLabShort')], ['target', T('settings.icpRangeTarget'), T('settings.icpRangeTargetShort')]], e.icpRangeSource || 'lab')}</div>
      <p class="muted small">${T('settings.icpRangeHint')}</p>
      <table class="targets additional"><thead><tr><th>${T('common.value')}</th><th>${T('settings.targetFrom')}</th><th>${T('settings.to')}</th><th>${T('settings.scaleFrom')}</th><th>${T('settings.to')}</th></tr></thead><tbody id="tp-list"></tbody></table>
      <p class="muted small">${T('settings.scaleHint')}</p></div>
    <div class="card" id="e-product"><h2>${T('common.product')}</h2>
      <h3 class="subhead">${T('settings.groupAllProducts')}</h3><div class="fields agent-fields">
      <div class="field"><label for="e-doseStepMl">${T('settings.doseStep')}</label><select id="e-doseStepMl">${[0.1, 0.5, 1].map(v => `<option value="${v}" ${v === (m.doseStepMl || 0.1) ? 'selected' : ''}>${fmt(v, v < 1 ? 1 : 0)} ml</option>`).join('')}</select><div class="info">${T('settings.doseStepHint')}</div></div>
      ${field('e-purityPercent', T('settings.chemicalPurity'), m.purityPercent, '%', { decimals: 1 })}</div>
      <p class="muted small">${T('settings.ballingInCalculator')}</p>
      <h3 class="subhead">${T('settings.removedProducts')}</h3><div id="s-removed-products"><p class="muted small">${T('common.loading')}</p></div>
      <p class="muted small">${T('settings.productsDeleteInCalculator')}</p></div>
    <div class="card" id="e-own"><h2>${T('additive.groupOwn')}</h2><p class="muted small">${T('settings.ownAdditivesHint')}</p>
      <div id="own-list"></div><div class="actions"><button type="button" class="button" id="own-add">${T('settings.addOwnAdditive')}</button></div></div>
    <div class="card" id="e-limits"><h2>${T('settings.maxRisePerDay')} <small>${T('settings.whereNoManufacturerLimit')}</small></h2><div class="fields">
      ${field('e-gCalcium', T('common.calcium'), g.calcium, 'mg/l', { decimals: 1 })}${field('e-gMagnesium', T('common.magnesium'), g.magnesium, 'mg/l', { decimals: 1 })}
      ${field('e-gKh', 'KH', g.kh, '°dKH', { decimals: 2 })}${field('e-maxSalinityPerDay', T('common.salinity'), e.maxSalinityPerDay, '‰', { decimals: 2 })}</div>
      <p class="muted small">${T('settings.limitsHint')}</p></div>
    </form>
    <div class="card" id="e-salts"><h2>${T('settings.saltProfiles')}</h2>
      <div class="row" style="margin:0 0 4px">${seg('e-saltDataSet', DATA_SETS(), e.saltDataSet || 'manufacturer')}</div>
      <p class="muted small">${T('settings.saltDataSetHint')}</p>
      <h3 class="subhead">${T('settings.removedSalts')}</h3><div id="s-removed"><p class="muted small">${T('common.loading')}</p></div>
      <p class="muted small">${T('settings.saltsEditInCalculator')}</p></div>
    <div class="card" id="e-addresses"><h2>${T('addresses.title')}</h2>
      <p class="muted small">${T('addresses.intro')}</p>
      <div class="fields spread">
        <div class="field"><label for="e-home-address">${T('setup.homeAddress')}</label><div class="input"><input id="e-home-address" placeholder="http://192.168.1.10:8585" autocapitalize="off" autocorrect="off"></div></div>
        <div class="field"><label for="e-internet-address">${T('setup.internetAddress')}</label><div class="input"><input id="e-internet-address" placeholder="https://reef.example.com" autocapitalize="off" autocorrect="off"></div></div>
      </div>
      <div class="actions" style="justify-content:flex-start"><button type="button" class="button" id="e-addresses-save">${T('common.save')}</button><span id="e-addresses-message" class="muted small"></span></div></div>
    <div class="card" id="e-login" hidden><h2>${T('settings.signIn')}</h2><div class="row" style="justify-content:space-between;margin:0"><span id="e-me"></span>
      <span class="row" style="margin:0"><button type="button" class="button" id="e-pw-show">${T('settings.changePassword')}</button><button type="button" class="button" id="e-logout">${T('settings.signOut')}</button></span></div>
      <form id="e-pw" class="pw-form" hidden autocomplete="on">
        <input id="e-pw-name" name="username" autocomplete="username" readonly hidden>
        <div class="fields spread">
          <div class="field"><label for="e-pw-old">${T('settings.currentPassword')}</label><div class="input"><input id="e-pw-old" type="password" autocomplete="current-password" required></div></div>
          <div class="field"><label for="e-pw-new">${T('settings.newPassword')}</label><div class="input"><input id="e-pw-new" type="password" autocomplete="new-password" minlength="10" required></div><div class="info">${T('settings.atLeast10Chars')}</div></div>
          <div class="field"><label for="e-pw-new2">${T('settings.repeatNewPassword')}</label><div class="input"><input id="e-pw-new2" type="password" autocomplete="new-password" minlength="10" required></div></div>
        </div>
        <div id="e-pw-message"></div>
        <div class="actions"><button type="button" class="button" id="e-pw-cancel">${T('common.cancel')}</button><button type="submit" class="button primary">${T('settings.savePassword')}</button></div>
      </form>
      <p class="muted small">${T('settings.passwordHint')} <code>reefserver user NAME</code>.</p></div>
    <div class="card" id="e-exchange"><h2>${T('exchange.title')}</h2>
      <p class="muted small">${T('exchange.intro')}</p>
      <h3>${T('exchange.export')}</h3>
      <div class="fields spread">
        <div class="field"><label for="x-content">${T('exchange.content')}</label><div class="input"><select id="x-content">
          <option value="measurements">${T('exchange.measurements')}</option><option value="icp">${T('exchange.icp')}</option><option value="all">${T('exchange.contentAll')}</option></select></div></div>
        <div class="field"><label for="x-format">${T('exchange.format')}</label><div class="input"><select id="x-format">
          <option value="xlsx">Excel (.xlsx)</option><option value="csv">CSV</option><option value="xml">XML</option><option value="json">JSON</option></select></div></div>
        ${(S.tanks || []).length > 1 ? `<div class="field"><label for="x-scope">${T('exchange.scope')}</label><div class="input"><select id="x-scope">
          <option value="tank">${T('exchange.scopeTank', { name: esc((S.tanks.find(t => t.id === S.overview?.tankId) || S.tanks[0]).name) })}</option><option value="all">${T('exchange.scopeAll')}</option></select></div></div>` : ''}
      </div>
      <div class="actions" style="justify-content:flex-start"><button type="button" class="button" id="x-export">${T('exchange.exportButton')}</button><span id="x-export-message" class="muted small"></span></div>
      <h3>${T('exchange.import')}</h3>
      <p class="muted small">${T('exchange.importIntro')}</p>
      <div class="actions" style="justify-content:flex-start"><label class="button" for="x-file">${T('exchange.chooseFile')}</label>
        <input type="file" id="x-file" accept="${IMPORT_FILE_TYPES}" hidden></div>
      <div id="x-status"></div>
      <h4>${T('import.title')}</h4>
      <p class="muted small">${T('import.intro')}</p>
      <p class="small import-path"><code>~/Library/Containers/com.thallos.de.aCalcAbo/Data/Library/Application Support/AquaCalculator</code></p>
      <p class="muted small">${T('import.finderName')}</p>
      <div class="actions" style="justify-content:flex-start"><label class="button" for="i-files">${T('import.chooseFiles')}</label>
        <input type="file" id="i-files" multiple hidden></div>
      <div id="i-status"></div></div>
    <div class="card" id="e-mcp"><h2>${T('mcp.title')}</h2>
      <p class="muted small">${T('mcp.intro')}</p>
      <p class="small">${INGRESS ? T('mcp.addressIngress') : `${T('mcp.address')} <code>${esc(location.origin)}/mcp</code>`}</p>
      <div id="mcp-keys"></div>
      <div class="actions" style="justify-content:flex-start"><button type="button" class="button" id="mcp-new">${T('mcp.newKey')}</button></div>
      <div id="mcp-created"></div></div>
    <div class="card" id="e-caldav"><h2>${T('caldav.title')}</h2>
      <p class="muted small">${T('caldav.intro')}</p>
      <div id="caldav-box"></div></div>
    <div class="card" id="e-backup"><h2>${T('backup.title')}</h2>
      <p class="muted small" id="b-state"></p>
      <div id="b-keep"></div>
      <div class="actions" style="justify-content:flex-start"><button type="button" class="button" id="b-now">${T('backup.now')}</button><span id="b-message" class="muted small"></span></div>
      <div id="b-list"></div>
      <p class="muted small">${T('backup.downloadHint')}</p>
      <p class="muted small">${T('backup.restoreHint')}</p></div>
    ${S.usage ? `<div class="card" id="e-usage"><h2>${T('usage.title')}</h2><div id="e-usage-body">${usageSettingsHtml(S.usage)}</div></div>` : ''}
    <div class="card" id="e-data"><h2>${T('settings.data')}</h2><p class="muted small">${T('settings.databaseHint')} <a href="api/measurements">/api/measurements</a> · <a href="api/salts">/api/salts</a> · <a href="api/target-ranges">/api/target-ranges</a></p><p class="muted small" id="e-version"></p>
      <div id="e-update">${updateSettingsHtml(S.update)}</div>
      <div class="actions link-buttons" style="justify-content:flex-start"><a class="button" href="${WEBSITE_URL}" target="_blank" rel="noopener"><img class="site-icon" src="icon-192.png" alt="">${T('app.website')}</a>
        <a class="button" href="${REPOSITORY_URL}" target="_blank" rel="noopener">${GITHUB_MARK}${T('app.sourceCode')}</a></div>
      <p class="muted small">${T('settings.support')}</p>
      <div class="actions" style="justify-content:flex-start"><a class="button primary support-button" href="${SUPPORT_URL}" target="_blank" rel="noopener"><img class="kofi-cup" src="kofi-cup.svg" alt="">${T('settings.supportButton').replace('Ko-fi', 'Ko\u2011fi')}</a></div></div>`;

  // a dissolved tank (since 2026-12-11): its own settings (tank, ongoing dosing, water change) are read-only, like in the server;
  // the headings still fold, and putting the tank back in use stays possible under „Manage tanks“
  if (currentTank()?.dissolvedOn) {
    for (const id of ['e-tank', 'e-dosing', 'e-water']) {
      const card = $('#' + id); if (!card) continue;
      const box = document.createElement('fieldset');
      box.className = 'locked'; box.disabled = true;
      box.append(...[...card.children].filter(x => x.tagName !== 'H2'));
      card.append(box);
    }
    $('#e-tank')?.insertAdjacentHTML('beforebegin', `<div class="message info" id="e-dissolved">${T('tanks.dissolvedSettings')}</div>`);
  }
  sectionNavigation(main);
  $('#i-files').addEventListener('change', ev => { const f = [...ev.target.files]; ev.target.value = ''; importAquaCalculator(f); });
  $('#x-format').onchange = exchangeFormatChanged;
  $('#x-export').onclick = exportData;
  $('#x-file').addEventListener('change', ev => { const f = ev.target.files[0]; ev.target.value = ''; if (f) importFile(f); });
  mcpKeys();
  calDAVCard();
  backupCard();
  api('setup').then(st => {
    $('#e-home-address').value = st.homeAddress || ''; $('#e-internet-address').value = st.internetAddress || '';
    $('#e-addresses-save').onclick = async () => {
      try {
        S.setup = await api('server-addresses', { method: 'PUT', body: { homeAddress: $('#e-home-address').value, internetAddress: $('#e-internet-address').value } });
        $('#e-home-address').value = S.setup.homeAddress || ''; $('#e-internet-address').value = S.setup.internetAddress || '';
        $('#e-addresses-message').textContent = T('addresses.saved');
      } catch (err) { $('#e-addresses-message').textContent = err.message; }
    };
  }).catch(() => {});
  // the version in the accent color (since 2026-12-08), so it stands out of the sentence
  api('version').then(v => { const el = $('#e-version'); if (el) el.innerHTML = T('settings.versionWeb', { version: `<span class="version">${esc(v.label || v.version)}</span>`, api: esc(String(v.apiVersion)) }) + ` · <a href="#help/news">${T('news.show')}</a>`; }).catch(() => {});
  updateSettingsEvents();
  usageSettingsEvents();
  // Tanks: show another one, create (then its settings open), delete the shown one
  $('#e-tanks').addEventListener('click', async ev => {
    const show = ev.target.closest('[data-tank]');
    if (show) { switchTank(Number(show.dataset.tank)); return; }
    const form = $('#t-form');
    if (ev.target.id === 't-new') { form.hidden = false; $('#t-new').hidden = true; $('#t-name').focus(); }
    else if (ev.target.id === 't-cancel') { form.hidden = true; $('#t-new').hidden = false; $('#t-message').innerHTML = ''; }
    else if (ev.target.id === 't-dissolve') { $('#t-dissolve-form').hidden = false; ev.target.hidden = true; }
    else if (ev.target.id === 't-dissolve-cancel') { $('#t-dissolve-form').hidden = true; $('#t-dissolve').hidden = false; }
    else if (ev.target.id === 't-dissolve-save' || ev.target.id === 't-reactivate') {
      // dissolve on the chosen day or put back in use (since 2026-12-11); the tank list and the switcher follow after reloading
      const on = ev.target.id === 't-dissolve-save' ? $('#t-dissolved-on').value : null;
      if (ev.target.id === 't-dissolve-save' && !on) return;
      ev.target.disabled = true;
      try {
        const body = { ...S.settings }; if (on) body.dissolvedOn = on; else delete body.dissolvedOn;
        await putSettings(body, S.settings);
        hint(T(on ? 'tanks.dissolved' : 'tanks.reactivated', { name: S.settings.tankName }));
        switchTank(TANK, '#settings');
      } catch (err) { ev.target.disabled = false; hint(err.message); }
    }
    else if (ev.target.id === 't-create') {
      ev.target.disabled = true;
      try {
        const t = await api('tanks', { method: 'POST', body: { name: $('#t-name').value, volume: fromShown(readValue('t-volume'), null, 'volume') ?? 0 } });
        hint(T('tanks.created', { name: t.name }));
        switchTank(t.id, '#settings');
      } catch (err) { $('#t-message').innerHTML = messages([{ level: 'danger', text: err.message }]); ev.target.disabled = false; }
    } else if (ev.target.id === 't-delete') {
      const t = S.tanks.find(x => x.id === TANK);
      if (!t || !confirm(T('tanks.deleteConfirm', { name: t.name, n: t.measurementCount, icp: t.icpCount }))) return;
      try {
        await api('tanks/' + t.id, { method: 'DELETE' });
        hint(T('tanks.deleted', { name: t.name }));
        switchTank(S.tanks.find(x => x.id !== t.id).id, '#settings');
      } catch (err) { hint(err.message); }
    }
  });
  $('#e-language').addEventListener('change', ev => setLanguage(ev.target.value));   // reloads the page
  $('#e-uiScale')?.addEventListener('change', ev => { save('uiScale', +ev.target.value); applyUiScale(); });
  menuSettings();
  $('#e-units').addEventListener('change', ev => { save('units', ev.target.value); location.reload(); });
  // Timer sound per device: changing the sound plays it once (like the Mac app); the volume plays on release
  const preview = () => { timerAudio(); playTimerSound(); };
  $('#e-timerSound').addEventListener('change', ev => { save('timerSound', ev.target.value); preview(); });
  $('#e-timerVolume').addEventListener('input', ev => { save('timerVolume', +ev.target.value); $('#e-timerVolumeValue').textContent = `${fmt(+ev.target.value, 0)} %`; });
  $('#e-timerVolume').addEventListener('change', preview);
  $('#e-timerPlay').addEventListener('click', preview);
  api('me').then(i => { if (i.user) { $('#e-login').hidden = false; sectionNavigation(main); $('#e-me').textContent = T('settings.signedInAs', { name: i.user }); $('#e-pw-name').value = i.user; } }).catch(() => { });
  setTimeout(() => settingsTarget(main));   // after the rest of the page is built
  // Change password (only with a session, i.e. via the internet address)
  const pwClose = () => { $('#e-pw').hidden = true; $('#e-pw').reset(); $('#e-pw-message').innerHTML = ''; $('#e-pw-show').hidden = false; };
  $('#e-pw-show').addEventListener('click', () => { $('#e-pw').hidden = false; $('#e-pw-show').hidden = true; $('#e-pw-old').focus(); });
  $('#e-pw-cancel').addEventListener('click', pwClose);
  $('#e-pw').addEventListener('submit', async ev => {
    ev.preventDefault();
    const statusMessage = (level, text) => { $('#e-pw-message').innerHTML = messages([{ level, text }]); };
    const old = $('#e-pw-old').value, newPassword = $('#e-pw-new').value;
    if (newPassword.length < 10) { statusMessage('warning', T('settings.passwordTooShort')); $('#e-pw-new').focus(); return; }
    if (newPassword !== $('#e-pw-new2').value) { statusMessage('warning', T('settings.passwordsDiffer')); $('#e-pw-new2').select(); return; }
    const button = $('#e-pw button[type=submit]'); button.disabled = true;
    try {
      await api('password', { method: 'POST', body: { old, new: newPassword } });
      pwClose(); hint(T('settings.passwordChanged'));
    } catch (err) { statusMessage('danger', err.message); $('#e-pw-old').select(); }
    finally { button.disabled = false; }
  });
  $('#e-logout').addEventListener('click', async () => {
    if (!confirm(T('settings.signOutConfirm'))) return;
    try { await api('logout', { method: 'POST' }); } catch { }
    S.overview = null; location.hash = '#overview'; show();
  });
  // Test parameters: fixed values (table targetRange) and additional values from home tests (additionalParameter) in one list
  const TP_ORDER = ['calcium', 'magnesium', 'kh', 'potassium', 'nitrate', 'phosphate', 'nh4', 'no2', 'sio4', 'sr', 'iodine', 'boron', 'cu', 'fe',
    'temperature', 'density', 'relativeDensity', 'salinity', 'ph', 'o2', 'orp', 'conductivity'];
  const TP_COLUMN = { min: T('settings.targetFrom'), max: T('settings.targetTo'), scaleMin: T('settings.scaleFrom'), scaleMax: T('settings.scaleTo') };
  let zw = [];
  const tpRows = () => {
    const fixed = S.targetRanges.map(z => { const w = S.parameters[z.parameter]; return { kind: 'fixed', key: z.parameter, name: w.name, short: w.short, unit: w.unit, decimals: w.decimals, tests: w.tests || '', active: z.active !== false, min: z.min, max: z.max, scaleMin: z.scaleMin, scaleMax: z.scaleMax, defaults: z.defaults }; });
    // Lab-only ICP values after all others, in the order of the ICP elements
    const pos = z => { const i = TP_ORDER.indexOf(z.key); return z.labOnly ? 1000 + z.order : i < 0 ? 999 : i; };
    return fixed.concat(zw.map(z => ({ ...z, kind: 'additional' }))).sort((a, b) => pos(a) - pos(b));
  };
  // Changed by hand: target range or scale differs from the default delivered by the server (`defaults`)
  const TP_FIELDS = ['min', 'max', 'scaleMin', 'scaleMax'];
  const tpCustom = z => !!z.defaults && TP_FIELDS.some(k => { const a = z[k] ?? null, b = z.defaults[k] ?? null; return a === null || b === null ? a !== b : Math.abs(a - b) > 1e-9; });
  const tpDefaultText = z => {
    const d = z.defaults || {}, range = (a, b) => a == null && b == null ? '–' : `${a == null ? '' : fmt(a, z.decimals)}–${b == null ? '' : fmt(b, z.decimals)}`;
    return T('settings.resetToDefaultHint', { range: range(d.min, d.max), scale: range(d.scaleMin, d.scaleMax), unit: z.unit });
  };
  const tpRender = () => {
    $('#tp-list').innerHTML = tpRows().map((z, i, list) => {
      // Heading before the lab-only ICP values, with the basis of their default ranges
      const group = z.labOnly && !list[i - 1]?.labOnly ? `<tr class="tp-group"><td colspan="5"><h3>${T('settings.icpValues')}</h3><p class="muted small">${T('icp.idealDefaultsBasis')}</p></td></tr><tr class="tp-head"><th>${T('common.value')}</th><th>${T('settings.targetFrom')}</th><th>${T('settings.to')}</th><th>${T('settings.scaleFrom')}</th><th>${T('settings.to')}</th></tr>` : '';
      const dotDecimal = z.key === 'density' || z.key === 'relativeDensity' ? 1 : 0;
      // Values linked to an ICP element stay editable when switched off: their target range is the ICP ideal range
      const linked = !!(z.icp || ICP_FIXED[z.key]);
      const inp = k => `<td data-l="${TP_COLUMN[k]}"><input class="num tp" data-kind="${z.kind}" data-key="${z.key}" data-k="${k}" data-dot-decimal="${dotDecimal}" data-linked="${linked ? 1 : 0}" inputmode="decimal" aria-label="${esc(z.name)} ${TP_COLUMN[k]}" value="${esc(inputText(z[k], z.decimals + 2))}" ${z.active || linked ? '' : 'disabled'}></td>`;
      const short = z.short && z.short !== z.name ? esc(z.short) + (z.unit ? ' · ' : '') : '';
      // Home tests as a separate row across the full width, manufacturers separated by „|“
      // Test kit with instructions in the „Tests“ tab → link there
      const kitText = k => { const t = testForKit(z.key, k); return t ? `<a href="#test/${encodeURIComponent(t.id)}" title="${T('settings.openTestInstructions')}: ${esc(testName(t))}">${esc(k)}</a>` : esc(k); };
      const tests = z.tests ? z.tests.split(/,\s*/).map((k, i, l) => `<span class="kit">${kitText(k)}${i < l.length - 1 ? ' <span class="divider">|</span>' : ''}</span>`).join(' ') : '';
      return `${group}<tr class="${z.active ? '' : 'muted'}${tests ? ' with-tests' : ''}" data-key="${z.key}"><td><label class="switch" style="padding:0"><input type="checkbox" class="tp-on" data-kind="${z.kind}" data-key="${z.key}" ${z.active ? 'checked' : ''}>
        <span>${esc(z.name)} <span class="muted small">${short}${esc(z.unit)}</span></span></label>
        <button type="button" class="link tp-reset" data-kind="${z.kind}" data-key="${z.key}" title="${esc(tpDefaultText(z))}" ${tpCustom(z) ? '' : 'hidden'}>↺ ${T('settings.resetToDefault')}</button></td>
        ${inp('min')}${inp('max')}${inp('scaleMin')}${inp('scaleMax')}</tr>
        ${tests ? `<tr class="tests-row${z.active ? '' : ' muted'}" data-key="${z.key}"><td colspan="5"><div class="kits">${tests}</div></td></tr>` : ''}`;
    }).join('');
  };
  const tpObject = el => el.dataset.kind === 'fixed' ? S.targetRanges.find(x => x.parameter === el.dataset.key) : zw.find(x => x.key === el.dataset.key);
  // Only the values changed on this page are sent (code review 23): the whole list would undo changes another device made meanwhile
  let tpBase = { fixed: structuredClone(S.targetRanges), extra: [] };
  const tpChanged = (list, base, key) => list.filter(x => !sameValue(x, base.find(b => b[key] === x[key])));
  const tpPersist = debounce(async () => {
    try {
      const fixed = tpChanged(S.targetRanges, tpBase.fixed, 'parameter'), extra = tpChanged(zw, tpBase.extra, 'key');
      if (!fixed.length && !extra.length) return;
      const sent = { fixed: structuredClone(fixed), extra: structuredClone(extra) };
      const [f, x] = await Promise.all([fixed.length ? api('target-ranges', { method: 'PUT', body: sent.fixed }) : null,
                                        extra.length ? api('additional-parameters', { method: 'PUT', body: sent.extra }) : null]);
      // the server's lists become the base; an entry edited while saving keeps the edit (it differs from the base and goes next time)
      const merge = (local, server, base, sentList, key) => server.map(z => {
        const l = local.find(y => y[key] === z[key]), before = sentList.find(y => y[key] === z[key]) ?? base.find(y => y[key] === z[key]);
        return l && before && !sameValue(l, before) ? l : z;
      });
      if (f) { S.targetRanges = merge(S.targetRanges, f, tpBase.fixed, sent.fixed, 'parameter'); tpBase.fixed = structuredClone(f); }
      if (x) { const m = merge(zw, x, tpBase.extra, sent.extra, 'key'); zw.splice(0, zw.length, ...m); tpBase.extra = structuredClone(x); }
      S.overview = await api('overview'); S.parameters = Object.fromEntries(S.overview.parameters.map(w => [w.id, w]));
      S.icp = await api('icp');   // ICP ranges from the settings change with the target ranges
      hint(T('settings.testParametersSaved'));
    } catch (err) { hint(err.message); }
  }, 600);
  tpRender();
  api('additional-parameters').then(l => { zw = l; tpBase.extra = structuredClone(l); tpRender(); }).catch(err => hint(err.message));
  $('#tp-list').addEventListener('input', ev => {
    const el = ev.target; if (!el.classList.contains('tp')) return;
    const o = tpObject(el); o[el.dataset.k] = read(el.value, el.dataset.dotDecimal === '1');
    const reset = $(`.tp-reset[data-key="${el.dataset.key}"]`); if (reset) reset.hidden = !tpCustom(o);
    tpPersist();
  });
  // Reset target range and scale of a value to the default (switch state stays)
  $('#tp-list').addEventListener('click', ev => {
    const el = ev.target.closest('.tp-reset'); if (!el) return;
    const o = tpObject(el); if (!o?.defaults) return;
    for (const k of TP_FIELDS) o[k] = o.defaults[k] ?? null;
    tpRender(); tpPersist();
  });
  $('#tp-list').addEventListener('change', ev => {
    const el = ev.target; if (!el.classList.contains('tp-on')) return;
    const o = tpObject(el), on = el.checked;
    if (el.dataset.kind === 'fixed') o.active = on ? null : false; else o.active = on;
    $$(`#tp-list tr[data-key="${el.dataset.key}"]`).forEach(tr => tr.classList.toggle('muted', !on));
    $$('input.tp', el.closest('tr')).forEach(i => i.disabled = !on && i.dataset.linked !== '1');
    tpPersist();
  });
  // Parts of the tank and total volume (calculated or by hand). Calculation like ReefCore.TankVolume (display only;
  // the server calculates itself on saving): outer dimensions − 2 × wall, dividers − n × wall, × water level, − deduction %.
  e.tankParts = e.tankParts || [];
  const btCalculate = t => {
    if (!t.fromDimensions || !(t.length > 0 && t.width > 0 && t.fillHeight > 0)) return null;
    const w = Math.max(0, t.wallThickness || 0) / 10, n = Math.max(0, t.dividers || 0);
    const li = t.length - (t.outerDimensions ? 2 * w : 0) - n * w, wi = t.width - (t.outerDimensions ? 2 * w : 0);
    if (li <= 0 || wi <= 0) return null;
    const gross = li * wi * t.fillHeight / 1000, deduction = Math.min(95, Math.max(0, t.deductionPercent || 0));
    return { li, wi, gross, net: gross * (1 - deduction / 100), deduction };
  };
  const effective = t => t.fromDimensions ? btCalculate(t)?.net ?? null : t.volume ?? null;
  const gross = t => t.fromDimensions ? btCalculate(t)?.gross ?? null : t.volume ?? null;
  const btResultText = t => {
    if (!t.fromDimensions) return '';
    const r = btCalculate(t);
    if (!r) return T('settings.enterDimensions');
    return T('settings.insideGross', { l: fmt(toShown(r.li, 'length'), 1), b: `${fmt(toShown(r.wi, 'length'), 1)} ${LENGTH_UNIT}`, v: waterVolume(r.gross, 1) }) + (r.deduction ? ' · ' + T('settings.netVolume', { v: waterVolume(r.net, 1), p: fmt(r.deduction, 1) }) : '');
  };
  // Share of the water change in the effective volume (and per week, converted linearly)
  const showWaterChange = () => {
    const a = waterChangeShare(e), t = e.waterChangeIntervalDays;
    $('#wc-share').textContent = a != null ? T('settings.shareOfEffective', { p: fmt(a, 1), v: waterVolume(e.volume) }) : '';
    $('#wc-week').textContent = a != null && t > 0 ? T('common.sharePerWeek', { p: fmt(a * 7 / t, 1) }) : '';
  };
  const showVolume = () => {
    const computed = e.volumeCalculated !== false, parts = e.tankParts.filter(t => t.counts !== false && effective(t) != null);
    const sum = parts.reduce((s, t) => s + effective(t), 0), grossSum = parts.reduce((s, t) => s + gross(t), 0);
    const inp = $('#e-volume'); inp.readOnly = computed; inp.closest('.input').classList.toggle('read-only', computed);
    if (computed) { e.volume = Math.round(sum); inp.value = inputText(toShown(e.volume, 'volume'), volumeDecimals(0)); }   // whole liters like the server
    $('#e-volume-info').textContent = parts.length
      ? (computed ? '' : T('settings.partsCombined') + ' ') + parts.map(t => `${shownText(t, 'name') || T('settings.part')} ${waterVolume(effective(t))}`).join(' + ')
        + (computed ? '' : ` = ${waterVolume(sum)}`) + (grossSum - sum > 0.5 ? ' ' + T('settings.grossVolume', { v: waterVolume(grossSum) }) : '')
      : (computed ? T('settings.noPartWithVolume') : '');
    showWaterChange();
  };
  // kind of the shown unit per field of a part (gallons and inches on imperial)
  const PART_UNIT = { volume: 'volume', length: 'length', width: 'length', fillHeight: 'length', wallThickness: 'wall' };
  const numberField = (t, i, k, title, unit = '', decimals = 1, extra = '') => `<div class="field part-dim"><label for="part-${k}${i}">${title}</label><div class="input"><input id="part-${k}${i}" data-k="${k}" class="num" inputmode="decimal" value="${esc(inputText(PART_UNIT[k] ? toShown(t[k], PART_UNIT[k]) : t[k], decimals))}">${unit ? `<span class="unit">${unit}</span>` : ''}${extra}</div></div>`;
  let btRender = () => {
    $('#part-list').innerHTML = e.tankParts.map((t, i) => `<div class="dos-row part-row${t.fromDimensions ? ' part-calculate' : ''}" data-i="${i}">
      <div class="field part-name"><label for="part-n${i}">${T('settings.label')}</label><div class="input"><input id="part-n${i}" data-k="name" list="part-names" maxlength="${MAXLEN.tank}" value="${esc(shownText(t, 'name'))}" placeholder="${T('settings.exampleRefugium')}"></div></div>
      <div class="field part-kind"><label for="part-a${i}">${T('settings.volume')}</label><select id="part-a${i}" data-k="fromDimensions"><option value="0" ${t.fromDimensions ? '' : 'selected'}>${T('settings.enterVolume')}</option><option value="1" ${t.fromDimensions ? 'selected' : ''}>${T('settings.fromDimensions')}</option></select></div>
      ${t.fromDimensions
        ? `<div class="field part-dimkind"><label for="part-m${i}">${T('settings.dimensions')}</label><select id="part-m${i}" data-k="outerDimensions"><option value="0" ${t.outerDimensions ? '' : 'selected'}>${T('settings.inside')}</option><option value="1" ${t.outerDimensions ? 'selected' : ''}>${T('settings.outside')}</option></select></div>`
        : '<div class="part-dimkind"></div>'}
      <button type="button" class="button dos-remove" aria-label="${T('settings.removeName', { name: esc(shownText(t, 'name') || T('settings.part')) })}" title="${T('settings.remove')}">✕</button>
      ${t.fromDimensions
        ? numberField(t, i, 'length', T('settings.length'), LENGTH_UNIT) + numberField(t, i, 'width', T('settings.width'), LENGTH_UNIT) + numberField(t, i, 'fillHeight', T('settings.waterLevel'), LENGTH_UNIT)
          + numberField(t, i, 'wallThickness', T('settings.wall'), WALL_UNIT, IMPERIAL ? 2 : 1) + numberField(t, i, 'dividers', T('settings.dividers'), '', 0) + numberField(t, i, 'deductionPercent', T('settings.deduction'), '%', 1, HELP_BUTTON('help-in-field')) + HELP_BUTTON('part-help')
          + `<p class="part-result muted small">${esc(btResultText(t))}</p>`
        : numberField(t, i, 'volume', T('settings.waterVolume'), VOLUME_UNIT, volumeDecimals(1))}
      <label class="switch part-counts"><input type="checkbox" data-k="counts" ${t.counts !== false ? 'checked' : ''}><span>${T('settings.counts')}</span></label>
      <div class="field dos-remark part-remark"><div class="input"><textarea id="part-b${i}" data-k="remark" rows="1" aria-label="${T('settings.noteOn', { name: esc(shownText(t, 'name') || T('settings.thisPart')) })}" placeholder="${T('settings.partNotePlaceholder')}">${esc(remarkShown(t))}</textarea></div></div>
    </div>`).join('') || `<p class="muted">${T('settings.noPartYet')}</p>`;
  };
  const btChange = ev => {
    const el = ev.target, row = el.closest('.part-row'); if (!row || !el.dataset.k) return;
    const i = +row.dataset.i, t = e.tankParts[i], k = el.dataset.k;
    if (k === 'counts') t.counts = el.checked;
    else if (k === 'name') { setShownText(t, 'name', el.value); t.name = t.name || ''; }   // name in several languages too (2026-12-06)
    else if (k === 'remark') { setRemarkShown(t, el.value); dosHeight(el); }
    else if (k === 'fromDimensions' || k === 'outerDimensions') {
      t[k] = el.value === '1';
      // When switching to “from dimensions” with an entered volume, lose nothing: the volume stays saved
      btRender(); $(`#part-${k === 'fromDimensions' ? 'a' : 'm'}${i}`).focus();
    } else {
      const v = read(el.value);
      t[k] = k === 'dividers' ? (v == null ? null : Math.max(0, Math.round(v))) : PART_UNIT[k] ? fromShown(v, t[k], PART_UNIT[k]) : v;
      const p = $('.part-result', row); if (p) p.textContent = btResultText(t);
    }
    showVolume(); persist();
  };
  $('#part-list').addEventListener('input', ev => { if (ev.target.tagName !== 'SELECT') btChange(ev); });
  $('#part-list').addEventListener('change', ev => { if (ev.target.tagName === 'SELECT' || ev.target.type === 'checkbox') btChange(ev); });
  $('#part-list').addEventListener('click', ev => {
    if (ev.target.closest('[data-help="deduction"]')) { showHelp(T('settings.deductionTitle'), HELP_DEDUCTION); return; }
    const b = ev.target.closest('.dos-remove'); if (!b) return;
    const i = +b.closest('.part-row').dataset.i, t = e.tankParts[i];
    if ((t.name || effective(t) != null) && !confirm(T('settings.removeConfirm', { name: shownText(t, 'name') || T('settings.part') }))) return;
    e.tankParts.splice(i, 1); btRender(); showVolume(); persist();
  });
  $('#part-new').addEventListener('click', () => {
    e.tankParts.push({ name: '', fromDimensions: false, volume: null, length: null, width: null, fillHeight: null, outerDimensions: false,
      wallThickness: null, dividers: null, deductionPercent: null, counts: true, remark: null });
    btRender(); $(`#part-n${e.tankParts.length - 1}`).focus();
  });
  $('#e-volumeKind').addEventListener('change', ev => { e.volumeCalculated = ev.target.value === 'calculated'; showVolume(); persist(); });

  // Ongoing dosing (since 2026-11-27): one block per product and form with a line per component, saved with the other settings
  e.dosings = e.dosings || [];
  const rhythmSelect = (id, v) => `<select id="${id}" data-k="rhythm" aria-label="${T('settings.frequency')}">${Object.entries(RHYTHM).map(([k, t]) => `<option value="${k}" ${k === v ? 'selected' : ''}>${t}</option>`).join('')}</select>`;
  let dosRender = () => {
    $('#dos-list').innerHTML = e.dosings.map((d, i) => {
      const pr = productById(d.product), f = pr?.forms.find(x => x.id === d.form) || pr?.forms[0], free = !pr;
      const title = free
        ? `<div class="input dos-free"><input id="dos-m${i}" data-k="agent" value="${esc(d.agent)}" maxlength="${MAXLEN.product}" placeholder="${T('settings.exampleName', { name: 'Red Sea NO3:PO4-X' })}" aria-label="${T('common.product')}"><button type="button" class="dos-pick" aria-haspopup="true" ${iconLabel(T('settings.chooseFromCatalogue'))}>☰ ▾</button></div>`
        : `<button type="button" class="agent-pick dos-pick" aria-haspopup="true" ${iconLabel(T('settings.chooseFromCatalogue'))}><span>${esc(pr.name)}</span><span class="agent-chevron" aria-hidden="true">▾</span></button>`;
      const tag = free ? `<span class="dos-tag">${T('settings.freeProduct')}</span>` : '';   // no „Kombi“ tag (since 2026-11-29: tidier, the components show it)
      // several forms: segments, on the iPhone a select box instead (since 2026-11-29, CSS .dos-form-select; saves a line)
      const forms = pr && pr.forms.length > 1 ? `<div class="seg dos-form" role="group" aria-label="${T('dosing.form')}">${pr.forms.map(x => `<button type="button" data-v="${esc(x.id)}" aria-pressed="${x.id === f.id}">${esc(x.label)}</button>`).join('')}</div>`
        + `<select class="dos-form-select" aria-label="${T('dosing.form')}">${pr.forms.map(x => `<option value="${esc(x.id)}" ${x.id === f.id ? 'selected' : ''}>${esc(x.label)}</option>`).join('')}</select>` : pr ? `<span class="muted small">${esc(f.label)}</span>` : '';
      const parts = d.parts.map((q, k) => {
        const c = f?.components.find(x => x.id === q.component);
        // entries taken over without a unit (e.g. Bio-Magnesium powder): unit of the catalog component (saved with the next change)
        if (!q.unit && c) q.unit = ({ ml: 'ml', g: 'g', measuringScoop: 'scoops' })[c.unit] || c.unit;
        const name = free ? (d.parts.length > 1 ? `<div class="input"><input data-k="pname" value="${esc(q.name)}" maxlength="${MAXLEN.product}" placeholder="${T('settings.componentName')}" aria-label="${T('settings.componentName')}"></div>` : `<span class="muted small">${T('settings.amountAndFrequency')}</span>`) : `<b>${esc(c?.name || q.name)}</b>${c?.parameter.length ? `<small>${c.parameter.map(p => PARAM[p].name).join(' · ')}</small>` : ''}`;
        return `<div class="dos-part" data-k2="${k}"><div class="dos-comp">${name}</div>
          <div class="input dos-amount"><input data-k="amount" class="num" inputmode="${wholeUnit(q.unit) ? 'numeric' : 'decimal'}" value="${esc(inputText(q.amount, wholeUnit(q.unit) ? 0 : 2))}" aria-label="${T('settings.amount')}"></div>
          <div class="input dos-unit"><input data-k="unit" list="dos-units" value="${esc(unitLabel(q.unit))}" aria-label="${T('settings.unit')}"></div>
          ${rhythmSelect(`dos-r${i}-${k}`, q.rhythm)}
          ${free && d.parts.length > 1 ? `<button type="button" class="dos-part-remove" ${iconLabel(T('settings.removeComponent'))}>✕</button>` : '<span></span>'}</div>`;
      }).join('');
      return `<div class="dos-block" data-i="${i}"><div class="dos-head"><div class="dos-title">${title}</div>${tag}${forms}
          <span class="dos-tools">${e.dosings.length > 1 ? `<span class="dos-move"><button type="button" class="dos-up" ${i === 0 ? 'disabled' : ''} ${iconLabel(T('settings.dosingMoveUp'))}>↑</button><button type="button" class="dos-down" ${i === e.dosings.length - 1 ? 'disabled' : ''} ${iconLabel(T('settings.dosingMoveDown'))}>↓</button></span>` : ''}
          <button type="button" class="dos-remove" ${iconLabel(T('settings.removeName', { name: d.agent || T('common.product') }))}>✕</button></span></div>
        ${f?.recipe ? `<p class="muted small dos-recipe">${esc(f.recipe)}</p>` : ''}
        ${parts}
        ${free ? `<button type="button" class="button dos-part-new">${T('settings.addComponent')}</button>` : ''}
        <div class="input dos-remark"><textarea id="dos-b${i}" data-k="remark" rows="1" aria-label="${T('settings.noteOn', { name: esc(d.agent || T('settings.thisProduct')) })}" placeholder="${T('settings.dosingNotePlaceholder')}">${esc(remarkShown(d))}</textarea></div>
      </div>`;
    }).join('') || `<p class="muted">${T('settings.noProductYet')}</p>`;
  };
  // Remark grows with the text (Safari does not support field-sizing everywhere)
  const dosHeight = t => { t.style.height = 'auto'; t.style.height = Math.max(44, t.scrollHeight + 2) + 'px'; };
  const dosRenderPrev = dosRender;
  dosRender = () => { dosRenderPrev(); $$('#dos-list textarea').forEach(dosHeight); };
  dosRender();
  const btRenderPrev = btRender;
  btRender = () => { btRenderPrev(); $$('#part-list textarea').forEach(dosHeight); };
  btRender(); showVolume();
  const UNIT_OF = { ml: 'ml', g: 'g', measuringScoop: 'scoops' };
  /** Parts for a product's form: one per component, amounts and rhythm kept where the component was already there. */
  const partsFor = (f, old = []) => f.components.map(c => {
    const o = old.find(q => q.component === c.id);
    return { component: c.id, name: c.name, amount: o?.amount ?? null, unit: UNIT_OF[c.unit] || c.unit, rhythm: o?.rhythm || 'day' };
  });
  const setProduct = (d, id) => {
    const pr = productById(id); if (!pr) return;
    const f = (d.product === pr.id && pr.forms.find(x => x.id === d.form)) || pr.forms[0];
    Object.assign(d, { agent: pr.name, product: pr.id, form: f.id, parts: partsFor(f, d.product === pr.id ? d.parts : []) });
  };
  const dosChange = ev => {
    const el = ev.target, block = el.closest('.dos-block'); if (!block || !el.dataset.k) return;
    if (el.tagName === 'TEXTAREA') dosHeight(el);
    const d = e.dosings[+block.dataset.i], k = el.dataset.k, q = d.parts[+el.closest('.dos-part')?.dataset.k2];
    if (k === 'agent') { d.agent = el.value; if (!d.product && d.parts.length === 1) d.parts[0].name = el.value; }   // a free product with one part: the part is the product
    else if (k === 'remark') setRemarkShown(d, el.value);
    else if (q && k === 'amount') { const v = read(el.value); q.amount = v != null && wholeUnit(q.unit) ? Math.round(v) : v; }
    else if (q && k === 'unit') { q.unit = unitId(el.value); if (q.amount != null && wholeUnit(q.unit)) q.amount = Math.round(q.amount); }
    else if (q && k === 'rhythm') q.rhythm = el.value;
    else if (q && k === 'pname') q.name = el.value;
    persist();
  };
  $('#dos-list').addEventListener('input', dosChange);
  $('#dos-list').addEventListener('change', ev => {
    if (ev.target.matches('.dos-form-select')) {   // form chosen in the select box (iPhone)
      const d = e.dosings[+ev.target.closest('.dos-block').dataset.i], f = productById(d.product)?.forms.find(x => x.id === ev.target.value);
      if (f) { d.form = f.id; d.parts = partsFor(f, d.parts); dosRender(); persist(); }
      return;
    }
    if (ev.target.tagName === 'SELECT') dosChange(ev);
    // whole units: show the rounded amount when leaving the field (amount field, or the unit changed to scoops/capsules/drops)
    const part = ev.target.closest('.dos-part'), amount = part?.querySelector('input[data-k="amount"]'), unit = part?.querySelector('input[data-k="unit"]');
    if (amount && unit && wholeUnit(unit.value)) { const v = read(amount.value); if (v != null) amount.value = inputText(Math.round(v), 0); amount.inputMode = 'numeric'; }
  });
  $('#dos-list').addEventListener('click', ev => {
    const block = ev.target.closest('.dos-block'); if (!block) return;
    const i = +block.dataset.i, d = e.dosings[i];
    const pick = ev.target.closest('.dos-pick');
    if (pick) { openAgentMenu(pick, d.product, id => { setProduct(d, id); dosRender(); persist(); }); return; }
    const fb = ev.target.closest('.dos-form button');
    if (fb) { const f = productById(d.product)?.forms.find(x => x.id === fb.dataset.v); if (f) { d.form = f.id; d.parts = partsFor(f, d.parts); dosRender(); persist(); } return; }
    if (ev.target.closest('.dos-part-new')) { if (d.parts.length === 1 && d.parts[0].name === d.agent) d.parts[0].name = ''; d.parts.push({ component: null, name: '', amount: null, unit: d.parts.at(-1)?.unit || 'ml', rhythm: 'day' }); dosRender(); persist(); return; }
    const partX = ev.target.closest('.dos-part-remove');
    if (partX) { d.parts.splice(+partX.closest('.dos-part').dataset.k2, 1); dosRender(); persist(); return; }
    // order only (since 2026-11-29): the dosing note ignores the order, so moving is no change of the dosing
    const mv = ev.target.closest('.dos-up, .dos-down');
    if (mv) { const j = i + (mv.classList.contains('dos-up') ? -1 : 1); if (j < 0 || j >= e.dosings.length) return;
      [e.dosings[i], e.dosings[j]] = [e.dosings[j], e.dosings[i]]; dosRender(); persist();
      $(`#dos-list .dos-block[data-i="${j}"] .${mv.classList.contains('dos-up') ? 'dos-up' : 'dos-down'}`)?.focus(); return; }
    if (!ev.target.closest('.dos-remove')) return;
    if ((d.agent || d.parts.some(q => q.amount != null)) && !confirm(T('settings.removeDosingConfirm', { name: d.agent || T('common.product') }))) return;
    e.dosings.splice(i, 1); dosRender(); persist();
  });
  $('#dos-new').addEventListener('click', ev => openAgentMenu(ev.currentTarget, null, id => {
    const d = { agent: '', product: null, form: null, parts: [], remark: null };
    setProduct(d, id); e.dosings.push(d); dosRender(); persist();
  }));
  // Ongoing dosing as a note with the changes since the last such note (since 2026-11-28); sends the dosing shown here
  // Water change as a series in the calendar; the same UID per tank, so adding it again replaces it (Apple Calendar)
  $('#e-calendar').addEventListener('click', () => {
    const days = Math.round(e.waterChangeIntervalDays || 0);
    if (days < 1) { hint(T('calendar.noInterval')); return; }
    const salt = S.salts.find(x => x.id === e.defaultSalt)?.name;
    calendarDialog(T('calendar.waterChangeHeading'), T('calendar.waterChangeSummary', { days, volume: waterVolume(e.waterChangeLiters) }), {
      title: '💦' + (S.tanks.length > 1 ? T('calendar.waterChangeTitleTank', { tank: e.tankName }) : T('calendar.waterChangeTitle')),
      notes: T('calendar.waterChangeNotes', { volume: waterVolume(e.waterChangeLiters) }) + (salt ? ` · ${salt}` : ''),
      every: String(days), uid: waterChangeUid() }, waterChangeCalendar);
  });
  // The series in a connected CalDAV calendar, shown here too (since 2026-12-16), with a button to remove it
  const waterChangeUid = () => `water-change-${pageTank ?? S.overview?.tankId ?? 1}`;
  const waterChangeCalendar = async () => {
    const box = $('#e-calendar-state'); if (!box) return;
    const st = await api('caldav').catch(() => null), x = st?.connected && st.entries.find(z => z.uid === waterChangeUid());
    box.innerHTML = x ? calDAVEntryBox(st, x) : '';
    if (x) $('[data-remove]', box).onclick = async () => {
      try { await api('caldav/entries/' + encodeURIComponent(x.uid), { method: 'DELETE' }); waterChangeCalendar(); } catch (err) { hint(err.message); }
    };
  };
  waterChangeCalendar();
  $('#dos-note').addEventListener('click', async () => {
    try {
      await api('dosing-note', { method: 'POST', body: { dosings: e.dosings.filter(d => (d.agent || '').trim()) } });
      S.measurements = await api('measurements'); hint(T('settings.dosingNoteSaved'));
    } catch (err) { hint(err.message); }
  });
  $('#dos-new-free').addEventListener('click', () => {
    e.dosings.push({ agent: '', product: null, form: null, parts: [{ component: null, name: '', amount: null, unit: 'ml', rhythm: 'day' }], remark: null });
    dosRender(); $(`#dos-m${e.dosings.length - 1}`).focus();
  });
  const persist = debounce(() => saveSettings(async r => {
    if (pageTank === TANK) await reloadAgents();
    hint(T('common.saved'));
    const t = S.tanks.find(x => x.id === pageTank);
    if (t && (t.name !== r.tankName || t.volume !== r.volume)) { t.name = r.tankName; t.volume = r.volume; tankBar(); }
  }), 600);
  const ifNumber = (id, fn) => { const v = readValue(id); if (v != null) fn(v); };
  $('#settings').addEventListener('input', ev => {
    const id = ev.target.id;
    if (ev.target.closest('#tp-list') || ev.target.closest('#dos-list') || ev.target.closest('#part-list') || ev.target.closest('#own-list')) return;   // handled separately (test parameters, dosing)
    if (id === 'e-tankName') e.tankName = ev.target.value;
    if (id === 'e-tankType') e.tankType = ev.target.value;
    if (id === 'e-setupDate') e.setupDate = ev.target.value || null;
    for (const k of ['volume', 'waterChangeLiters', 'waterChangeIntervalDays', 'batchLiters', 'targetSalinity', 'maxSalinityPerDay']) if (id === 'e-' + k) ifNumber(id, v => e[k] = ['volume', 'waterChangeLiters', 'batchLiters'].includes(k) ? fromShown(v, e[k], 'volume') : v);
    if (['e-volume', 'e-waterChangeLiters', 'e-waterChangeIntervalDays'].includes(id)) showWaterChange();
    // the own Balling batch and its magnesium mix are set in the dosing calculator (since 2026-12-06); here only the purity
    if (id === 'e-purityPercent') ifNumber(id, v => { m.purityPercent = v; });
    if (id === 'e-gCalcium') ifNumber(id, v => g.calcium = v);
    if (id === 'e-gMagnesium') ifNumber(id, v => g.magnesium = v);
    if (id === 'e-gKh') ifNumber(id, v => g.kh = v);
    persist();
  });
  $('#settings').addEventListener('change', ev => {
    if (ev.target.id === 'e-defaultSalt') { e.defaultSalt = ev.target.value; persist(); }
    if (ev.target.id === 'e-doseStepMl') { m.doseStepMl = Number(ev.target.value); persist(); }
  });

  // Own additives (since 2026-11-28): name, catalog additive it acts like with strength, unit, recipe per batch and notes;
  // saved in the agent settings (all tanks and devices)
  m.ownAdditives = m.ownAdditives || [];
  // the catalog additives themselves, not the derived solutions of the chemicals (`<id>@solution`, not in the catalog)
  const catalogAdditives = () => S.products.flatMap(p => p.forms).map(f => f.additive).filter(a => a && a.category !== 'own' && !a.id.endsWith('@solution'));
  /** „Ansetzen“ (since 2026-11-30): from 600 px two columns wide with the long text, on the phone one column with the short text and the
   * long one as tooltip, so two fields still fit side by side (the long text was cut off in one column). */
  const basisLong = b => T(b === 'water' ? 'settings.ownBasisWater' : 'settings.ownBasisSolution');
  const basisText = b => PHONE_WIDTH.matches ? T(b === 'water' ? 'settings.ownBasisWaterShort' : 'settings.ownBasisSolutionShort') : basisLong(b);
  const ownRender = () => {
    const opts = sel => `<option value="">${T('settings.ownBasedOnNone')}</option>` + catalogAdditives().map(a => `<option value="${esc(a.id)}" ${a.id === sel ? 'selected' : ''}>${esc(a.name)}</option>`).join('');
    $('#own-list').innerHTML = m.ownAdditives.map((a, i) => {
      const part = a.mix?.parts?.[0] || { liters: 1, basis: 'solution', items: [] };
      return `<fieldset class="own-additive" data-i="${i}"><legend>${esc(ownTitle(a))}</legend>
        <div class="fields">
          <div class="field wide"><label for="own-name-${i}">${T('common.name')}</label><input id="own-name-${i}" data-k="name" value="${esc(ownGet(a, 'name'))}" maxlength="${MAXLEN.name}"></div>
          <div class="field wide"><label for="own-maker-${i}">${T('settings.ownManufacturer')}</label><input id="own-maker-${i}" data-k="manufacturer" value="${esc(a.manufacturer || '')}" maxlength="${MAXLEN.manufacturer}" placeholder="${esc(T('settings.ownManufacturerHint'))}"></div>
          <div class="field wide"><label for="own-base-${i}">${T('settings.ownBasedOn')}</label><select id="own-base-${i}" data-k="basedOn">${opts(a.basedOn)}</select></div>
          ${field(`own-strength-${i}`, T('settings.ownStrength'), a.strength ?? 100, '%', { decimals: 1 })}
          <div class="field"><label for="own-unit-${i}">${T('settings.unit')}</label><select id="own-unit-${i}" data-k="unit">${['ml', 'g', 'drops'].map(u => `<option value="${u}" ${u === a.unit ? 'selected' : ''}>${esc(unitLabel(u))}</option>`).join('')}</select></div>
          ${field(`own-liters-${i}`, T('settings.ownRecipeVolume'), part.liters, 'l', { decimals: 3 })}
          <div class="field basis-field"><label for="own-basis-${i}">${T('settings.ownRecipeBasis')}</label><select id="own-basis-${i}" data-k="basis" title="${esc(basisLong(part.basis))}">${['solution', 'water'].map(b => `<option value="${b}" title="${esc(basisLong(b))}" ${part.basis === b ? 'selected' : ''}>${basisText(b)}</option>`).join('')}</select></div>
        </div>
        <h3>${T('settings.ownIngredients')}</h3>
        ${part.items.map((x, k) => `<div class="own-item" data-k="${k}"><input aria-label="${esc(T('common.name'))}" data-f="name" maxlength="${MAXLEN.name}" value="${esc(ltextMix(x.name))}">
          <input class="num" inputmode="decimal" aria-label="${esc(T('settings.amount'))}" data-f="amount" value="${esc(inputText(x.amount, 3))}">
          <select aria-label="${esc(T('settings.unit'))}" data-f="unit">${['g', 'ml'].map(u => `<option ${u === x.unit ? 'selected' : ''}>${u}</option>`).join('')}</select>
          <div class="input"><input class="num" inputmode="decimal" aria-label="${esc(T('settings.ingredientPercent'))}" title="${esc(T('settings.ingredientPercentHint'))}" data-f="percent" value="${esc(inputText(x.percent, 1))}"><span class="unit">%</span></div>
          <button type="button" class="button icon-only own-item-del" title="${esc(T('settings.removeIngredient'))}" aria-label="${esc(T('settings.removeIngredient'))}">✕</button></div>`).join('')}
        <div class="actions"><button type="button" class="button own-item-add">${T('settings.addIngredient')}</button></div>
        <div class="field wide"><label for="own-notes-${i}">${T('settings.ownNotes')}</label><textarea id="own-notes-${i}" data-k="notes" rows="4">${esc((a.mix?.notes || []).map(ltextMix).join('\n'))}</textarea></div>
        <div class="field wide"><label for="own-warnings-${i}">${T('settings.ownWarnings')}</label><textarea id="own-warnings-${i}" data-k="warnings" rows="3">${esc((a.mix?.warnings || []).map(ltextMix).join('\n'))}</textarea><div class="info">${T('settings.ownWarningsHint')}</div></div>
        <div class="field wide"><label for="own-recipe-notes-${i}">${T('settings.ownRecipeNotes')}</label><textarea id="own-recipe-notes-${i}" data-k="recipeNotes" rows="3">${esc((a.mix?.recipeNotes || []).map(ltextMix).join('\n'))}</textarea><div class="info">${T('settings.ownRecipeNotesHint')}</div></div>
        <div class="field wide"><label for="own-hint-${i}">${T('settings.ownHint')}</label><textarea id="own-hint-${i}" data-k="hint" rows="2">${esc(ownGet(a, 'hint'))}</textarea></div>
        <div class="actions"><button type="button" class="button danger own-del">${T('settings.deleteOwnAdditive')}</button></div></fieldset>`;
    }).join('') || `<p class="muted">${T('settings.noOwnAdditives')}</p>`;
  };
  /** Reads the fieldset of own additive `i` into the settings. */
  const ownRead = i => {
    const fs = $(`.own-additive[data-i="${i}"]`), a = m.ownAdditives[i]; if (!fs || !a) return;
    ownSet(a, 'name', $(`#own-name-${i}`).value.trim()); a.manufacturer = $(`#own-maker-${i}`).value.trim() || null; a.basedOn = $(`#own-base-${i}`).value || null;
    a.strength = readValue(`own-strength-${i}`) ?? 100; a.unit = $(`#own-unit-${i}`).value;
    ownSet(a, 'hint', $(`#own-hint-${i}`).value.trim());
    // content in % (since 2026-11-29): the recipe's; the content chosen in the calculator (actualPercent) stays
    const old = a.mix?.parts?.[0]?.items || [];
    const items = [...fs.querySelectorAll('.own-item')].map(row => {
      const k = Number(row.dataset.k), percent = read(row.querySelector('[data-f=percent]').value);
      return { name: keepText(old[k]?.name, row.querySelector('[data-f=name]').value.trim()), amount: read(row.querySelector('[data-f=amount]').value) ?? 0, unit: row.querySelector('[data-f=unit]').value,
        ...(percent > 0 ? { percent, ...(old[k]?.actualPercent ? { actualPercent: old[k].actualPercent } : {}) } : {}) };
    });
    // with the same number of lines a changed line adds the app language to its texts (since 2026-12-06)
    const lines = (id, before = []) => {
      const xs = ($(id)?.value || '').split('\n').map(x => x.trim()).filter(Boolean);
      return xs.map((x, k) => before.find(b => ltextMix(b) === x) ?? (xs.length === before.length ? keepText(before[k], x) : keepText(null, x)));
    };
    const notes = lines(`#own-notes-${i}`, a.mix?.notes), warnings = lines(`#own-warnings-${i}`, a.mix?.warnings), recipeNotes = lines(`#own-recipe-notes-${i}`, a.mix?.recipeNotes);
    a.mix = items.length ? { parts: [{ component: '1', name: a.name, liters: readValue(`own-liters-${i}`) || 1, basis: $(`#own-basis-${i}`).value, items }], notes, warnings, recipeNotes } : null;
    const legend = fs.querySelector('legend'); if (legend) legend.textContent = ownTitle(a);
  };
  ownRender();
  $('#own-list').addEventListener('input', ev => { const fs = ev.target.closest('.own-additive'); if (fs) { ownRead(+fs.dataset.i); persist(); } });
  $('#own-list').addEventListener('change', ev => { if (ev.target.dataset.k === 'basis') ev.target.title = basisLong(ev.target.value); const fs = ev.target.closest('.own-additive'); if (fs) { ownRead(+fs.dataset.i); persist(); } });
  $('#settings').addEventListener('click', ev => {
    const b = ev.target.closest('button'); if (!b) return;
    const fs = b.closest('.own-additive'), i = fs ? +fs.dataset.i : null;
    if (b.id === 'own-add') { m.ownAdditives.push({ id: 'own-' + Date.now().toString(36), name: '', category: 'own', unit: 'ml', strength: 100 }); ownRender(); persist(); }
    if (fs && b.classList.contains('own-item-add')) { ownRead(i); const a = m.ownAdditives[i]; a.mix = a.mix || { parts: [{ component: '1', name: a.name, liters: 1, basis: 'solution', items: [] }], notes: [] }; a.mix.parts[0].items.push({ name: '', amount: 0, unit: 'ml' }); ownRender(); persist(); }
    if (fs && b.classList.contains('own-item-del')) { b.closest('.own-item').remove(); ownRead(i); ownRender(); persist(); }
    if (fs && b.classList.contains('own-del') && confirm(T('settings.deleteOwnAdditiveConfirm', { name: ownGet(m.ownAdditives[i], 'name') }))) { m.ownAdditives.splice(i, 1); ownRender(); persist(); }
  });

  // Deleted catalog salts (since 2026-12-02): restore with the catalog's manufacturer statements; editing is in the salt calculator
  const removedSalts = async () => {
    const box = $('#s-removed'); if (!box) return;
    try {
      const list = await api('salts/removed');
      box.innerHTML = list.length ? `<div class="removed-salts">${list.map(x => `<div class="removed-salt"><span>${esc(x.name)}</span><button type="button" class="button" data-restore="${esc(x.id)}">${T('settings.restore')}</button></div>`).join('')}</div>`
        : `<p class="muted small">${T('settings.noRemovedSalts')}</p>`;
    } catch (err) { box.innerHTML = messages([{ level: 'danger', text: err.message }]); }
  };
  $('#s-removed').addEventListener('click', async ev => {
    const b = ev.target.closest('[data-restore]'); if (!b) return;
    b.disabled = true;
    try {
      await api(`salts/${encodeURIComponent(b.dataset.restore)}/restore`, { method: 'POST' }); S.salts = await api('salts'); hint(T('settings.saltRestored'));
      const sel = $('#e-defaultSalt');   // the water-change salt can be the restored one right away
      if (sel) sel.innerHTML = S.salts.map(s => `<option value="${esc(s.id)}" ${s.id === sel.value ? 'selected' : ''}>${esc(s.name)}</option>`).join('');
    }
    catch (err) { hint(err.message); }
    removedSalts();
  });
  // Deleted catalog dosing systems (since 2026-12-02): restore with the catalog's statements; deleting is in the dosing calculator
  const removedProducts = async () => {
    const box = $('#s-removed-products'); if (!box) return;
    try {
      const list = await api('dosing-products/removed');
      box.innerHTML = list.length ? `<div class="removed-salts">${list.map(x => `<div class="removed-salt"><span>${esc(x.name)}</span><button type="button" class="button" data-restore="${esc(x.id)}">${T('settings.restore')}</button></div>`).join('')}</div>`
        : `<p class="muted small">${T('settings.noRemovedProducts')}</p>`;
    } catch (err) { box.innerHTML = messages([{ level: 'danger', text: err.message }]); }
  };
  $('#s-removed-products').addEventListener('click', async ev => {
    const b = ev.target.closest('[data-restore]'); if (!b) return;
    b.disabled = true;
    try { await api(`dosing-products/${encodeURIComponent(b.dataset.restore)}/restore`, { method: 'POST' }); await reloadAgents(); hint(T('settings.productRestored')); }
    catch (err) { hint(err.message); }
    removedProducts();
  });
  removedProducts();
  // Rating of ICP values (all tanks): saved at once, then the analyses are reloaded with the ranges of the new rule
  $('#e-icpRangeSource').addEventListener('click', async ev => {
    const b = ev.target.closest('button'); if (!b || b.dataset.v === (e.icpRangeSource || 'lab')) return;
    e.icpRangeSource = b.dataset.v; $$('#e-icpRangeSource button').forEach(x => x.setAttribute('aria-pressed', x === b));
    saveSettings(async () => { if (pageTank === TANK) S.icp = await api('icp'); hint(T('common.saved')); });
  });
  $('#e-saltDataSet').addEventListener('click', ev => {
    const b = ev.target.closest('button'); if (!b) return;
    e.saltDataSet = b.dataset.v; $$('#e-saltDataSet button').forEach(x => x.setAttribute('aria-pressed', x === b)); persist();
  });
  removedSalts();
}
async function reloadAgents() { [S.agent, S.products] = await Promise.all([api('agents'), api('dosing-products')]); }

// ---------- Water tests: instructions, timer ----------
/** Test instructions for a test kit name from the settings: same value and same manufacturer
 *  (first word, e.g. „Red“ for Red Sea); with several matches, the one whose name contains a further word of the kit (e.g. HI781). */
function testForKit(value, kit) {
  const marker = kit.split(' ')[0].toLowerCase();
  const candidates = S.testInstructions.filter(t => t.parameter === value && t.manufacturer.split(' ')[0].toLowerCase() === marker);
  if (candidates.length <= 1) return candidates[0];
  const words = kit.toLowerCase().split(/[\s/+]+/).slice(1).filter(w => w.length > 2);
  const matchCount = t => words.filter(w => t.name.toLowerCase().includes(w)).length;
  return candidates.reduce((a, b) => matchCount(b) > matchCount(a) ? b : a);
}
const TEST_FIXED_VALUES = ['calcium', 'magnesium', 'kh', 'potassium', 'nitrate', 'phosphate', 'ph'];
/** Values for which test instructions exist: fixed plus active additional values. */
const testValues = () => TEST_FIXED_VALUES.filter(isEnabled).concat(additionalActive());
const TIMER_MIN = 20;   // Seconds: shorter waiting times get no timer (30 until 2026-12-29; `timerThreshold` in the Mac app)
const durationText = s => s >= 60 ? `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')} min` : `${s} s`;

const isFavorite = id => (S.settings.favoriteTests || []).includes(id);
async function toggleFavorite(id) {
  const e = structuredClone(S.settings), list = e.favoriteTests || [];
  e.favoriteTests = list.includes(id) ? list.filter(x => x !== id) : [...list, id];
  try { S.settings = await putSettings(e); S.overview.settings = S.settings; hint(isFavorite(id) ? T('tests.addedToFavourites') : T('tests.removedFromFavourites')); }
  catch (err) { hint(err.message); }
}
const starButton = id => `<button type="button" class="star${isFavorite(id) ? ' on' : ''}" data-star="${esc(id)}" aria-pressed="${isFavorite(id)}" aria-label="${isFavorite(id) ? T('tests.removeFromFavourites') : T('tests.markAsFavourite')}" title="${isFavorite(id) ? T('tests.removeFromFavourites') : T('tests.markAsFavourite')}">${isFavorite(id) ? '★' : '☆'}</button>`;

function testsView(main) {
  // Events once on the container, so redrawing does not create duplicate handlers
  main.addEventListener('click', async ev => {
    const f = ev.target.closest('#t-filter button');
    if (f) { save('testFilter', f.dataset.v); testList(main); return; }
    const b = ev.target.closest('[data-star]');
    if (b) { await toggleFavorite(b.dataset.star); testList(main); }
  });
  main.addEventListener('change', ev => {
    if (ev.target.id === 't-manufacturer') { save('testManufacturer', ev.target.value); testList(main); }
    if (ev.target.id === 't-filter-select') { save('testFilter', ev.target.value); testList(main); }
    if (ev.target.id === 't-all') { save('testsAll', ev.target.checked); testList(main); }
  });
  testList(main);
}

function testList(main) {
  // Otherwise only instructions for switched-on values (Settings → Test parameters); with “Show switched-off values”
  // all of them, for viewing and correcting (remembered per device, localStorage reefvista.testsAll)
  const allItems = loadLocal('testsAll') === true;
  const visible = t => allItems || isEnabled(t.parameter);
  const choice = allItems ? [...new Set([...TEST_FIXED_VALUES, ...S.additionalCatalog.map(z => z.key)])].filter(w => S.testInstructions.some(t => t.parameter === w)) : testValues();
  const savedFilter = loadLocal('testFilter') || 'all';
  const filter = choice.includes(savedFilter) ? savedFilter : 'all';
  // List of manufacturers from all visible instructions (independent of the value filter, alphabetical)
  const allManufacturers = [...new Set(S.testInstructions.filter(visible).map(t => t.manufacturer))].sort((a, b) => a.localeCompare(b));
  const saved = loadLocal('testManufacturer') || 'all';
  const manufacturer = allManufacturers.includes(saved) ? saved : 'all';
  const list = S.testInstructions.filter(t => visible(t) && (filter === 'all' || t.parameter === filter) && (manufacturer === 'all' || t.manufacturer === manufacturer));
  // Favorites in the order in which they were marked; they appear only at the top, not again under the manufacturer
  const favorites = (S.settings.favoriteTests || []).map(id => list.find(t => t.id === id)).filter(Boolean);
  const rest = list.filter(t => !isFavorite(t.id));
  const groups = [...(favorites.length ? [['★ ' + T('tests.favourites'), favorites]] : []), ...[...new Set(rest.map(t => t.manufacturer))].map(h => [h, rest.filter(t => t.manufacturer === h)])];
  const row = t => `<div class="testrow"><a class="measrow" href="#test/${encodeURIComponent(t.id)}"><div class="date">${esc(testName(t))} <span>${esc(valueInfo(t.parameter)?.name || t.parameter)}</span></div>
      <div class="chips">${favorites.includes(t) ? `<span>${esc(t.manufacturer)}</span>` : ''}<span>${T('tests.stepCount', { n: t.steps.length })}</span>${t.steps.some(s => (s.durationSeconds || 0) >= TIMER_MIN) ? `<span>${T('tests.withTimer')}</span>` : ''}
      ${t.verified ? `<span class="t-ok">${T('tests.checked')}</span>` : `<span class="off">${T('tests.unchecked')}</span>`}${t.custom ? `<span>${T('tests.edited')}</span>` : ''}${testTranslated(t) ? '' : `<span title="${T('tests.germanOnlyInstructions')}">${T('tests.germanOnly')}</span>`}${isEnabled(t.parameter) ? '' : `<span class="value-off" title="${T('tests.valueSwitchedOff')}">${T('common.valueOff')}</span>`}</div></a>${starButton(t.id)}</div>`;
  main.innerHTML = `<div class="head"><div><h1>${T('tests.waterTests')} ${helpLink('tests')}</h1><p class="subtitle">${T('tests.waterTestsIntro')}</p></div>
      <a class="button" href="#test-edit/new">${T('tests.customTest')}</a></div>
    <div class="row testfilter">${seg('t-filter', [['all', T('tests.all')], ...choice.map(w => [w, valueInfo(w)?.short || w])], filter)}
      <div class="field filter-select"><select id="t-filter-select" aria-label="${T('common.value')}"><option value="all">${T('tests.allValues')}</option>${choice.map(w => `<option value="${esc(w)}" ${w === filter ? 'selected' : ''}>${esc(valueInfo(w)?.name || w)}</option>`).join('')}</select></div>
      <div class="field"><select id="t-manufacturer" aria-label="${T('common.manufacturer')}"><option value="all">${T('tests.allManufacturers')}</option>${allManufacturers.map(h => `<option value="${esc(h)}" ${h === manufacturer ? 'selected' : ''}>${esc(h)}</option>`).join('')}</select></div>
      <label class="switch"><input type="checkbox" id="t-all" ${allItems ? 'checked' : ''}><span>${T('tests.showSwitchedOffValues')}</span></label></div>
    ${groups.map(([title, ts]) => `<div class="month">${esc(title)}</div><div class="measlist">${ts.map(row).join('')}</div>`).join('')
      || `<p class="muted">${manufacturer === 'all' ? T('tests.noInstructionsForValue') : T('tests.noInstructionsForSelection')}</p>`}`;
}

/** Combined test: previous test (whose `followUpTest` points to this one) and follow-up test, e.g. calcium part ↔ magnesium part. */
function comboTest(t) {
  return { before: S.testInstructions.find(x => x.followUpTest === t.id) || null, after: (t.followUpTest && S.testInstructions.find(x => x.id === t.followUpTest)) || null };
}

/** The test on screen, so that a timer that runs out ticks its step off there; `main` is out of the document once the view changed. */
let OPEN_TEST = null;
function testRun(main, id) {
  const t = S.testInstructions.find(x => x.id === decodeURIComponent(id || ''));
  if (!t) { main.innerHTML = `<h1>${T('common.test')}</h1><p class="muted">${T('common.notFound')}</p>`; return; }
  const w = valueInfo(t.parameter);
  // Instructions deliver the result in a different unit (e.g. ppm): input in that unit, stored in the app unit
  const conversion = t.inputUnit && t.inputFactor ? { unit: t.inputUnit, factor: t.inputFactor } : null;
  const convertUnit = x => { const st = 10 ** (w?.decimals ?? 2); return Math.round(x * conversion.factor * st) / st; };
  const conversionText = x => x == null
    ? T('tests.enterInInstructionUnit', { unit: conversion.unit, target: w?.unit || '', factor: fmt(conversion.factor, 3) })
    : T('tests.convertedValue', { value: withUnit(convertUnit(x), w?.decimals ?? 2, w?.unit || ''), factor: fmt(conversion.factor, 3) });
  // Conversion table of the instructions: field for the value read off, result filled in from the table (since 2026-11-27)
  const tab = t.readingTable?.rows?.length >= 2 ? t.readingTable : null;
  const resultUnit = conversion ? conversion.unit : (w?.unit || '');
  const readingRows = () => {
    const half = Math.ceil(tab.rows.length / 2);
    const part = rows => `<table class="reading-table"><thead><tr><th>${T('tests.readOff')} (${esc(readingUnit(tab))})</th><th>${esc(w?.short || w?.name || '')}${resultUnit ? ` (${esc(resultUnit)})` : ''}</th></tr></thead>
      <tbody>${rows.map(([a, b]) => `<tr data-r="${a}"><td>${fmt(a, tableDecimals(tab, 0))}</td><td>${fmt(b, tableDecimals(tab, 1))}</td></tr>`).join('')}</tbody></table>`;
    return { field: `<div class="vrow result-row"><label for="t-reading">${T('tests.readOff')}</label><div class="input"><input id="t-reading" class="num" inputmode="decimal" autocomplete="off" value=""><span class="unit">${esc(readingUnit(tab))}</span></div></div>`,
      info: `<p class="muted small" id="t-reading-info">${esc(T('tests.readingHint', { unit: readingUnit(tab) }))}</p>
      <details class="reading-tables"><summary>${T('tests.conversionTable')}</summary><div class="reading-tables-inner">${part(tab.rows.slice(0, half))}${part(tab.rows.slice(half))}</div></details>` };
  };
  const done = new Set(loadLocal('test.' + t.id) || []);
  const remember = () => save('test.' + t.id, [...done]);
  const render = () => {
    const current = t.steps.findIndex((_, i) => !done.has(i));
    $('#t-bar').innerHTML = testBar(t, done, current);
    $('#t-strip').innerHTML = testStrip(t, done, current);
    observeStrip($('#t-strip .teststrip'));
    $('#t-steps').innerHTML = t.steps.map((s, i) => {
      const d = s.durationSeconds || 0;
      return `<li class="step${done.has(i) ? ' done' : ''}${i === current ? ' current' : ''}" data-i="${i}" id="step-${i}">
        <button type="button" class="number" data-i="${i}" aria-label="${done.has(i) ? T('tests.markStepOpen', { n: i + 1 }) : T('tests.markStepDone', { n: i + 1 })}" title="${done.has(i) ? T('tests.markStepOpen', { n: i + 1 }) : T('tests.markStepDone', { n: i + 1 })}">${done.has(i) ? '✓' : i + 1}</button>
        ${stepPictogram(t, s) ? `<div class="step-picture"><span class="sb-short">${esc(keyDetail(t, i)) || '&nbsp;'}</span>${stepPictogram(t, s)}${(r => r ? `<span class="ts-reagent" title="${T('common.reagent')}">${esc(r)}</span>` : '')(reagentFrom(t, i))}</div>` : '<div></div>'}
        <div class="step-text"><p>${stepHtml(testStep(t, i), s)}</p>
        ${d >= TIMER_MIN ? `<button type="button" class="button timer-start" data-i="${i}">${T('tests.startTimer', { duration: durationText(d) })}</button>` : d > 0 ? `<span class="muted small">${durationText(d)}</span>` : ''}</div></li>`;
    }).join('');
  };
  const combo = comboTest(t), wName = x => valueInfo(x.parameter)?.name || x.parameter, testLink = x => '#test/' + encodeURIComponent(x.id);
  main.innerHTML = `<div class="head"><div><h1>${esc(testName(t))} ${helpLink('tests')}</h1><p class="subtitle">${esc(t.manufacturer)} · ${esc(w?.name || t.parameter)}${testRange(t) ? ' · ' + esc(testRange(t)) : ''}</p>
      ${combo.before || combo.after ? `<p class="combo">${T('tests.combinedTest')}:${combo.before ? ` <a href="${testLink(combo.before)}">← ${esc(T('tests.backTo', { value: wName(combo.before) }))}</a>` : ''}${combo.after ? ` <a href="${testLink(combo.after)}">${esc(T('tests.continueWith', { value: wName(combo.after) }))} →</a>` : ''}</p>` : ''}</div>
      <div class="row test-tools" style="margin:0">${starButton(t.id)}<button type="button" class="button icon-only t-restart" ${iconLabel(T('tests.startOver'))}>${icon('restart')}</button><a class="button test-edit" href="#test-edit/${encodeURIComponent(t.id)}">${T('tests.edit')}</a></div></div>
    ${t.templateUpdated ? `<div class="message info template-note"><span>${T('tests.templateUpdated')}</span><span class="row"><button type="button" class="button" id="t-take-template">${T('tests.takeTemplate')}</button><button type="button" class="button" id="t-keep-mine">${T('tests.keepMine')}</button></span></div>` : ''}
    <div id="t-bar" class="testbar-holder"></div>
    <div id="t-strip"></div>
    ${testWithColor(t) ? `<p class="muted small ts-notice">${T('tests.coloursApproximate')}</p>` : ''}
    <ol class="steps card" id="t-steps"></ol>
    ${testHints(t)}
    <div class="card"><h2>${T('tests.result')}</h2>
      ${tab ? readingRows().field : ''}<div class="vrow result-row"><label for="t-result">${esc(w?.name || T('tests.result'))}</label><div class="input"><input id="t-result" class="num" inputmode="decimal" autocomplete="off" data-dot-decimal="0" value=""><span class="unit">${esc(conversion ? conversion.unit : (w?.unit || ''))}</span></div></div>
      ${conversion ? `<p class="muted small" id="t-conversion">${esc(conversionText(null))}</p>` : ''}
      ${tab ? readingRows().info : ''}
      <label class="switch field wide test-note-switch"><input type="checkbox" id="t-lognote" ${S.settings.logTestResults !== false ? 'checked' : ''}> ${T('tests.logTestInNote')}</label>
      <div class="actions"><button type="button" class="button left icon-only t-restart" ${iconLabel(T('tests.startOver'))}>${icon('restart')}</button><button type="button" class="button primary" id="t-save">${T('tests.addToMeasurement')}</button></div>
      <p class="muted small" id="t-target"></p>
      ${combo.after ? `<p class="combo-next"><a class="button" href="${testLink(combo.after)}">${esc(T('tests.continueWithTitle', { value: wName(combo.after) }))} →</a></p>` : ''}</div>
    ${testCare(t) ? `<div class="card care" role="note"><h2>${T('common.cleaningShelfLife')}</h2><p>${esc(testCare(t))}</p></div>` : ''}
    ${testSafety(t) ? `<div class="card safety" role="note"><h2>⚠︎ ${T('tests.safety')}</h2><p>${esc(testSafety(t))}</p></div>` : ''}
    ${t.source ? `<p class="muted small">${T('tests.source')} ${linkify(testSource(t))}. ${T('tests.leafletAuthoritative')}</p>` : ''}`;
  const recentSession = () => S.measurements.find(m => m.source === 'app' && m.time >= Date.now() / 1000 - 3 * 3600);
  $('#t-target').textContent = recentSession() ? T('tests.addedToMeasurementFrom', { time: dateTime(recentSession().time) }) : T('tests.createsNewMeasurement');
  render();
  // Completing a step; after the last one the view jumps to the result field (decision 2026-11-27)
  const complete = i => {
    done.add(i); remember(); render();
    if (i !== t.steps.length - 1) return;
    const card = $('#t-result')?.closest('.card'); if (!card) return;
    const topY = ($('#timerbar')?.offsetHeight || 0) + ($('#t-bar')?.offsetHeight || 0) + 12;
    window.scrollTo({ top: card.getBoundingClientRect().top + window.scrollY - topY, behavior: 'smooth' });
    ($('#t-reading') || $('#t-result')).focus({ preventScroll: true });   // with a conversion table the reading comes first
  };
  OPEN_TEST = { id: t.id, main, complete };
  main.addEventListener('click', async ev => {
    const st = ev.target.closest('[data-star]');
    if (st) { await toggleFavorite(t.id); st.outerHTML = starButton(t.id); return; }
    const n = ev.target.closest('.number');
    if (n) { const i = +n.dataset.i; done.has(i) ? (done.delete(i), remember(), render()) : complete(i); return; }
    const z = ev.target.closest('.timer-start');
    if (z) { timerStart(t, +z.dataset.i); return; }
    // Tile of the card strip: completes the step, or starts its timer (the step counts as done when it runs out);
    // a completed step is opened again (decision 2026-11-25, before the tile jumped to the step)
    const tile = ev.target.closest('.ts-tile');
    if (tile) {
      const i = +tile.dataset.target;
      if (done.has(i)) { done.delete(i); remember(); render(); }
      else if ((t.steps[i].durationSeconds || 0) >= TIMER_MIN) timerStart(t, i);
      else complete(i);
      return;
    }
    if (ev.target.closest('.t-restart')) { done.clear(); remember(); render(); window.scrollTo(0, 0); }
    // The template changed since the own version (since 2026-12-04): take it (after asking) or keep the own version
    const choice = ev.target.closest('#t-take-template, #t-keep-mine');
    if (choice) {
      const take = choice.id === 't-take-template';
      if (take && !confirm(T('testEditor.resetConfirm', { name: testName(t) }))) return;
      api(`test-instructions/${encodeURIComponent(t.id)}/${take ? 'reset' : 'keep'}`, { method: 'POST' })
        .then(async () => { S.testInstructions = await api('test-instructions'); if (take) hint(T('testEditor.templateRestored')); show(); })
        .catch(e => hint(e.message));
      return;
    }
    // Dots of the bar jump to the step
    const target = ev.target.closest('.tb-dot');
    if (target) {
      const li = document.getElementById('step-' + target.dataset.target);
      const topY = ($('#timerbar')?.offsetHeight || 0) + ($('#t-bar')?.offsetHeight || 0) + 12;
      if (li) window.scrollTo({ top: li.getBoundingClientRect().top + window.scrollY - topY, behavior: 'smooth' });
    }
  });
  if (conversion) $('#t-result').addEventListener('input', () => { $('#t-conversion').textContent = conversionText(readValue('t-result')); });
  $('#t-lognote').addEventListener('change', async ev => {
    try { S.settings = await putSettings({ ...S.settings, logTestResults: ev.target.checked }); }
    catch (err) { hint(err.message); }
  });
  let converted = null;   // result filled in from the table, taken back when the reading is cleared or outside the table
  const clearConverted = () => {
    if (converted != null && $('#t-result').value === converted) { $('#t-result').value = ''; $('#t-result').dispatchEvent(new Event('input', { bubbles: true })); }
    converted = null;
  };
  if (tab) $('#t-reading').addEventListener('input', () => {
    const x = read($('#t-reading').value, true), v = tableValue(tab, x), info = $('#t-reading-info');
    document.querySelectorAll('.reading-table tr.on').forEach(r => r.classList.remove('on'));
    if (v == null) clearConverted();
    if (x == null) { info.textContent = T('tests.readingHint', { unit: readingUnit(tab) }); return; }
    if (v == null) { info.textContent = T('tests.readingOutOfRange', { min: fmt(tab.rows[0][0], tableDecimals(tab, 0)), max: fmt(tab.rows[tab.rows.length - 1][0], tableDecimals(tab, 0)), unit: readingUnit(tab) }); return; }
    const d = tableDecimals(tab, 1);
    $('#t-result').value = converted = inputText(Math.round(v * 10 ** d) / 10 ** d, d);
    $('#t-result').dispatchEvent(new Event('input', { bubbles: true }));
    info.textContent = T('tests.readingConverted', { reading: fmt(x, tableDecimals(tab, 0)), unit: readingUnit(tab), value: withUnit(v, d, resultUnit) });
    const near = tab.rows.reduce((m, r) => Math.abs(r[0] - x) < Math.abs(m[0] - x) ? r : m, tab.rows[0]);
    document.querySelectorAll(`.reading-table tr[data-r="${near[0]}"]`).forEach(r => r.classList.add('on'));
  });
  // Switched-off value: viewing and editing the instructions is allowed, taking over the result only after switching it on
  if (!isEnabled(t.parameter)) $('#t-target').textContent = T('tests.valueSwitchedOffHint', { name: w?.name || t.parameter });
  $('#t-save').addEventListener('click', async () => {
    if (!isEnabled(t.parameter)) { hint(T('tests.valueSwitchedOffHint', { name: w?.name || t.parameter })); return; }
    const raw = readValue('t-result');
    const v = raw == null || !conversion ? raw : convertUnit(raw);
    if (v == null) { hint(T('tests.enterResult')); $('#t-result').focus(); return; }
    const s = recentSession();
    // Note with the test used (since 2026-11-27): „KH: Salifert KH/Alkalinität Profi-Test“, with a conversion table also the value
    // read off („…, 0,40 ml abgelesen“). An earlier line of the same value is replaced (test repeated within the session).
    const reading = tab ? read($('#t-reading').value, true) : null;
    const tabValue = tableValue(tab, reading), d = tableDecimals(tab, 1);
    const fromTable = reading != null && tabValue != null && Math.abs(raw - Math.round(tabValue * 10 ** d) / 10 ** d) < 1e-9;
    const label = w?.short || w?.name || t.parameter, testText = `${t.manufacturer} ${testName(t)}`;
    const noteLine = fromTable ? T('tests.readingNote', { value: label, test: testText, reading: fmt(reading, tableDecimals(tab, 0)), unit: readingUnit(tab) })
      : T('tests.testNote', { value: label, test: testText });
    const logTest = $('#t-lognote').checked;   // switch in the result card (since 2026-11-28, remembered for all devices)
    const withNote = note => logTest ? [...(note || '').split('\n').filter(l => l && !l.startsWith(label + ': ' + t.manufacturer + ' ')), noteLine].join('\n') : note;
    await once('test-result', async () => { try {
      const isAdditional = !!w.additional;
      // the measurement as it is on the server now: another device may have added values meanwhile (code review 2026-12-24)
      if (s) { const m = await api(`measurements/${s.id}`); if (isAdditional) m.additional = { ...(m.additional || {}), [t.parameter]: v }; else m[t.parameter] = v; m.note = withNote(m.note); delete m.salinityCalculated; await api(`measurements/${s.id}`, { method: 'PUT', body: m }); }
      else { const body = isAdditional ? { time: Date.now() / 1000, source: 'app', additional: { [t.parameter]: v } } : { time: Date.now() / 1000, source: 'app', [t.parameter]: v }; if (logTest) body.note = noteLine; await api('measurements', { method: 'POST', body }); }
      await loadReadings(); done.clear(); remember();
      hint(T('tests.valueSaved', { name: w.name, value: withUnit(v, w.decimals, w.unit) })); location.hash = '#measurements';
    } catch (e) { hint(e.message); } });
  });
}

// ---------- Pictograms for the test steps ----------
/** Variants at the end of a step: „Variante bei …: …“ (it „Variante con …:“, en „Variant for …:“), e.g. for diluted samples.
 *  Returns the main text (image, key figure, reagent and sample color come from it) and the variants (condition, text).
 *  Like `TestPictogram.variants` in the Mac app. */
const VARIANT = /(^|[.!?)]\s+)(Variante|Variant),?\s+([^:]{2,80}):\s*/g;
function splitVariants(text) {
  const t = text || '', m = [...t.matchAll(VARIANT)];
  if (!m.length) return { mainPart: t, variants: [] };
  return { mainPart: t.slice(0, m[0].index + m[0][1].length).trim(),
    variants: m.map((x, k) => ({ condition: x[3].trim(), text: t.slice(x.index + x[0].length, k + 1 < m.length ? m[k + 1].index + m[k + 1][1].length : t.length).trim() })) };
}
const mainText = s => splitVariants(s.text).mainPart;
// Own drawings (no manufacturer images). Sample colors per test; defaults are approximations of the usual
// color reactions, not a manufacturer specification – changeable per test in the editor.
const SAMPLE_COLOR = {
  nitrate: ['#f6eef0', '#d6336c'], phosphate: ['#eef4fa', '#1f6fd1'], calcium: ['#ed93b1', '#378add'],
  magnesium: ['#ed93b1', '#378add'], kh: ['#378add', '#f08c3a'], potassium: ['#eeeaf8', '#7f77dd'],
  // Nitrite: Griess reaction as with nitrate (azo dye, pink to magenta); ammonium: salicylate/indophenol method of the
  // home tests (yellow at 0, green at high values); copper: bicinchoninate (violet); silicate: first yellow silicomolybdic acid,
  // blue after the reducing agent. Approximations of the color cards, not a manufacturer specification.
  no2: ['#f6eef0', '#d6336c'], nh4: ['#efe08a', '#3f9a5a'], cu: ['#eef4fa', '#7b4fb3'], sio4: ['#f3e7a2', '#378add'],
};
const PICTOGRAMS = { fill: T('pictograms.fillWater'), drops: T('pictograms.addDrops'), powder: T('pictograms.powderSpoon'), swirl: T('pictograms.swirl'),
  wait: T('pictograms.wait'), titrate: T('pictograms.titrateColourChange'), read: T('pictograms.readValue'), colorChart: T('pictograms.readColourChart'), comparator: T('pictograms.readComparator'), table: T('pictograms.lookUpTable'), calculate: T('pictograms.calculateResult'), drawUp: T('pictograms.drawUpSyringe'), rinse: T('pictograms.rinseVessel'), shake: T('pictograms.shakeReagent'), setUp: T('pictograms.setOutVials'), photometer: T('pictograms.photometer'), wipe: T('pictograms.wipeNozzle') };

/** Image type from the step text (order = precedence). */
function pictogramType(s) {
  if (s.pictogram) return s.pictogram === 'none' ? null : s.pictogram;
  const t = mainText(s).toLowerCase();
  // Result with conversion to the app unit (photometer or color card value × factor, nitrite correction): calculator instead of
  // device/color card – the measuring or comparing is already shown by the step before
  if (/für die app umrechnen|korrigieren:|^ergebnis übernehmen:.*×\s*\d/.test(t)) return 'calculate';
  if (/checker|nullabgleich|c\.1|c\.2|countdown|taste|gerät|anzeige in/.test(t)) return 'photometer';
  // Preparation: wipe the dropper tip of a reagent bottle (e.g. Salifert K-3); „reinigen“ does not count (also appears in reading steps)
  if (/abwisch|abzuwischen|papiertuch|trocken ?tupf/.test(t)) return 'wipe';
  // Preparation: set out two empty vessels side by side (e.g. Salifert Bor: on a white surface)
  if (/nebeneinander|weiße unterlage/.test(t) && /gefäß|röhrchen|küvette|gläser/.test(t) && !/zugeb|tropfen|\d\s*ml/.test(t)) return 'setUp';
  // Only rinse a vessel or syringe (no amount filled in, nothing drawn up): own image instead of „Einfüllen“
  if (/spül/.test(t) && !/\d+([,.]\d+)?\s*ml(?![-\w])|aufzieh|zugeb|einfüll|\bgeben\b/.test(t)) return 'rinse';
  // Preparation: shake reagent bottles before use or loosen powder (not the sample); with a drop count it is an addition
  if (/flasche/.test(t) && /schüttel|auflocker/.test(t) && !/\d+\s*tropfen/.test(t)) return 'shake';
  // Shake/mix the sample for a certain time (e.g. „20 Sekunden schütteln – … Startfarbe der Farbkarte“): swirling
  if (/^(etwa |ca\. )?\d+ (sekunden|minuten?) (lang )?(vorsichtig )?(schütteln|schwenken|mischen)/.test(t)) return 'swirl';
  // Screw the tube onto the titrator and wait until the start color appears: waiting (not yet titration)
  if (/titrator schrauben|anschrauben/.test(t) && /warten/.test(t)) return 'wait';
  // Reading at the syringe/plunger/scale (usually the last step of a titration); color card and photometer have their own icons
  if (((/ablesen|abgelesen|ablesung/.test(t) && /spritze|kolben|skala|restmenge|verbrauch|titrator|\d\s*ml/.test(t)) || (/restmenge|kolben/.test(t) && /berechnen|nachschlagen|notieren/.test(t))) && !/farbkarte|farbscheibe|komparator/.test(t)) return 'read';
  // Only draw reagent into the syringe (nothing in the sample yet): own image, otherwise it would look like an addition
  if (/aufzieh|aufgezogen|spritze[^.;]*\bmit\b[^.;]*(reagenz|titrant|lösung)[^.;]*füllen/.test(t) && !/zugeb|\bgeben\b|einfüll|tropfenweise|\btitrieren\b|in die (probe|küvette|messprobe|messküvette)|ins testgefäß|in das testgefäß|ins wasser|ins glas|ins röhrchen/.test(t)) return 'drawUp';
  // „Aufhören, sobald die Probe farblos ist“ belongs to the titration (end point)
  if (/titr|tropfenweise|umschl|restmenge|verbrauch|kolben.*ablesen|ablesen.*kolben|^aufhören/.test(t)) return 'titrate';
  // Color comparison: with a comparator (two glasses above the color card) own image, otherwise color card. Additions that only say
  // „zurück in den Komparator“ in passing (drops, ml, adding) get their addition image (rules further below)
  const additionPriority = /\d+\s*tropfen|zugeb|\d+([,.]\d+)?\s*ml/.test(t) && !/ablesen|verschieben|vergleich|farbkarte|farbfeld|überein|gleich/.test(t);
  if (additionPriority && /komparator/.test(t) && /\d+([,.]\d+)?\s*ml/.test(t) && !/\d+\s*tropfen/.test(t)) return 'fill';
  if (!additionPriority && /farbkarte|farbscheibe|komparator|farbfeld|farbe des feldes|farben .*(vergleich|überein)|farbe .*ablesen/.test(t)) return /komparator/.test(t) ? 'comparator' : 'colorChart';
  // Look up the result in a table (e.g. Salifert K: counted drops → mg/l); before „tropfen“, otherwise
  // „10 Tropfen = 400 mg/l“ would look like an addition. Reading at the syringe with a table stays „ablesen“ (rule above).
  if (/tabelle/.test(t) && /nachschlagen|nachsehen/.test(t)) return 'table';
  // Calculate the result: convert, add up, or translate counted drops into the value (e.g. „Tropfen = KH in °dKH“,
  // „Tropfen × 0,5 = mg/l“); before „tropfen“, otherwise the drop count would look like an addition
  // „Ergebnis übernehmen“ without color card/table (e.g. Red Sea: enter the value, convert if needed) counts here as well
  if (/(be|um)rechnen|addier|summe|ergebnis übernehmen/.test(t) || (/tropfen/.test(t) && /ergebnis|anzahl|zahl der/.test(t) && /\s=\s|×|entspricht/.test(t))) return 'calculate';
  // Shake until the powder is dissolved (without an addition in the same step): swirl the sample, do not add powder
  if (/schüttel|schwenk/.test(t) && /gelöst|auflös|lösen/.test(t) && !/zugeb|päckchen|löffel|tablette/.test(t)) return 'swirl';
  if (/löffel|pulver|päckchen|tablette/.test(t)) return 'powder';
  if (/\d+\s*tropfen/.test(t)) return 'drops';
  if (/schwenk|schüttel|rühr|mischen|umdreh/.test(t)) return 'swirl';
  // fill up to the mark or push in (e.g. through the filter, takes 30 s): filling, not waiting
  if (/bis zur \d+-ml-marke/.test(t)) return 'fill';
  if (/warten|stehen lassen|entwickeln/.test(t) || (s.durationSeconds || 0) >= TIMER_MIN) return 'wait';
  if (/\d+([,.]\d+)?\s*ml|einfüllen|füllen|spülen|aufziehen|probe/.test(t)) return 'fill';
  return null;
}

/** Image type in the context of the test: if the test uses a comparator, its other color-card steps also show the
 *  comparator (a fixed image `pictogram` stays). Like `TestPictogram.pictogramType(_:in:)` in the Mac app. */
function pictogramTypeIn(t, s) {
  const b = pictogramType(s);
  return b === 'colorChart' && !s.pictogram && t.steps.some(x => pictogramType(x) === 'comparator') ? 'comparator' : b;
}

/** Titration directly from the dropper bottle (not from the syringe): „Flasche“ in the text, or „tropfenweise“ without a previously
 *  drawn-up syringe (e.g. JBL/NYOS KH, Salifert K and Bor). Like `TestPictogram.fromBottle` in the Mac app. */
function titrationFromBottle(t, i) {
  const s = t.steps[i];
  if (pictogramTypeIn(t, s) !== 'titrate') return false;
  return /flasche/i.test(mainText(s)) || (/tropfenweise/i.test(mainText(s)) && !t.steps.slice(0, i).some(x => pictogramTypeIn(t, x) === 'drawUp'));
}

function pictogram(kind, from, to, drops, before = from, after = before, bottle = false) {
  // Sample in the tube: if it changes color in this step (before → after), the change is animated
  const sample = (x, y, w, h) => before === after
    ? `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="2" fill="${before}" class="pg-w"/>`
    : `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="2" class="pg-color" style="--from:${before};--to:${after}"/>`;
  const tube = () => `<path class="pg-l" d="M27 34v26a4 4 0 0 0 4 4h10a4 4 0 0 0 4-4V34"/>${sample(27, 46, 18, 16)}`;
  const svg = innerContent => `<svg class="picto pg-kind-${kind}" viewBox="0 0 72 72" style="--from:${from};--to:${to}" role="img" aria-label="${esc(PICTOGRAMS[kind])}">${innerContent}</svg>`;
  switch (kind) {
    case 'fill': return svg(`${sample(27, 40, 18, 22)}<path class="pg-l" d="M27 22v38a4 4 0 0 0 4 4h10a4 4 0 0 0 4-4V22"/><path class="pg-l" d="M40 6v16M34 6h12M37 22h6"/><path class="pg-l" d="M40 22v8" stroke-dasharray="2 3"/>`);
    case 'drops': return svg(`${tube()}<path class="pg-l" d="M33 4h6v6l2 4v8h-10v-8l2-4z"/><circle class="pg-drop pg-f" cx="36" cy="26" r="2.5"/>${drops ? `<text x="50" y="22" font-size="11" class="pg-t">×${drops}</text>` : ''}`);
    case 'powder': return svg(`${tube()}<path class="pg-l" d="M8 16l20 12"/><ellipse class="pg-l" cx="33" cy="30" rx="6" ry="3.5"/><circle cx="33" cy="29" r="1.6" class="pg-f"/><circle cx="36" cy="30" r="1.2" class="pg-f"/>`);
    case 'swirl': return svg(`<g class="pg-swirl"><path class="pg-l" d="M28 16v40a4 4 0 0 0 4 4h8a4 4 0 0 0 4-4V16"/>${sample(28, 34, 16, 25)}</g><path class="pg-l" d="M12 30a26 26 0 0 0 0 16M60 30a26 26 0 0 1 0 16" stroke-width="1.6"/>`);
    case 'wait': return svg(`<circle class="pg-l" cx="36" cy="38" r="24"/><path class="pg-l" d="M30 8h12M36 8v6"/><path class="pg-l pg-pointer" d="M36 38V22"/><circle cx="36" cy="38" r="2" class="pg-f"/>${before !== after ? sample(31, 44, 10, 10) : ''}`);
    // from the dropper bottle: the same dropper bottle as for „Reagenz aufschütteln“, upside down above the tube
    case 'titrate': if (bottle) return svg(`<path class="pg-l" d="M27 42v18a4 4 0 0 0 4 4h10a4 4 0 0 0 4-4V42"/>${sample(27, 50, 18, 12)}
      <g transform="rotate(180 36 19)"><path class="pg-l" d="M30 13h12a4 4 0 0 1 4 4v14a4 4 0 0 1-4 4H30a4 4 0 0 1-4-4V17a4 4 0 0 1 4-4z"/><rect class="pg-l" x="31" y="7" width="10" height="6" rx="1"/><path class="pg-l" d="M33.5 7L35 1h2l1.5 6"/></g>
      <circle class="pg-drop pg-f" cx="36" cy="38" r="2"/>`);
      return svg(`<path class="pg-l" d="M27 34v26a4 4 0 0 0 4 4h10a4 4 0 0 0 4-4V34"/>${sample(27, 44, 18, 18)}<path class="pg-l" d="M36 2v6M30 8h12v14l-6 6-6-6z"/><circle class="pg-drop pg-f" cx="36" cy="32" r="2"/>`);
    case 'read': return svg(`<path class="pg-l" d="M36 2v8M28 10h16v44l-8 10-8-10z"/><path class="pg-s" d="M28 18h5M28 24h8M28 30h5M28 36h8M28 42h5M28 48h8"/>
      <rect x="28.5" y="33" width="15" height="6" class="pg-plunger"/><path class="pg-l pg-mark" d="M46 36h10"/><path d="M56 31l7 5-7 5z" class="pg-mark-f pg-mark"/>`);
    case 'colorChart': {
      const mix = i => `color-mix(in srgb, ${to} ${i * 25}%, ${from})`;
      return svg(`<rect class="pg-l" x="8" y="14" width="56" height="20" rx="3"/>${[0, 1, 2, 3, 4].map(i => `<rect x="${11 + i * 10}" y="17" width="10" height="14" style="fill:${mix(i)}"/>`).join('')}
        <path class="pg-l" d="M32 40v18a4 4 0 0 0 4 4h0a4 4 0 0 0 4-4V40"/><rect x="32" y="48" width="8" height="12" rx="2" style="fill:${mix(2)}"/><path class="pg-l" d="M36 36v-4" stroke-dasharray="2 2"/>`);
    }
    // Dropper bottle as on the test kits (bulbous bottle, screw cap, pointed dropper tip) that is shaken
    // (rocks at the current step), plus motion arcs
    case 'shake': return svg(`<g class="pg-swirl"><rect x="24.5" y="45" width="23" height="17" rx="3" class="pg-f" opacity=".35"/>
      <path class="pg-l" d="M28 31h16a5 5 0 0 1 5 5v23a5 5 0 0 1-5 5H28a5 5 0 0 1-5-5V36a5 5 0 0 1 5-5z"/><rect class="pg-l" x="30" y="21" width="12" height="10" rx="1.5"/>
      <path class="pg-s" d="M34 22v8M38 22v8"/><path class="pg-l" d="M32.5 21L35 9h2l2.5 12"/></g>
      <path class="pg-l" d="M13 30a24 24 0 0 0 0 20M59 30a24 24 0 0 1 0 20" stroke-width="1.6"/><path class="pg-s" d="M8 23l4 4M64 23l-4 4"/>`);
    // two empty vessels on a white surface, above them left/right as a letter of the language (de/en L–R, it S–D)
    case 'setUp': { const [l, r] = LANGUAGE === 'it' ? ['S', 'D'] : ['L', 'R'];
      return svg(`<path class="pg-l" d="M19 24v30a4 4 0 0 0 4 4h6a4 4 0 0 0 4-4V24M39 24v30a4 4 0 0 0 4 4h6a4 4 0 0 0 4-4V24"/><rect class="pg-l" x="8" y="58" width="56" height="7" rx="2"/>
        <text x="26" y="19" font-size="16" font-weight="700" text-anchor="middle" style="fill:var(--ink)">${l}</text><text x="46" y="19" font-size="16" font-weight="700" text-anchor="middle" style="fill:var(--ink)">${r}</text>`); }
    // Syringe sits in the reagent bottle from above, reagent in the barrel, arrow pointing up (plunger is pulled)
    case 'drawUp': return svg(`<rect x="25.5" y="52" width="21" height="10" rx="2" class="pg-f" opacity=".35"/><path class="pg-l" d="M28 44h16a4 4 0 0 1 4 4v12a4 4 0 0 1-4 4H28a4 4 0 0 1-4-4V48a4 4 0 0 1 4-4z"/>
      <path class="pg-l" d="M32 44v-4h8v4"/><rect x="32" y="24" width="8" height="11" class="pg-f" opacity=".35"/><rect class="pg-l" x="31" y="10" width="10" height="26" rx="1.5"/>
      <path class="pg-l" d="M36 36v8M36 2v8M31 2h10"/><path class="pg-l pg-mark" d="M54 30V14"/><path d="M49 19l5-6 5 6z" class="pg-mark-f pg-mark"/>`);
    // Glass tilted at an angle (tilts back and forth at the current step), water runs out, circular arrow for „mehrmals“ (several times)
    case 'rinse': return svg(`<g class="pg-swirl"><g transform="rotate(-35 36 40)"><rect x="29" y="38" width="14" height="13" rx="2" style="fill:#b5d4f4;opacity:.7"/>
      <path class="pg-l" d="M28 18v34a4 4 0 0 0 4 4h8a4 4 0 0 0 4-4V18"/></g></g><path d="M18 22c-2 6-2 10 0 14M13 30c-1 3-1 5 0 7" fill="none" stroke="#4c8de0" stroke-width="1.8" stroke-linecap="round"/>
      <path class="pg-l" d="M60 54a9 9 0 1 0-3-14M55 36l2 4 4-2" stroke-width="1.6"/>`);
    // Calculator (calculate result)
    case 'calculate': return svg(`<rect class="pg-l" x="18" y="7" width="36" height="58" rx="5"/><rect class="pg-l" x="24" y="13" width="24" height="12" rx="2"/>
      <path class="pg-l pg-mark" d="M39 17.5h6M39 21h6"/>${[0, 1, 2].flatMap(r => [0, 1, 2].map(c => `<rect x="${25 + c * 8.5}" y="${32 + r * 9.5}" width="5.5" height="5.5" rx="1.2" class="pg-f"/>`)).join('')}`);
    // Table with highlighted row and arrow (look up result)
    case 'table': return svg(`<rect x="10" y="38" width="36" height="10" class="pg-row"/><rect class="pg-l" x="10" y="8" width="36" height="56" rx="3"/><path class="pg-l" d="M10 18h36"/>
      <path class="pg-s" d="M24 18v46M10 28h36M10 38h36M10 48h36"/><path class="pg-l pg-mark" d="M55 43h9"/><path d="M57 37l-7 6 7 6z" class="pg-mark-f pg-mark"/>`);
    // Dropper bottle with a paper towel at the nozzle (wipes back and forth), plus a wiping arc
    // Comparator in top view: color card, above it the comparator frame with two viewing openings (top: the colored sample,
    // bottom: the empty opening above the color field), arrows for sliding
    case 'comparator': {
      const mix = i => `color-mix(in srgb, ${to} ${i * 25}%, ${from})`;
      return svg(`<rect class="pg-l" x="4" y="22" width="64" height="28" rx="3"/>${[0, 1, 2, 3, 4].map(i => `<rect x="${6 + i * 12}" y="24" width="12" height="24" style="fill:${mix(i)}"/>`).join('')}
        <rect class="pg-l" x="24" y="14" width="24" height="44" rx="4" stroke-width="2.4"/><circle class="pg-l" cx="36" cy="25" r="6.5" style="fill:${mix(2)}"/><circle class="pg-l" cx="36" cy="47" r="6.5"/>
        <path class="pg-l" d="M14 64H6l3-3M58 64h8l-3-3" stroke-width="1.6"/>`);
    }
    // same dropper bottle as „Reagenz aufschütteln“ (offset to the left), paper towel at the nozzle tip
    case 'wipe': return svg(`<rect x="18.5" y="45" width="23" height="17" rx="3" class="pg-f" opacity=".35"/>
      <path class="pg-l" d="M22 31h16a5 5 0 0 1 5 5v23a5 5 0 0 1-5 5H22a5 5 0 0 1-5-5V36a5 5 0 0 1 5-5z"/><rect class="pg-l" x="24" y="21" width="12" height="10" rx="1.5"/>
      <path class="pg-s" d="M28 22v8M32 22v8"/><path class="pg-l" d="M26.5 21L29 9h2l2.5 12"/>
      <g class="pg-wipe"><path class="pg-cloth" d="M32 8l18-4 4 12-18 5z"/><path class="pg-s" d="M34 12l14-3M35 16l14-3"/></g><path class="pg-s" d="M46 28a14 14 0 0 0 10-6"/>`);
    case 'photometer': return svg(`<rect class="pg-l" x="14" y="10" width="44" height="54" rx="8"/><rect class="pg-l" x="22" y="18" width="28" height="14" rx="2"/><text x="36" y="29" font-size="10" text-anchor="middle" class="pg-t">0,05</text><circle class="pg-l" cx="36" cy="48" r="7"/><circle cx="36" cy="48" r="3" fill="${to}"/>`);
    default: return '';
  }
}

/** Approximate German color name for #RRGGBB (for the color-change card). */
function colorName(hex) {
  const n = parseInt(hex.slice(1), 16), r = (n >> 16 & 255) / 255, g = (n >> 8 & 255) / 255, b = (n & 255) / 255;
  const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2, d = max - min;
  if (d < 0.08) return l > 0.85 ? 'farblos' : l < 0.25 ? 'schwarz' : 'grau';
  const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  if (s < 0.25 && l > 0.85) return 'farblos';
  let h = max === r ? ((g - b) / d) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4; h = (h * 60 + 360) % 360;
  const name = h < 15 || h >= 345 ? (l > 0.7 ? 'rosa' : 'rot') : h < 40 ? 'orange' : h < 65 ? 'gelb' : h < 170 ? 'grün'
    : h < 200 ? 'türkis' : h < 255 ? 'blau' : h < 290 ? 'violett' : (l > 0.6 ? 'rosa' : 'pink');
  return l > 0.85 ? 'hell' + name : name;
}
/** Color name from farbName() for display in the chosen language (farbName itself stays German, probenVerlauf compares with it). */
const COLOR_NAMES = { farblos: T('pictograms.colourless'), schwarz: T('pictograms.black'), grau: T('pictograms.grey'), rosa: T('pictograms.pink'), rot: T('pictograms.red'), orange: T('pictograms.orange'),
  gelb: T('pictograms.yellow'), grün: T('pictograms.green'), türkis: T('pictograms.turquoise'), blau: T('pictograms.blue'), violett: T('pictograms.violet'), pink: T('pictograms.hotPink') };
const colorText = name => name.startsWith('hell') ? T('pictograms.lightColour', { color: COLOR_NAMES[name.slice(4)] || name.slice(4) }) : COLOR_NAMES[name] || name;

/** Show the color change of the test large: animated tube and both colors named (color and titration tests only). */
/** Short duration for key figures: „3 min“, „90 s“. */
const shortDuration = d => d >= 60 && d % 60 === 0 ? `${d / 60} min` : durationText(d);
/** Number from the German text in the notation of the language, with the same number of decimals („1,00“ → „1.00“). */
const numberFromText = z => { const st = (z.split(/[,.]/)[1] || '').length; return fmt(Number(z.replace(',', '.')), st); };

/** Key figure of a step for card strip and bar (as on the package insert: „2 ml“, „5 ×“, „10 s“, „ablesen“).
 *  Field `short` of the instructions, otherwise derived from the German step text. */
function keyDetail(t, i) {
  const s = t.steps[i];
  if (s.short) return s.short;
  const x = mainText(s), d = s.durationSeconds || 0, kind = pictogramTypeIn(t, s);
  const m = re => x.match(re);
  switch (kind) {
    case 'photometer': return d ? shortDuration(d) : T('pictograms.keyMeter');
    case 'wipe': return T('pictograms.keyWipe');
    case 'rinse': { const z = m(/(\d+|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn)\s*-?\s*mal/i);
      const n = z && ({ zwei: 2, drei: 3, vier: 4, fünf: 5, sechs: 6, sieben: 7, acht: 8, neun: 9, zehn: 10 }[z[1].toLowerCase()] || z[1]);
      return n ? `${n} ×` : T('pictograms.keyRinse'); }
    case 'drawUp': { const z = m(/(\d+(?:[,.]\d+)?)\s*ml(?![-\w])/); return z ? `${numberFromText(z[1])} ml` : T('pictograms.keyDrawUp'); }
    case 'shake': return T('pictograms.keyShake');
    case 'setUp': return T('pictograms.keySetOut');
    case 'read': return /notieren/i.test(x) ? T('pictograms.keyNoteDown') : T('pictograms.keyRead');
    case 'titrate': {
      // What happens in this titration step (instead of a blanket „titrieren“), in order of specificity
      const z = m(/nach jedem Tropfen[^.;]*?(?:(\d+)\s*[–-]\s*)?(\d+)\s*Sekunden/i); if (z) return `⟳ ${z[2]} s`;
      const ml = m(/(?:die ersten|zügig die ersten)\s+(\d+(?:[,.]\d+)?)\s*ml/i); if (ml) return `${numberFromText(ml[1])} ml`;
      if (/titrator schrauben|anschrauben/i.test(x)) { const w = m(/(\d+)\s*Sekunden\s+warten/i); return w ? `${w[1]} s` : T('pictograms.keyScrewOn'); }
      if (/in den titrator stecken/i.test(x)) return T('pictograms.keyInsert');
      if (/notieren/i.test(x)) return T('pictograms.keyNoteDown');
      if (/^aufhören/i.test(x)) return T('pictograms.keyEndColour');
      if (/kleinen portionen/i.test(x)) return T('pictograms.keyInPortions');
      const sec = m(/(\d+)\s*Sekunden/i); if (sec && /schwenk/i.test(x)) return `${sec[1]} s`;
      if (/(\d+)er-tropfen/i.test(x)) return `${m(/(\d+)er-tropfen/i)[1]} ×`;
      if (/einzeln tropfen/i.test(x)) return T('pictograms.keyOneByOne');
      if (/tropfen zähl/i.test(x)) return T('pictograms.keyCount');
      return /tropfenweise/i.test(x) ? T('pictograms.keyDropwise') : /endfarbe/i.test(x) ? T('pictograms.keyEndColour') : T('pictograms.keyTitrate');
    }
    case 'drops': { const z = m(/(\d+)\s*Tropfen/i); return z ? `${z[1]} ×` : T('common.drops'); }
    case 'powder': { const z = m(/(\d+|½)\s*(?:gestrichene[nr]?\s+)?(?:Mess)?[Ll]öffel/); return z ? `${z[1]} ${T('pictograms.keyScoop')}` : T('pictograms.keyPowder'); }
    case 'swirl': { const z = m(/(\d+)\s*Sekunden/i) || m(/(\d+)\s*Minuten?/i); if (z) return `${z[1]} ${/Minute/i.test(z[0]) ? 'min' : 's'}`;
      const u = m(/(\d+)\s*-?\s*mal/i); return u ? `${u[1]} ×` : d ? shortDuration(d) : T('pictograms.keySwirl'); }
    case 'wait': { if (d) return shortDuration(d); const z = m(/(\d+)\s*Minuten?/i); if (z) return `${z[1]} min`;
      const sec = m(/(\d+)\s*Sekunden/i); return sec ? `${sec[1]} s` : T('pictograms.keyWait'); }
    case 'colorChart': return T('pictograms.keyColourChart');
    case 'comparator': return T('pictograms.keyComparator');
    case 'table': return T('pictograms.keyTable');
    case 'calculate': return T('pictograms.keyCalculate');
    // Total amount before partial amounts („zweimal 4 ml (zusammen 8 ml)“), otherwise mark („bis zur 10-ml-Marke“), otherwise first amount
    case 'fill': { const z = m(/(?:zusammen|also)\s+(\d+(?:[,.]\d+)?)\s*ml/i) || m(/(\d+(?:[,.]\d+)?)\s*ml/) || m(/(\d+)-ml-Marke/i);
      return z ? `${numberFromText(z[1])} ml` : ''; }
    default: return d ? shortDuration(d) : '';
  }
}

/** Reagent of a step for the label of the test card: field `reagent` („-“ = none), otherwise recognized from the German text
 *  (text in parentheses does not count). Only for additions (drops, spoon, syringe, titration). „Reagenz A“ → „A“,
 *  „KH-Reagenz“ → „KH“, Aquaforest „B-KH“ → „B“. Titration without its own mention: reagent of the syringe drawn up last. */
const REAGENT_RE = /\b(?:Reagenz(?:ien)?\s+([A-D])\b|((?:NO[23]|PO4|NH[34]|SiO4|Si|KH|Ca|Mg|K|Sr|B|I2|O2|Cu|Fe)-(?:\d|Ind))\b|(HI\s?\d{3,4}[A-Z]*(?:-\d+)?)\b|(Titrant)\b|(KH|NH3|NH4|pH|Cu|Fe|PO4|NO2|NO3|Sr|I2|I|B|O2)-(?:Reagenz|Pulver)\b(?!\s+[A-D]\b)|([A-D])-(?:KH|Ca|Mg|NO3|PO4|K)\b)/g;
function reagentFrom(t, i) {
  const s = t.steps[i];
  if (s.reagent) return s.reagent === '-' ? '' : s.reagent;
  const kind = pictogramTypeIn(t, s);
  // Addition: matching image type or addition word in the text (e.g. „4 Tropfen Reagenz C zugeben, … zurück in den Komparator“);
  // no addition: „Flaschen vor Gebrauch schütteln“
  const addition = ['drops', 'powder', 'titrate', 'fill', 'wipe', 'drawUp'].includes(kind) || /zugeben|hinzufügen|\bgeben\b|Tropfen|Löffel|Päckchen/i.test(mainText(s));
  if (!addition || kind === 'table' || kind === 'calculate' || /vor Gebrauch/i.test(mainText(s))) return '';   // Table/calculation: drops are counted, not added
  const found = text => [...new Set([...text.replace(/\(.*?\)/g, '').matchAll(REAGENT_RE)]
    .map(m => m[1] || m[2] || (m[3] && m[3].replace(/\s/g, '')) || m[4] || m[5] || m[6]))];
  let f = found(mainText(s));
  if (!f.length && kind === 'titrate') {
    for (let j = i - 1; j >= 0 && !f.length; j--) if (['fill', 'titrate', 'drawUp'].includes(pictogramTypeIn(t, t.steps[j]))) f = found(mainText(t.steps[j]));
  }
  return f[0] || '';   // only the first: later mentions are often notes („Reagenz B wird nicht gebraucht“)
}

/** Reagent mentions in the displayed step text (all languages), for highlighting like the label of the test card:
 *  including the further letters of an enumeration („Reagenzien A, C und D“, „reagenti A, C e D“, „reagents A, C and D“),
 *  „Reagenz A“ / „reagente A“ / „reagent B-KH“ / „titrant C“, codes such as Mg-1, KH-Ind, HI781A-0, „KH-Reagenz“,
 *  „reagente NH3“, Aquaforest „B-KH“. Same rule in the Mac app (`TestPictogram.reagentMention`). */
const REAGENT_MENTION = /\b(?:(?:Reagenz(?:ien)?|[Rr]eagent[ei]|[Rr]eagents?|[Tt]itrant)\s+[A-D](?:-(?:KH|Ca|Mg|NO3|PO4|K))?\b|(?:NO[23]|PO4|NH[34]|SiO4|Si|KH|Ca|Mg|K|Sr|B|I2|O2|Cu|Fe)-(?:\d|Ind)\b|HI\s?\d{3,4}[A-Z]+(?:-\d+)?|(?:KH|NH3|NH4|pH|Cu|Fe|PO4|NO2|NO3|Sr|I2|O2)-(?:Reagenz|Pulver)\b|[Rr]eagente\s+(?:KH|NH3|NH4|pH|Cu|Fe|PO4|NO2|NO3|Sr|I2|O2)\b|(?:KH|NH3|NH4|pH|Cu|Fe|PO4|NO2|NO3|Sr|I2|O2)\s+reagent\b|[A-D]-(?:KH|Ca|Mg|NO3|PO4|K)\b|(?<=(?:Reagenz(?:ien)?|[Rr]eagent[ei]|[Rr]eagents?)\s{1,2}[A-D](?:\s{0,2},\s{0,2}[A-D]){0,4}(?:\s{0,2},\s{0,2}|\s{1,2}(?:und|oder|e|o|and|or)\s{1,2}))[A-D]\b)/g;
/** Step text as HTML with highlighted reagents; the separate field `reagent` (test editor) is searched as well. */
function stepHtml(text, s) {
  // Variants at the end („Variante bei …: …“) as separate boxes below the step
  const { mainPart, variants } = splitVariants(text);
  const capitalize = x => x.charAt(0).toLocaleUpperCase(LOCALE) + x.slice(1);
  const boxes = variants.map(x => `<span class="variant" title="${T('pictograms.variant')}"><b>↳ ${esc(capitalize(x.condition))}:</b> ${reagentHtml(x.text, s)}</span>`).join('');
  // Preparatory part at the beginning („Vorbereitung: … .“) as a separate, set-off box above the actual step
  const v = PREPARATION.exec(mainPart);
  if (v) return `<span class="preparation"><b>${esc(v[1])}:</b> ${reagentHtml(v[2], s)}</span>${reagentHtml(mainPart.slice(v[0].length), s)}${boxes}`;
  return reagentHtml(mainPart, s) + boxes;
}
/** „Vorbereitung:“ (it „Preparazione:“, en „Preparation:“) at the start of a step up to the end of the first sentence. Like `TestPictogram.preparation` (Mac). */
const PREPARATION = /^(Vorbereitung|Preparazione|Preparation):\s*(.+?\.)(?:\s+|$)/;
function reagentHtml(text, s) {
  const custom = s?.reagent && s.reagent !== '-' ? s.reagent : '';
  const regexPattern = custom ? new RegExp(REAGENT_MENTION.source + '|' + custom.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'g') : REAGENT_MENTION;
  let html = '', pos = 0;
  for (const m of text.matchAll(regexPattern)) {
    html += esc(text.slice(pos, m.index)) + `<mark class="reagent-text">${esc(m[0])}</mark>`;
    pos = m.index + m[0].length;
  }
  return html + esc(text.slice(pos));
}

/** Test with color change (titration or color card, no meter). */
const testWithColor = t => { const ty = t.steps.map(s => pictogramTypeIn(t, s)); return ty.some(x => x === 'titrate' || x === 'colorChart' || x === 'comparator') && !ty.includes('photometer'); };

/** Short version of a long note text for “more”: the first sentence (sentence end = period after at least three letters/
 *  digits, then a capital letter – „z. B.“ or „ca. 300“ do not split); if it is longer than HINT_SHORT characters, cut at a
 *  word boundary with „…“. null = text is short enough. Like `HintWithMore.preview` (Mac). */
const HINT_SHORT = 120;
function hintPreview(text) {
  if (text.length <= HINT_SHORT) return null;
  const m = /(?<=[\p{L}\d)\]]{3})\.\s+(?=\p{Lu})/u.exec(text);
  const sentence = m ? text.slice(0, m.index + 1) : text;
  if (sentence.length <= HINT_SHORT) return sentence;
  const cut = sentence.lastIndexOf(' ', HINT_SHORT - 10);
  return sentence.slice(0, cut > 40 ? cut : HINT_SHORT - 10).replace(/[\s,;:–(]+$/, '') + ' …';
}
/** Long note shortened to a few lines (CSS `.note.clamp`) with “Show more” / “Show less”; the button only appears when the
 *  text is really cut off, checked again when the width changes. */
// Heading of an own additive: „Maker – Name“ like in the product lists (ReefCore Additive.displayName)
function ownTitle(a) {
  const m = (a.manufacturer || '').trim(), n = ownGet(a, 'name');
  if (!n) return T('settings.newOwnAdditive');
  return m && !n.toLowerCase().startsWith(m.toLowerCase()) ? `${m} – ${n}` : n;
}

function noteWithMore(note, button) {
  if (!note || !button) return;
  const check = () => { if (note.classList.contains('clamp')) button.hidden = note.scrollHeight <= note.clientHeight + 1; };
  button.addEventListener('click', ev => {
    ev.preventDefault(); ev.stopPropagation();   // in the measurement list the button sits inside the row's link
    const open = note.classList.toggle('clamp') === false;
    button.setAttribute('aria-expanded', String(open));
    button.textContent = T(open ? 'overview.showLess' : 'overview.showMore');
  });
  check();
  if (window.ResizeObserver) new ResizeObserver(check).observe(note);
}
/** iPhone (under 600 px): long explanations and info boxes are shortened to three lines with “Show more” (since 2026-12-05).
 *  Only from five lines on; warnings, dangers, safety notes, test steps and help pages always stay whole. Runs again for all
 *  new content (views redraw parts of themselves) and when the device turns. */
const LONG_TEXT = '#content p.muted, #content .message.info, #content div.info';
function shortenLongTexts() {
  if (!matchMedia('(max-width: 599px)').matches) return;
  for (const e of document.querySelectorAll(LONG_TEXT)) {
    if (e.dataset.long || e.offsetParent === null || e.closest('.help-page, .testhints, .safety, .steps, .measrow, .field, dialog, a, button, label')) continue;
    const cs = getComputedStyle(e);
    const lh = parseFloat(cs.lineHeight) || 1.45 * parseFloat(cs.fontSize);
    if (e.clientHeight - parseFloat(cs.paddingTop) - parseFloat(cs.paddingBottom) < lh * 4.5) continue;
    e.dataset.long = '1';
    e.style.setProperty('--clamp', `${Math.floor(lh * 3)}px`);
    e.classList.add('long-clamp');
    const b = document.createElement('button');
    b.type = 'button'; b.className = 'more-link note-more long-more'; b.textContent = T('overview.showMore'); b.setAttribute('aria-expanded', 'false');
    b.addEventListener('click', ev => {
      ev.preventDefault();
      const open = e.classList.toggle('long-clamp') === false;
      b.setAttribute('aria-expanded', String(open));
      b.textContent = T(open ? 'overview.showLess' : 'overview.showMore');
    });
    e.after(b);
    // under the start of the text, also when the text has its own margin or padding
    const shift = e.getBoundingClientRect().left + parseFloat(cs.paddingLeft) - b.getBoundingClientRect().left;
    if (shift > 0) b.style.marginLeft = `${Math.round(shift)}px`;
  }
}
let longTextQueued = false;
const shortenLater = () => { if (!longTextQueued) { longTextQueued = true; setTimeout(() => { longTextQueued = false; shortenLongTexts(); }, 30); } };
const LONG_TEXT_OBSERVER = new MutationObserver(shortenLater);   // kept in a constant: an observer nobody references may be collected
LONG_TEXT_OBSERVER.observe(document.getElementById('content'), { childList: true, subtree: true });
addEventListener('resize', shortenLater);
/** Notes on the instructions (German only, unchecked, uncertainties) briefly at the end of the steps, so that one does not have to
 *  scroll past them during the test; long notes can be expanded with “more”. */
function testHints(t) {
  const list = [];
  if (!t.verified) list.push(`<div class="message warning">${T('tests.uncheckedNotCompared')}</div>`);
  if (!testTranslated(t)) list.push(`<div class="message info">${T('tests.onlyInGerman')}</div>`);
  const u = testUncertain(t);
  if (u) {
    const short = hintPreview(u);
    list.push(short ? `<div class="message info notice-more"><span><span class="h-short">${esc(short)}</span><span class="h-long" hidden>${esc(u)}</span> <button type="button" class="more-link" data-more aria-expanded="false">${T('common.more')}</button></span></div>`
      : `<div class="message info">${esc(u)}</div>`);
  }
  return list.length ? `<div class="card"><h2>${T('tests.instructionNotes')}</h2><div class="testhints">${list.join('')}</div></div>` : '';
}

/** Bar above the steps (stays at the top): small tube with color change, step dots with key figure,
 *  color bar with the sample colors in the sequence. `current` = index of the first open step. */
function testBar(t, done, current) {
  const [v0, b0] = SAMPLE_COLOR[t.parameter] || ['#eef4fa', '#378add'];
  const from = hexColor(t.startColor, v0), to = hexColor(t.endColor, b0);
  const points = t.steps.map((_, i) => { const finished = done.has(i), isCurrent = i === current;
    return `<button type="button" class="tb-dot${finished ? ' done' : ''}${isCurrent ? ' current' : ''}" data-target="${i}" aria-label="${T('common.stepNumber', { n: i + 1 })}" title="${T('common.stepNumber', { n: i + 1 })}"><span class="tb-no">${finished ? '✓' : i + 1}</span><span class="tb-short">${esc(keyDetail(t, i))}</span></button>`; }).join('');
  const many = t.steps.length > 6 ? ' many' : '';
  if (!testWithColor(t)) return `<div class="testbar"><div class="tb-dots${many}">${points}</div></div>`;
  // Sample colors in the sequence (without repetitions) for bar and names
  const v = sampleProgression(t), colors = [v[0].before, ...v.map(x => x.after)].filter((f, i, a) => i === 0 || f !== a[i - 1]);
  const stops = colors.map((f, i) => `${f} ${Math.round(i / Math.max(1, colors.length - 1) * 100)}%`).join(', ');
  const names = [...new Set(colors.map(f => colorText(colorName(f))))];
  return `<div class="testbar" style="--from:${from};--to:${to}">
    <svg class="tb-tube" viewBox="0 0 30 60" aria-hidden="true"><path d="M7 4v44a8 8 0 0 0 16 0V4" fill="none" stroke="var(--ink)" stroke-width="2" stroke-linecap="round"/><rect class="cc-fill" x="8.5" y="20" width="13" height="34" rx="6"/></svg>
    <div class="tb-content"><div class="tb-dots${many}">${points}</div>
      <div class="tb-bar" style="background:linear-gradient(90deg, ${stops})" role="img" aria-label="${T('tests.sampleColour')}: ${esc(names.join(' → '))}"></div>
      <div class="tb-names">${names.map(n => `<span>${esc(n)}</span>`).join('')}</div></div></div>`;
}

/** Card strip as on the package insert: per step key figure, image and sample color afterwards; tap completes the step or starts
 *  its timer (opens a completed one again). */
/** Columns of the card strip: at most TS_MAX tiles per row and each at least TS_MIN px wide; otherwise as few
 *  rows as needed and the tiles evenly distributed (5 → 3+2, 6 → 3+3, 8 → 4+4, 10 → 4+4+2). Like in the Mac app. */
const TS_MIN = 76, TS_GAP = 6, TS_MAX = 4;
const stripColumns = (n, width) => {
  const perRow = Math.max(1, Math.min(TS_MAX, Math.floor((width + TS_GAP) / (TS_MIN + TS_GAP))));
  return Math.ceil(n / Math.ceil(n / perRow));
};
const setStripColumns = el => el.style.setProperty('--columns', stripColumns(el.children.length, el.clientWidth));
const STRIP_RO = typeof ResizeObserver === 'function' ? new ResizeObserver(e => e.forEach(x => setStripColumns(x.target))) : null;
function observeStrip(el) {
  if (!el) return;
  setStripColumns(el);
  if (STRIP_RO) { STRIP_RO.disconnect(); STRIP_RO.observe(el); }
}

function testStrip(t, done, current) {
  const [v0, b0] = SAMPLE_COLOR[t.parameter] || ['#eef4fa', '#378add'];
  const from = hexColor(t.startColor, v0), to = hexColor(t.endColor, b0), v = sampleProgression(t);
  return `<div class="teststrip" role="list">${t.steps.map((s, i) => {
    const kind = pictogramTypeIn(t, s), isCurrent = i === current;
    // The number of drops is already shown as the key figure above the image, so not again in the pictogram
    const image = kind ? pictogram(kind, from, to, null, isCurrent ? v[i].before : v[i].after, v[i].after, titrationFromBottle(t, i)) : '';
    const d = s.durationSeconds || 0;
    const action = done.has(i) ? T('tests.markStepOpen', { n: i + 1 }) : d >= TIMER_MIN ? T('tests.startTimer', { duration: durationText(d) }) : T('tests.markStepDone', { n: i + 1 });
    return `<button type="button" role="listitem" class="ts-tile${done.has(i) ? ' done' : ''}${isCurrent ? ' current' : ''}" data-target="${i}" title="${esc(action)}" aria-label="${T('common.stepNumber', { n: i + 1 })}: ${esc(keyDetail(t, i))} – ${esc(action)}">
      <span class="ts-short">${esc(keyDetail(t, i)) || '&nbsp;'}</span><span class="ts-picture">${image}</span>
      ${(r => r ? `<span class="ts-reagent" title="${T('common.reagent')}">${esc(r)}</span>` : '<span class="ts-reagent empty"></span>')(reagentFrom(t, i))}<span class="ts-no">${done.has(i) ? '✓' : i + 1}</span></button>`;
  }).join('')}</div>`;
}

/** Pictogram for a step of a test (or empty). */
/** Color of the uncolored sample (aquarium water before the first reagent). */
const UNCOLORED = '#eef3f6';
/** Color for a color word named in the step, if it does not match the test colors (approximation). */
const WORD_COLORS = { rosa: '#f2a7c3', pink: '#e64980', rot: '#e03131', lila: '#9775fa', violett: '#845ef7', blau: '#4c8de0',
  grün: '#40c057', gelb: '#fcc419', orange: '#f08c3a', türkis: '#3bc9db', grau: '#adb5bd' };

/** Color of the sample before and after each step. The sample starts uncolored; the first reagent colors it
 *  to the initial color, the titration or color development (waiting) leads to the final color. If a step names a
 *  color („die Lösung ist jetzt rosa“, „bleibt farblos“), that one applies; if it describes a change, it goes to the final color. */
function sampleProgression(t) {
  const [v0, b0] = SAMPLE_COLOR[t.parameter] || ['#eef4fa', '#378add'];
  const from = hexColor(t.startColor, v0), to = hexColor(t.endColor, b0);
  const stepTypes = t.steps.map(s => pictogramTypeIn(t, s)), titration = stepTypes.includes('titrate');
  const fits = (color, w) => colorName(color).includes(w) || (w === 'lila' && /violett|pink|rosa/.test(colorName(color)));
  let sampleState = UNCOLORED;
  return t.steps.map((s, i) => {
    const text = mainText(s).toLowerCase(), kind = stepTypes[i], before = sampleState;
    // A fixed sample color of the instructions (field `sample`) takes precedence
    if (s.sample) {
      sampleState = s.sample === 'start' ? from : s.sample === 'end' ? to : s.sample === 'colorless' ? UNCOLORED : s.sample === 'same' ? sampleState : hexColor(s.sample, sampleState);
      return { before, after: sampleState };
    }
    // Only drawing up the syringe or attaching the tip: nothing changes about the sample
    if (/aufzieh|aufgezogen|anschrauben|aufstecken|spitze .*(stecken|setzen)|spritze .*füllen|spritze mit .*füllen/.test(text)
      && !/zugeb|tropfenweise|titrier|in die (probe|küvette|messprobe|messküvette)|ins testgefäß|in das testgefäß/.test(text)) return { before, after: sampleState };
    // Color words only as a word of their own („blau“, not „Blaustich“) and only if it is about the sample – not „rote Skala“
    const mentionsSample = /probe|lösung|farbe|färbt|wird|ist |umschl|nach |bleibt/.test(text);
    const words = mentionsSample ? [...text.matchAll(/(?<![a-zäöüß])(farblos|ungefärbt|klar|rosa|pink|rot|lila|violett|blau|grün|gelb|orange|türkis|grau)(?![a-zäöüß])/g)].map(m => m[1]) : [];
    const targetWord = (text.match(/(?:nach|zu)\s+(?:klar\s+)?(farblos|rosa|pink|rot|lila|violett|blau|grün|gelb|orange|türkis|grau)(?![a-zäöüß])/) || [])[1];
    const reagent = kind === 'drops' || kind === 'powder' || kind === 'titrate'
      || (kind === 'fill' && /reagenz|titrant|\b(ca|mg|kh|no3|po4|k|alk)[- ]?\d|zugeben|hinzufügen/.test(text) && !/aquarienwasser|beckenwasser|spül/.test(text));
    const colorFor = w => /farblos|ungefärbt/.test(w) ? UNCOLORED : fits(to, w) && !fits(from, w) ? to : fits(from, w) ? from : WORD_COLORS[w] || sampleState;
    const addition = kind !== 'titrate' || /tropfenweise|zugeb|zugabe|umschl|titrieren,|bis /.test(text);
    if (/umschl|färbt sich|verfärb|ändert sich|farbe ändert|wechselt|farbwechsel|bis die (farbe|lösung|probe)|von \w+ (über [\w/]+ )?(nach|zu) /.test(text)) {
      // Change: target color is the last color named („… nach rosa“), otherwise the final color of the test
      const target = targetWord || words.filter(w => w !== 'klar').at(-1);
      sampleState = target ? colorFor(target) : to;
    }
    else if (words.some(w => w !== 'klar')) sampleState = colorFor(words.filter(w => w !== 'klar').at(-1));
    else if (kind === 'titrate' && addition) sampleState = to;
    else if (reagent && sampleState === UNCOLORED) sampleState = from;
    else if (!titration && kind === 'wait' && sampleState !== UNCOLORED) sampleState = to;   // Color test: color develops
    // Color test without a waiting step (e.g. Salifert pH): at the latest at the last reading on the color card the final color applies
    else if (!titration && !stepTypes.includes('wait') && (kind === 'colorChart' || kind === 'comparator') && i === Math.max(stepTypes.lastIndexOf('colorChart'), stepTypes.lastIndexOf('comparator')) && sampleState !== UNCOLORED) sampleState = to;
    // same color name before and after (e.g. uncolored → colorless reagent): no visible change
    return { before, after: colorName(before) === colorName(sampleState) ? before : sampleState };
  });
}

function stepPictogram(t, s) {
  const kind = pictogramTypeIn(t, s); if (!kind) return '';
  const [v0, b0] = SAMPLE_COLOR[t.parameter] || ['#eef4fa', '#378add'];
  const from = hexColor(t.startColor, v0), to = hexColor(t.endColor, b0);
  const { before, after } = sampleProgression(t)[t.steps.indexOf(s)];
  // The number of drops is already shown as the key figure above the image, so not again in the pictogram
  return pictogram(kind, from, to, null, before, after, titrationFromBottle(t, t.steps.indexOf(s)));
}

// Keep the screen on while a test is open or a timer runs (reasons 'test', 'timer'). Over HTTPS the Screen Wake Lock API
// (Safari 16.4+, home-screen apps from iOS 18.4); without a secure context (home address over http://) it does not exist, then a
// silent 1-s video loops invisibly (also when the browser refuses the wake lock) – iOS leaves the screen on while a video plays (same approach as the NoSleep.js library).
// Video made for ReefVista with ffmpeg: 16×16 px black, 5 fps, silent AAC track, H.264 baseline, 2.3 KB. iOS pauses the lock when
// the page is hidden, so it is taken again on return; the video can only start after a tap, so every tap retries while it is paused.
const AWAKE_VIDEO = 'data:video/mp4;base64,AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAXhbW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAfQAAAH0AAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwAAAnJ0cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAAAH0AAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAABAAAAAQAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAAB9AAAAAAAABAAAAAAHqbWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAAAoAAAAKABVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUAAAAAAAAAAAAAAABWaWRlb0hhbmRsZXIAAAABlW1pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYAAAAAAAAAAQAAAAx1cmwgAAAAAQAAAVVzdGJsAAAAuXN0c2QAAAAAAAAAAQAAAKlhdmMxAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAABAAEABIAAAASAAAAAAAAAABFUxhdmM2My4yNC4xMDAgbGlieDI2NAAAAAAAAAAAAAAAGP//AAAAL2F2Y0MBQsAe/+EAFmdCwB7ZHsBEAAADAAQAAAMAKDxYuSABAAZoy4BlEyAAAAAQcGFzcAAAAAEAAAABAAAAFGJ0cnQAAAAAAAAVgAAAAAAAAAAYc3R0cwAAAAAAAAABAAAABQAACAAAAAAUc3RzcwAAAAAAAAABAAAAAQAAABxzdHNjAAAAAAAAAAEAAAABAAAAAQAAAAEAAAAoc3RzegAAAAAAAAAAAAAABQAAAoYAAAALAAAACwAAAAoAAAAKAAAAJHN0Y28AAAAAAAAABQAABiYAAAi0AAAIxwAACNYAAAjoAAACmXRyYWsAAABcdGtoZAAAAAMAAAAAAAAAAAAAAAIAAAAAAAAfQAAAAAAAAAAAAAAAAQEAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAACRlZHRzAAAAHGVsc3QAAAAAAAAAAQAAH0AAAAQAAAEAAAAAAhFtZGlhAAAAIG1kaGQAAAAAAAAAAAAAAAAAAB9AAAAkAFXEAAAAAAAtaGRscgAAAAAAAAAAc291bgAAAAAAAAAAAAAAAFNvdW5kSGFuZGxlcgAAAAG8bWluZgAAABBzbWhkAAAAAAAAAAAAAAAkZGluZgAAABxkcmVmAAAAAAAAAAEAAAAMdXJsIAAAAAEAAAGAc3RibAAAAH5zdHNkAAAAAAAAAAEAAABubXA0YQAAAAAAAAABAAAAAAAAAAAAAQAQAAAAAB9AAAAAAAA2ZXNkcwAAAAADgICAJQACAASAgIAXQBUAAAAAAB9AAAABcAWAgIAFFYhW5QAGgICAAQIAAAAUYnRydAAAAAAAAB9AAAABcAAAABhzdHRzAAAAAAAAAAEAAAAJAAAEAAAAAExzdHNjAAAAAAAAAAUAAAABAAAAAQAAAAEAAAACAAAAAgAAAAEAAAAEAAAAAQAAAAEAAAAFAAAAAgAAAAEAAAAGAAAAAQAAAAEAAAA4c3RzegAAAAAAAAAAAAAACQAAABUAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAChzdGNvAAAAAAAAAAYAAAYRAAAIrAAACL8AAAjSAAAI4AAACPIAAAAac2dwZAEAAAByb2xsAAAAAgAAAAH//wAAABxzYmdwAAAAAHJvbGwAAAABAAAACQAAAAEAAABidWR0YQAAAFptZXRhAAAAAAAAACFoZGxyAAAAAAAAAABtZGlyYXBwbAAAAAAAAAAAAAAAAC1pbHN0AAAAJal0b28AAAAdZGF0YQAAAAEAAAAATGF2ZjYzLjE2LjEwMAAAAAhmcmVlAAAC7W1kYXTeAgBMYXZjNjMuMjQuMTAwAAAAQA4AAAJyBgX//27cRem95tlIt5Ys2CDZI+7veDI2NCAtIGNvcmUgMTY1IHIzMjIyIGIzNTYwNWEgLSBILjI2NC9NUEVHLTQgQVZDIGNvZGVjIC0gQ29weWxlZnQgMjAwMy0yMDI1IC0gaHR0cDovL3d3dy52aWRlb2xhbi5vcmcveDI2NC5odG1sIC0gb3B0aW9uczogY2FiYWM9MCByZWY9MyBkZWJsb2NrPTE6LTM6LTMgYW5hbHlzZT0weDE6MHgxMTEgbWU9aGV4IHN1Ym1lPTcgcHN5PTEgcHN5X3JkPTIuMDA6MC43MCBtaXhlZF9yZWY9MSBtZV9yYW5nZT0xNiBjaHJvbWFfbWU9MSB0cmVsbGlzPTEgOHg4ZGN0PTAgY3FtPTAgZGVhZHpvbmU9MjEsMTEgZmFzdF9wc2tpcD0xIGNocm9tYV9xcF9vZmZzZXQ9LTQgdGhyZWFkcz0xIGxvb2thaGVhZF90aHJlYWRzPTEgc2xpY2VkX3RocmVhZHM9MCBucj0wIGRlY2ltYXRlPTEgaW50ZXJsYWNlZD0wIGJsdXJheV9jb21wYXQ9MCBjb25zdHJhaW5lZF9pbnRyYT0wIGJmcmFtZXM9MCB3ZWlnaHRwPTAga2V5aW50PTI1MCBrZXlpbnRfbWluPTUgc2NlbmVjdXQ9NDAgaW50cmFfcmVmcmVzaD0wIHJjX2xvb2thaGVhZD00MCByYz1jcmYgbWJ0cmVlPTEgY3JmPTUxLjAgcWNvbXA9MC42MCBxcG1pbj0wIHFwbWF4PTY5IHFwc3RlcD00IGlwX3JhdGlvPTEuNDAgYXE9MToxLjIwAIAAAAAMZYiEBTOcmKAAIQOAAAAgBwAAIAcAAAAHQZo4Cmc6gAAAIAcAACAHAAAAB0GaVAKZzqAAACAHAAAABkGaYBPOdQAAIAcAACAHAAAABkGagBLOdQAAIAc=';
const AWAKE = { reasons: new Set(), lock: null, video: null, fallback: false };
function keepAwake(reason, on) {
  on ? AWAKE.reasons.add(reason) : AWAKE.reasons.delete(reason);
  AWAKE.reasons.size ? awakeAcquire() : awakeRelease();
}
function awakeAcquire() {
  if (document.visibilityState !== 'visible') return;
  if (navigator.wakeLock && !AWAKE.fallback) {
    if (AWAKE.lock && !AWAKE.lock.released) return;
    AWAKE.lock = { released: false };   // placeholder against double requests
    navigator.wakeLock.request('screen').then(l => {
      AWAKE.lock = l;
      if (!AWAKE.reasons.size) awakeRelease();
    }).catch(() => { AWAKE.lock = null; AWAKE.fallback = true; if (AWAKE.reasons.size) awakeVideo(); });   // refused: use the video from now on
    return;
  }
  awakeVideo();
}
function awakeVideo() {
  if (!AWAKE.video) {
    const v = AWAKE.video = document.createElement('video');
    v.setAttribute('playsinline', ''); v.setAttribute('loop', ''); v.muted = true; v.setAttribute('muted', '');
    v.setAttribute('aria-hidden', 'true'); v.tabIndex = -1; v.src = AWAKE_VIDEO;
    Object.assign(v.style, { position: 'fixed', left: '-100px', top: '-100px', width: '1px', height: '1px', opacity: '0', pointerEvents: 'none' });
    document.body.append(v);
  }
  if (AWAKE.video.paused) AWAKE.video.play().catch(() => { });
}
function awakeRelease() {
  try { if (AWAKE.lock?.release) AWAKE.lock.release(); } catch { }
  AWAKE.lock = null;
  AWAKE.video?.pause();
}
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && AWAKE.reasons.size) awakeAcquire(); });
document.addEventListener('pointerdown', () => { if (AWAKE.reasons.size && AWAKE.video?.paused) awakeAcquire(); }, true);

// Timers: keep running across view changes in the bar at the top; end determined by timestamp (also with a throttled background).
// One per test (since 2026-12-29), so that e.g. phosphate can be measured while nitrate develops: another timer of the same test
// replaces its own, timers of other tests keep running. Each row names its test. `list`: test ID → timer, in the order of starting.
const TIMER = { list: new Map(), tick: null, sound: null, audio: null };
function timerStart(t, step) {
  timerStop(t.id);
  timerAudio();   // unlock sound within the click (iOS)
  const secs = t.steps[step].durationSeconds, row = document.createElement('div');
  const x = { test: t.id, step, row, duration: secs, rest: secs, end: Date.now() + secs * 1000, pause: false, expired: false };
  const title = `${t.manufacturer} ${testName(t)} · ${T('common.stepNumber', { n: step + 1 })}`;
  row.className = 'timer'; row.dataset.test = t.id;
  row.setAttribute('role', 'timer'); row.setAttribute('aria-label', title);
  // built once, then only the time, the bar and the pause label change: a new button four times a second swallowed clicks and the focus
  row.innerHTML = `<a class="timer-title" href="#test/${encodeURIComponent(t.id)}" title="${T('tests.openTest')}"><span class="timer-value" style="background:${valueColor(t.parameter)}">${esc(valueInfo(t.parameter)?.short || t.parameter)}</span><span>${esc(title)}</span></a>
    <div class="timer-clock"><div class="timer-time"></div><div class="timer-bar"><span></span></div></div>
    <div class="timer-buttons"><button type="button" class="button" data-t="pause"></button><button type="button" class="button" data-t="add">+30 s</button><button type="button" class="button" data-t="stop">${T('common.cancel')}</button></div>`;
  TIMER.list.set(t.id, x);
  $('#timerbar').append(row);
  timerTick();
}
/** Several timers are shown smaller; the height goes into a CSS variable, so the test bar stays below them. */
const timerHeight = () => {
  $('#timerbar').classList.toggle('several', TIMER.list.size > 1);
  document.documentElement.style.setProperty('--timerheight', $('#timerbar').offsetHeight + 'px');
};
function timerTick() {
  for (const x of [...TIMER.list.values()]) {
    if (x.expired) continue;
    if (!x.pause) x.rest = Math.max(0, (x.end - Date.now()) / 1000);
    if (x.rest <= 0) { timerExpired(x); continue; }
    const r = Math.ceil(x.rest), label = x.pause ? T('tests.resume') : T('tests.pause'), pause = $('[data-t=pause]', x.row);
    $('.timer-time', x.row).textContent = `${Math.floor(r / 60)}:${String(r % 60).padStart(2, '0')}`;
    $('.timer-bar span', x.row).style.width = `${(100 * (1 - x.rest / x.duration)).toFixed(1)}%`;
    if (pause.textContent !== label) pause.textContent = label;
  }
  timerUpdate();
}
/** Clock and screen lock only as long as a timer runs or the alarm sounds. */
function timerUpdate() {
  const running = [...TIMER.list.values()].some(x => !x.expired);
  if (running && !TIMER.tick) TIMER.tick = setInterval(timerTick, 250);
  if (!running) { clearInterval(TIMER.tick); TIMER.tick = null; }
  const awake = running || !!TIMER.sound;
  if (awake !== AWAKE.reasons.has('timer')) keepAwake('timer', awake);
  timerHeight();
}
/** Audio context for the timer sound; created or resumed within a click (iOS only allows sound after a user action).
    audioSession 'playback' (Safari 16.4+) lets the sound play even with the silent switch on, where supported. */
function timerAudio() {
  try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch { }
  try { TIMER.audio = TIMER.audio || new (window.AudioContext || window.webkitAudioContext)(); TIMER.audio.resume(); } catch { }
  return TIMER.audio;
}
/** One note: oscillator(s) with a short attack and an exponential decay. partials = [frequency factor, relative level]. */
function toneNote(a, out, t, f, dur, { type = 'sine', peak = .4, attack = .01, partials = [[1, 1]] } = {}) {
  partials.forEach(([k, level]) => {
    const o = a.createOscillator(), g = a.createGain();
    o.type = type; o.frequency.value = f * k; o.connect(g); g.connect(out);
    g.gain.setValueAtTime(.0001, t); g.gain.exponentialRampToValueAtTime(peak * level, t + attack); g.gain.exponentialRampToValueAtTime(.0001, t + dur);
    o.start(t); o.stop(t + dur + .05);
  });
}
/* Timer sounds, generated in the browser (no files, so no licence questions; the system sounds of macOS/iOS are not reachable from
   a web page). Each one lasts under 3 s, because the sound repeats every 4 s. Bell partials 1 : 2.76 : 5.4 = the first modes of a free
   bar/bell (approximation, derived); gong partials inharmonic on purpose. Frequencies: equal temperament, A4 = 440 Hz. */
const TIMER_SOUNDS = {
  beep: (a, o, t) => [0, .35, .7].forEach(d => toneNote(a, o, t + d, 880, .25, { attack: .02 })),
  bell: (a, o, t) => [0, .9].forEach(d => toneNote(a, o, t + d, 784, 1.6, { attack: .005, peak: .3, partials: [[1, 1], [2.76, .45], [5.4, .2]] })),
  gong: (a, o, t) => toneNote(a, o, t, 98, 2.8, { attack: .03, peak: .35, partials: [[1, 1], [1.48, .6], [2.13, .4], [2.9, .25], [4.1, .12]] }),
  marimba: (a, o, t) => [523.25, 659.25, 783.99, 1046.5].forEach((f, i) => toneNote(a, o, t + i * .16, f, .45, { attack: .004, peak: .45, partials: [[1, 1], [4, .15]] })),
  chime: (a, o, t) => [659.25, 783.99, 1046.5].forEach((f, i) => toneNote(a, o, t + i * .28, f, 1.2, { attack: .01, peak: .3, partials: [[1, 1], [2, .25]] })),
  alarmClock: (a, o, t) => [0, 1].forEach(d => [0, .12, .24, .36].forEach(e => toneNote(a, o, t + d + e, 1000, .09, { type: 'square', attack: .005, peak: .15 }))),
  soft: (a, o, t) => { toneNote(a, o, t, 523.25, 2.2, { attack: .35, peak: .3 }); toneNote(a, o, t + .5, 659.25, 2, { attack: .35, peak: .25 }); },
};
const TIMER_SOUND_IDS = ['beep', 'bell', 'gong', 'marimba', 'chime', 'alarmClock', 'soft', 'none'];
/** Chosen sound and volume, per device (localStorage reefvista.timerSound / reefvista.timerVolume, 0–100). Default: beep at 80 %. */
const timerSound = () => { const s = loadLocal('timerSound'); return TIMER_SOUND_IDS.includes(s) ? s : 'beep'; };
const timerVolume = () => { const v = loadLocal('timerVolume'); return Number.isFinite(v) ? Math.min(100, Math.max(0, v)) : 80; };
function playTimerSound(sound = timerSound(), volume = timerVolume()) {
  try {
    const a = TIMER.audio, play = TIMER_SOUNDS[sound]; if (!a || !play || !volume) return;
    const out = a.createGain(); out.gain.value = (volume / 100) ** 2; out.connect(a.destination);   // squared: closer to perceived loudness
    play(a, out, a.currentTime + .02);
  } catch { }
}
function beep() {
  playTimerSound();
  try { navigator.vibrate?.([300, 150, 300, 150, 300]); } catch { }
}
function timerExpired(x) {
  x.expired = true;
  // the alarm first: an error in the view must not keep it silent (code review 40). One alarm for all timers, it starts anew with each
  beep(); let n = 0;
  clearInterval(TIMER.sound);
  TIMER.sound = setInterval(() => {
    // repeat at most 40 s; then the screen may turn off again (code review 48)
    if (++n >= 10) timerSilent();
    beep();
  }, 4000);
  x.row.classList.add('expired');
  $('.timer-clock', x.row).innerHTML = `<div class="timer-time">${T('tests.timeUp')}</div>`;
  $('.timer-buttons', x.row).innerHTML = '<button type="button" class="button primary" data-t="stop">OK</button>';
  // the step counts as done: on screen if its test is open, otherwise in the remembered steps of the test
  try {
    if (OPEN_TEST?.id === x.test && OPEN_TEST.main.isConnected) OPEN_TEST.complete(x.step);
    else save('test.' + x.test, [...new Set([...(loadLocal('test.' + x.test) || []), x.step])]);
  } catch { }
}
function timerSilent() { clearInterval(TIMER.sound); TIMER.sound = null; timerUpdate(); }
/** Ends the timer of a test; the alarm stops with the last expired one. */
function timerStop(test) {
  const x = TIMER.list.get(test); if (!x) return;
  TIMER.list.delete(test); x.row.remove();
  if (![...TIMER.list.values()].some(y => y.expired)) timerSilent(); else timerUpdate();
}
document.addEventListener('click', ev => {
  const b = ev.target.closest('#timerbar [data-t]'), x = b && TIMER.list.get(b.closest('.timer').dataset.test); if (!x) return;
  if (b.dataset.t === 'stop') { timerStop(x.test); return; }
  if (b.dataset.t === 'add') { x.end += 30000; x.duration += 30; if (x.pause) x.rest += 30; }
  if (b.dataset.t === 'pause') { x.pause = !x.pause; if (!x.pause) x.end = Date.now() + x.rest * 1000; }
  timerTick();
});

function testEditor(main, id) {
  const isNew = !id || id === 'new';
  const template = isNew ? { id: '', manufacturer: '', name: '', parameter: 'nitrate', measuringRange: '', source: '', steps: [{ text: '' }], uncertain: '', verified: false }
    : S.testInstructions.find(x => x.id === decodeURIComponent(id));
  if (!template) { main.innerHTML = `<h1>${T('common.test')}</h1><p class="muted">${T('common.notFound')}</p>`; return; }
  const t = structuredClone(template);
  // Italian/English: the editor edits the translation (t.translations[LANGUAGE]: name, measuring range, note,
  // step texts). Manufacturer, value, source, waiting times, images and colors apply to all languages. Adding,
  // deleting or reordering steps only in German – the German text is the original, image type and color progression derive from it.
  const translate = LANGUAGE !== 'de' && !isNew;
  let u = null;
  if (translate) {
    const old = t.translations?.[LANGUAGE];
    u = old && old.steps?.length === t.steps.length ? structuredClone(old)
      : { name: old?.name ?? t.name, measuringRange: old?.measuringRange ?? t.measuringRange ?? null, uncertain: old?.uncertain ?? t.uncertain ?? null, safety: old?.safety ?? t.safety ?? null, care: old?.care ?? t.care ?? null, steps: t.steps.map(s => s.text) };
  }
  // A source in words (package leaflet) is translated; a web address applies to all languages
  const sourceInWords = translate && !!t.source && !t.source.includes('://');
  const original = german => translate && german ? `<div class="info">${T('testEditor.germanLabel')} ${esc(german)}</div>` : '';
  const text = (fid, title, value, wide = false, german = '', max = 0) => `<div class="field${wide ? ' wide' : ''}"><label for="${fid}">${title}</label><div class="input"><input id="${fid}" value="${esc(value || '')}"${max ? ` maxlength="${max}"` : ''}></div>${original(german)}</div>`;
  const stepsHTML = () => t.steps.map((s, i) => `<div class="step-edit" data-i="${i}">
      <div class="field wide"><label for="e-s${i}">${T('common.stepNumber', { n: i + 1 })}</label><div class="input"><textarea id="e-s${i}" rows="2">${esc(translate ? u.steps[i] : s.text)}</textarea></div>${original(s.text)}</div>
      <div class="step-edit-row">${field('e-d' + i, T('testEditor.waitingTime'), s.durationSeconds ?? null, 's', { decimals: 0 })}
        <div class="field short-field"><label for="e-r${i}">${T('common.reagent')}</label><div class="input"><input id="e-r${i}" maxlength="12" value="${esc(s.reagent || '')}" placeholder="${esc(reagentFrom({ ...t, steps: t.steps.map(x => ({ ...x, reagent: null })) }, i) || '–')}"></div></div>
        <div class="field short-field"><label for="e-k${i}">${T('testEditor.keyFigure')}</label><div class="input"><input id="e-k${i}" maxlength="14" value="${esc(s.short || '')}" placeholder="${esc(keyDetail({ ...t, steps: t.steps.map(x => ({ ...x, short: null })) }, i))}"></div></div>
        <div class="field picture-field"><label for="e-b${i}">${T('testEditor.picture')}</label><select id="e-b${i}"><option value="">${T('testEditor.automatic')}${(t2 => t2 ? ' (' + PICTOGRAMS[t2] + ')' : ` (${T('testEditor.pictureNone')})`)(pictogramType({ ...s, pictogram: null }))}</option><option value="none" ${s.pictogram === 'none' ? 'selected' : ''}>${T('testEditor.noPicture')}</option>${Object.entries(PICTOGRAMS).map(([k, n]) => `<option value="${k}" ${s.pictogram === k ? 'selected' : ''}>${esc(n)}</option>`).join('')}</select></div>
        ${translate ? '' : `<div class="step-buttons"><button type="button" class="button" data-a="up" data-i="${i}" aria-label="${T('testEditor.moveUp')}" title="${T('testEditor.moveUp')}">↑</button><button type="button" class="button" data-a="down" data-i="${i}" aria-label="${T('testEditor.moveDown')}" title="${T('testEditor.moveDown')}">↓</button><button type="button" class="button destructive" data-a="remove" data-i="${i}" aria-label="${T('testEditor.deleteStep')}" title="${T('testEditor.deleteStep')}">✕</button></div>`}</div></div>`).join('');
  main.innerHTML = `<h1>${isNew ? T('testEditor.newTest') : T('testEditor.editTest')}</h1><p class="subtitle">${T('testEditor.timerHint', { s: TIMER_MIN })}</p>
    ${translate ? messages([{ level: 'info', text: T('testEditor.translationHint') }]) : ''}
    ${isNew && LANGUAGE !== 'de' ? messages([{ level: 'info', text: T('testEditor.createInGermanHint') }]) : ''}
    <form id="t-form" class="card" autocomplete="off"><div class="fields spread">
      ${text('e-manufacturer', T('common.manufacturer'), t.manufacturer, false, '', MAXLEN.manufacturer)}${text('e-name', T('common.name'), translate ? u.name : t.name, false, t.name, MAXLEN.name)}
      <div class="field"><label for="e-value">${T('common.value')}</label><select id="e-value">${[...testValues(), ...(t.parameter && !testValues().includes(t.parameter) ? [t.parameter] : [])].map(w => `<option value="${w}" ${w === t.parameter ? 'selected' : ''}>${esc(valueInfo(w)?.name || w)}${isEnabled(w) ? '' : ' · ' + T('common.valueOff')}</option>`).join('')}</select></div>
      ${(v => `<div class="field wide"><label for="e-range">${T('testEditor.measuringRange')}</label><div class="input"><textarea id="e-range" rows="${Math.max(2, (v || '').split('\n').length)}">${esc(v || '')}</textarea></div>${original(t.measuringRange)}</div>`)(translate ? u.measuringRange : t.measuringRange)}
      <div class="field"><label for="e-colorFrom">${T('testEditor.colourBefore')}</label><div class="input"><input id="e-colorFrom" type="color" value="${esc(t.startColor || (SAMPLE_COLOR[t.parameter] || [])[0] || '#eef4fa')}"></div></div>
      <div class="field"><label for="e-colorTo">${T('testEditor.colourAfter')}</label><div class="input"><input id="e-colorTo" type="color" value="${esc(t.endColor || (SAMPLE_COLOR[t.parameter] || [])[1] || '#378add')}"></div></div>
      ${sourceInWords ? text('e-source', T('testEditor.sourceLink'), u.source, true, t.source) : text('e-source', T('testEditor.sourceLink'), t.source, true)}
      ${(() => {
        // Combined test: follow-up test selectable (own manufacturer first); the previous test is in its own field
        const others = S.testInstructions.filter(x => x.id !== t.id)
          .sort((a, b) => (b.manufacturer === t.manufacturer) - (a.manufacturer === t.manufacturer) || a.manufacturer.localeCompare(b.manufacturer) || testName(a).localeCompare(testName(b)));
        const before = isNew ? null : S.testInstructions.find(x => x.followUpTest === t.id);
        return `<div class="field wide"><label for="e-followup">${T('testEditor.followUpTest')}</label><select id="e-followup"><option value="">${T('testEditor.noneOption')}</option>
          ${others.map(x => `<option value="${esc(x.id)}" ${x.id === t.followUpTest ? 'selected' : ''}>${esc(x.manufacturer)} – ${esc(testName(x))}</option>`).join('')}</select>
          <div class="info">${T('testEditor.followUpHint')}${before ? ` ${T('testEditor.previousTest')}: <a href="#test-edit/${encodeURIComponent(before.id)}">${esc(testName(before))}</a> (${T('testEditor.changeThere')}).` : ''}</div></div>`;
      })()}
      ${text('e-eunit', T('testEditor.resultUnitInstructions'), t.inputUnit)}${field('e-efactor', T('testEditor.factorAppUnit'), t.inputFactor ?? null, '', { decimals: 3 })}</div>
      <p class="muted small">${T('testEditor.inputUnitHint')}</p>
      <div class="fields">${text('e-rtunit', T('testEditor.readingUnit'), t.readingTable?.unit || '')}
        <div class="field wide"><label for="e-rtrows">${T('testEditor.readingTable')}</label><div class="input"><textarea id="e-rtrows" rows="5">${esc((t.readingTable?.rows || []).map(([a, b]) => `${inputText(a, 6)}\t${inputText(b, 6)}`).join('\n'))}</textarea></div></div></div>
      <p class="muted small">${T('testEditor.readingTableHint')}</p>
      <p class="muted small">${T('testEditor.sampleColoursHint')}</p>
      <h2 style="margin:18px 0 10px">${T('testEditor.steps')}</h2><p class="muted small">${T('testEditor.variantsHint')}</p><div id="e-steps">${stepsHTML()}</div>
      ${translate ? `<p class="muted small" style="margin-top:14px">${T('testEditor.stepsGermanOnly')}</p>`
        : `<button type="button" class="button" id="e-plus" style="margin-top:14px">${T('testEditor.addStep')}</button>`}
      <div class="fields" style="margin-top:16px"><div class="field wide"><label for="e-uncertain">${T('testEditor.noteUncertainties')}</label><div class="input"><textarea id="e-uncertain" rows="2">${esc((translate ? u.uncertain : t.uncertain) || '')}</textarea></div>${original(t.uncertain)}</div>
        <div class="field wide"><label for="e-care">${T('common.cleaningShelfLife')}</label><div class="input"><textarea id="e-care" rows="2">${esc((translate ? u.care : t.care) || '')}</textarea></div>${original(t.care)}</div>
        <div class="field wide"><label for="e-safety">${T('testEditor.safetyNotes')}</label><div class="input"><textarea id="e-safety" rows="2">${esc((translate ? u.safety : t.safety) || '')}</textarea></div>${original(t.safety)}</div></div>
      <label class="switch"><input type="checkbox" id="e-verified" ${t.verified ? 'checked' : ''}> ${T('testEditor.checkedAgainstLeaflet')}</label>
      <div class="actions">${isNew ? '' : `<button type="button" class="button destructive left phone-icon" id="e-delete" ${iconLabel(T('common.delete'))}>${icon('trash')}<span class="text-long">${T('common.delete')}</span></button>`}
        ${t.templateChanged ? `<button type="button" class="button" id="e-reset" title="${T('testEditor.resetTemplateHint')}">${T('testEditor.resetTemplate')}</button>` : ''}
        <a class="button" href="${isNew ? '#tests' : '#test/' + encodeURIComponent(t.id)}">${T('common.cancel')}</a><button class="button primary" type="submit">${T('common.save')}</button></div></form>`;
  // Read steps from the form; in a translation the text goes into u.steps, the German one stays unchanged
  const readSteps = () => {
    t.steps = t.steps.map((s, i) => {
      const text = $('#e-s' + i).value.trim();
      if (translate) u.steps[i] = text;
      return { text: translate ? s.text : text, durationSeconds: (v => v != null && v > 0 ? Math.round(v) : undefined)(readValue('e-d' + i)), pictogram: $('#e-b' + i).value || undefined,
        short: $('#e-k' + i).value.trim() || undefined, reagent: $('#e-r' + i).value.trim() || undefined, sample: s.sample };
    });
  };
  const rerender = () => { $('#e-steps').innerHTML = stepsHTML(); };
  $('#e-plus')?.addEventListener('click', () => { readSteps(); t.steps.push({ text: '' }); rerender(); $('#e-s' + (t.steps.length - 1)).focus(); });
  $('#e-steps').addEventListener('click', ev => {
    const b = ev.target.closest('[data-a]'); if (!b || translate) return;
    readSteps(); const i = +b.dataset.i, s = t.steps;
    if (b.dataset.a === 'remove') { if (s.length > 1) s.splice(i, 1); }
    if (b.dataset.a === 'up' && i > 0) [s[i - 1], s[i]] = [s[i], s[i - 1]];
    if (b.dataset.a === 'down' && i < s.length - 1) [s[i + 1], s[i]] = [s[i], s[i + 1]];
    rerender();
  });
  /** Conversion table from the editor: one row per line, reading and result separated by tab, space or semicolon. */
  const readingTableInput = () => {
    const unit = $('#e-rtunit').value.trim();
    const rows = $('#e-rtrows').value.split('\n').map(l => l.trim()).filter(Boolean).map(l => {
      let p = l.split(/[\s;]+/); if (p.length === 1 && !DECIMAL_COMMA) p = l.split(',');
      return p.length === 2 ? p.map(x => read(x, true)) : null;
    }).filter(p => p && p.every(x => x != null));
    return unit && rows.length >= 2 ? { unit, rows } : null;
  };
  $('#t-form').addEventListener('submit', async ev => {
    ev.preventDefault(); readSteps();
    const payload = { ...t, manufacturer: $('#e-manufacturer').value.trim(), parameter: $('#e-value').value, source: sourceInWords ? t.source : $('#e-source').value.trim() || null,
      verified: $('#e-verified').checked, startColor: $('#e-colorFrom').value, endColor: $('#e-colorTo').value,
      inputUnit: $('#e-eunit').value.trim() || null, inputFactor: readValue('e-efactor'), followUpTest: $('#e-followup').value || null,
      readingTable: readingTableInput() };
    if (translate) {
      // Empty fields fall back to the German text; the number of steps stays the same (otherwise the server discards the translation)
      const translation = { name: $('#e-name').value.trim() || null, measuringRange: $('#e-range').value.trim() || null, source: sourceInWords ? $('#e-source').value.trim() || null : u.source ?? null,
        uncertain: $('#e-uncertain').value.trim() || null, safety: $('#e-safety').value.trim() || null, care: $('#e-care').value.trim() || null, steps: u.steps.map((x, i) => x || t.steps[i].text) };
      payload.translations = { ...(t.translations || {}), [LANGUAGE]: translation };
    } else {
      Object.assign(payload, { name: $('#e-name').value.trim(), measuringRange: $('#e-range').value.trim() || null,
        steps: t.steps.filter(s => s.text), uncertain: $('#e-uncertain').value.trim() || null, safety: $('#e-safety').value.trim() || null, care: $('#e-care').value.trim() || null });
    }
    try {
      const r = isNew ? await api('test-instructions', { method: 'POST', body: payload }) : await api(`test-instructions/${encodeURIComponent(t.id)}`, { method: 'PUT', body: payload });
      S.testInstructions = await api('test-instructions'); hint(T('testEditor.testSaved')); location.hash = '#test/' + encodeURIComponent(r.id);
    } catch (e) { hint(e.message); }
  });
  // „↺ Template“ (since 2026-12-04): an edited or checked catalog test becomes its template again
  $('#e-reset')?.addEventListener('click', async () => {
    if (!confirm(T('testEditor.resetConfirm', { name: testName(t) }))) return;
    try { await api(`test-instructions/${encodeURIComponent(t.id)}/reset`, { method: 'POST' }); S.testInstructions = await api('test-instructions'); hint(T('testEditor.templateRestored')); location.hash = '#test/' + encodeURIComponent(t.id); }
    catch (e) { hint(e.message); }
  });
  $('#e-delete')?.addEventListener('click', async () => {
    if (!confirm(T('testEditor.deleteConfirm', { name: testName(t) }))) return;
    try { await api(`test-instructions/${encodeURIComponent(t.id)}`, { method: 'DELETE' }); S.testInstructions = await api('test-instructions'); hint(T('common.deleted')); location.hash = '#tests'; }
    catch (e) { hint(e.message); }
  });
}

// ---------- ICP analyses ----------
/** Color class per lab (Fauna Marin green, Tropic Marin orange, ATI blue). */
const labClass = lab => /tropic/i.test(lab) ? 'lab-tm' : /fauna/i.test(lab) ? 'lab-fm' : /^ati\b/i.test(lab) ? 'lab-ati' : 'lab-x';
const icpEl = key => S.icpElements.find(e => e.key === key) || { key, name: key, unit: '', group: '' };
/** Digits by magnitude: 10.582 · 92,9 · 4,88 · 0,0584 */
const icpDecimals = v => v == null || v === 0 ? 0 : Math.abs(v) >= 100 ? 0 : Math.abs(v) >= 10 ? 1 : Math.abs(v) >= 1 ? 2 : Math.abs(v) >= 0.1 ? 3 : 4;
/** Position of an ICP value relative to its ideal range; "not detectable" counts as 0 (decision 2026-11-24: below the detection
 *  limit is rated like 0, the text stays „not detectable“), not measured has no position. */
function icpRangePosition(w) {
  const v = w.status === 'measured' ? w.value : w.status === 'notDetectable' ? 0 : null;
  if (v == null) return 'noRange';
  if (w.idealMin != null && v < w.idealMin) return 'low';
  if (w.idealMax != null && v > w.idealMax) return 'high';
  return w.idealMin != null || w.idealMax != null ? 'ok' : 'noRange';
}
/** ICP value just outside its ideal range (gold, `nearRange`); "not detectable" counts as 0 like in icpRangePosition. */
const icpNear = w => nearRange(w.status === 'measured' ? w.value : w.status === 'notDetectable' ? 0 : null, w.idealMin, w.idealMax);
const icpOffClass = w => ['low', 'high'].includes(icpRangePosition(w)) ? (icpNear(w) ? 'off near' : 'off') : '';
const icpValueText = w => w.status === 'measured' ? withUnit(w.value, icpDecimals(w.value), icpEl(w.element).unit)
  : w.status === 'notDetectable' ? T('icp.notDetectable') : T('icp.notMeasured');

function icpView(main, id) {
  if (id) return icpDetail(main, decodeURIComponent(id));
  const countValues = a => ({ n: a.values.filter(w => w.status === 'measured').length, outOfRange: a.values.filter(w => ['low', 'high'].includes(icpRangePosition(w))).length });
  const elements = S.icpElements.filter(e => S.icp.some(a => a.values.some(w => w.element === e.key && w.status === 'measured')));
  main.innerHTML = `<div class="head"><div><h1>${T('common.icpAnalyses')} ${helpLink('icp')}</h1><p class="subtitle">${T('icp.analysesSubtitle', { n: S.icp.length })}</p></div><a class="button icon-only" href="#measurements" ${iconLabel(`${T('common.measurements')} (${S.measurements.length})`)}>${icon('measurements')}</a></div>
    <form class="card" id="icp-import" autocomplete="off"><h2>${T('icp.importAnalysis')}</h2>
      <div class="fields icp-fields">
        <div class="field"><label for="icp-lab">${T('icp.lab')}</label><select id="icp-lab"><option value="lab.faunamarin.de">Fauna Marin</option><option value="lab.tropic-marin.com">Tropic Marin</option><option value="lab.atiaquaristik.com">ATI</option></select></div>
        <div class="field icp-link"><label for="icp-link">${T('icp.analysisIdOrLink')}</label><div class="input"><input id="icp-link" inputmode="url" autocapitalize="off" placeholder="2345678"></div></div>
        <div class="field"><label for="icp-sampled">${T('icp.samplingDate')}</label><div class="input"><input id="icp-sampled" type="date"></div><div class="info">${T('icp.onlyForTropicMarin')}</div></div>
        <div class="field wide"><div class="info">${T('icp.analysisIdHint')}</div></div>
        <div class="field wide"><div class="info">${T('icp.fileImportHint')}</div></div></div>
      <div class="actions icp-import-actions"><button type="button" class="button" id="icp-file">${T('icp.chooseCsv')}</button><button class="button primary" type="submit" id="icp-go">${T('icp.import')}</button></div><div id="icp-message"></div></form>
    <div class="measlist">${S.icp.map(a => { const z = countValues(a); return `<a class="measrow icp-row ${labClass(a.lab)}" href="#icp/${encodeURIComponent(a.id)}"><div class="date"><span class="date-text">${date(a.date)}<span class="icp-badge ${labClass(a.lab)}">${esc(a.lab)}</span></span> <span>${a.number ? T('common.analysisNumber', { number: esc(a.number) }) : ''}${a.sampleId ? ' · ' + T('icp.sampleNumber', { number: esc(a.sampleId) }) : ''}</span></div>
      <div class="chips"><span>${T('icp.valueCount', { n: z.n })}</span>${z.outOfRange ? `<span class="off target-off">${T('icp.outsideIdealCount', { n: z.outOfRange })}</span>` : ''}<span>${a.source === 'aquacalculator' ? T('icp.fromAquaCalculator') : a.source === 'import' ? T('icp.fromFile') : T('icp.shareLink')}</span></div></a>`; }).join('') || `<p class="muted" style="padding:12px">${T('icp.noAnalysesYet')}</p>`}</div>
    ${elements.length ? `<div class="card" style="margin-top:14px"><h2>${T('icp.historyByElement')}</h2>${valuePickerHtml(elements.map(e => ({ href: `#icp-history/${e.key}`, name: e.name })), T('icp.historyByElement'), T('icp.chooseElement') + ' …')}</div>` : ''}`;
  $('#icp-file').addEventListener('click', () => chooseImportFile($('#icp-message')));
  // ATI has no import by analysis ID, only by the share link the user creates in the ATI account
  $('#icp-lab').addEventListener('change', () => { $('#icp-link').placeholder = $('#icp-lab').value === 'lab.atiaquaristik.com' ? 'https://lab.atiaquaristik.com/share/…' : '2345678'; });
  $('#icp-import').addEventListener('submit', async ev => {
    ev.preventDefault();
    const input = $('#icp-link').value.trim(), button = $('#icp-go'), box = $('#icp-message');
    if (!input) { box.innerHTML = messages([{ level: 'warning', text: T('icp.enterAnalysisId') }]); return; }
    const body = /^\d+$/.test(input) ? { lab: $('#icp-lab').value, number: input } : { link: input };
    if ($('#icp-sampled').value) body.sampling = $('#icp-sampled').value;
    button.disabled = true; button.textContent = T('common.loading'); box.innerHTML = '';
    try {
      const r = await api('icp/import', { method: 'POST', body });
      await loadReadings();
      hint(r.replaced ? T('icp.analysisUpdated') : T('icp.analysisImported'));
      location.hash = '#icp/' + encodeURIComponent(r.analysis.id);
    } catch (e) { box.innerHTML = messages([{ level: 'danger', text: e.message }]); button.disabled = false; button.textContent = T('icp.import'); }
  });
}

function icpDetail(main, id) {
  const a = S.icp.find(x => x.id === id);
  if (!a) { main.innerHTML = `<h1>${T('icp.icpAnalysis')}</h1><p class="muted">${T('common.notFound')}</p>`; return; }
  const groups = [...new Set(S.icpElements.map(e => e.group))];
  // Where the ideal ranges come from: lab, target range from Settings → Test parameters, or both (settings marked *)
  // Setting icpRangeSource = target: your target ranges rate the values, the lab's (labMin/labMax) stand beside them for information
  const byTarget = S.settings.icpRangeSource === 'target', hasLab = a.values.some(w => w.labMin != null || w.labMax != null);
  const fromLab = a.values.some(w => w.idealSource === 'lab'), fromApp = a.values.some(w => w.idealSource === 'app'), mixed = fromLab && fromApp;
  const rangeSource = byTarget ? `<p class="muted range-source">${hasLab ? T('icp.ratedByTarget', { lab: esc(a.lab) }) : T('icp.idealFromApp')}</p>`
    : fromLab || fromApp ? `<p class="muted range-source">${fromApp ? (mixed ? T('icp.idealMixed', { lab: esc(a.lab) }) : T('icp.idealFromApp')) : T('icp.idealFromLab', { lab: esc(a.lab) })}</p>` : '';
  // The numbers stay together; on a phone only the unit may wrap
  const rangeText = (min, max, unit) => min != null || max != null ? `<span class="nowrap">${fmt(min, icpDecimals(min))}–${fmt(max, icpDecimals(max))}</span>${unit ? ' ' + esc(unit) : ''}` : '';
  const byElement = Object.fromEntries(a.values.map(w => [w.element, w]));
  // * marks a range from the settings among the lab's ranges, in a column of its own so the units stay aligned (like the Mac app)
  const labColumn = byTarget && hasLab, markColumn = !byTarget && mixed;
  // Comparison with the own measurement linked to the analysis (since 2026-12-08): home test and its deviation from the lab,
  // in the element's unit; only for values that are the same quantity (not phosphate ↔ total phosphate, not silicate ↔ silicon)
  const home = a.measurementId != null ? S.measurements.find(m => m.id === a.measurementId) : null;
  const homeOf = {};
  if (home) for (const id of [...FORM_VALUES.filter(id => ICP_FIXED[id]), ...S.additionalCatalog.map(z => z.key)]) {
    const el = icpElementOf(id), v = valueFor(home, id);
    if (!el || id === 'phosphate' || id === 'sio4' || v == null) continue;
    homeOf[el] = v * (icpEl(el).unit === 'µg/l' && valueInfo(id)?.unit !== 'µg/l' ? 1000 : 1);
  }
  const homeColumns = Object.keys(homeOf).length > 0;
  // One column (the table had no room for two): home test, below it the deviation from the lab
  // On the phone the column has no room: the same text stands under the element's name (CSS .home-inline)
  const homeText = (w, e) => {
    const h = homeOf[w.element];
    if (h == null) return null;
    const d = w.status === 'measured' && w.value != null ? h - w.value : null, dec = icpDecimals(Math.abs(w.value ?? h));
    const pct = d != null && w.value ? ` (${d > 0 ? '+' : ''}${fmt(d / w.value * 100, 1)} %)` : '';
    return { home: withUnit(h, dec, e.unit), deviation: d != null ? `<span class="deviation" title="${T('icp.deviation')}">${d > 0 ? '+' : ''}${fmt(d, dec)}${pct}</span>` : '' };
  };
  const homeCells = (w, e) => { const x = homeText(w, e); return `<td class="num home">${x ? x.home + x.deviation : ''}</td>`; };
  const homeInline = (w, e) => { const x = homeText(w, e); return x ? `<span class="home-inline">${T('icp.homeTest')} ${x.home}${x.deviation}</span>` : ''; };
  const row = e => { const w = byElement[e.key]; if (!w) return '';
    const rangePosition = icpRangePosition(w), ideal = rangeText(w.idealMin, w.idealMax, e.unit);
    return `<tr class="${w.status !== 'measured' ? 'muted' : ''}"><td><a href="#icp-history/${e.key}">${esc(e.name)}</a>${homeColumns ? homeInline(w, e) : ''}</td><td class="num ${icpOffClass(w)}">${icpValueText(w)}</td>${homeColumns ? homeCells(w, e) : ''}
      <td class="num muted">${ideal}</td>${labColumn ? `<td class="num muted">${rangeText(w.labMin, w.labMax, e.unit)}</td>` : ''}${markColumn ? `<td class="src-mark">${w.idealSource === 'app' ? `<span title="${T('icp.rangeSourceApp')}">*</span>` : ''}</td>` : ''}<td>${rangePosition === 'noRange' ? '' : `<span class="dot status-${rangePosition}${icpNear(w) ? ' near' : ''}" title="${{ ok: T('icp.withinIdealRange'), low: T('icp.belowIdealRange'), high: T('icp.aboveIdealRange') }[rangePosition]}"></span>`}</td></tr>`; };
  const outOfRange = a.values.filter(w => ['low', 'high'].includes(icpRangePosition(w)));
  main.innerHTML = `<div class="head"><div><h1>ICP ${date(a.date)} <span class="icp-badge large ${labClass(a.lab)}">${esc(a.lab)}</span> ${helpLink('icp')}</h1><p class="subtitle">${esc(a.lab)}${a.number ? ' · ' + T('common.analysisNumber', { number: esc(a.number) }) : ''}${a.sampleId ? ' · ' + T('icp.sampleNumber', { number: esc(a.sampleId) }) : ''} · ${T('icp.sampledOn', { date: date(a.date) })}${a.analysisDate ? ', ' + T('icp.analysedOn', { date: date(a.analysisDate) }) : ''} · ${a.source === 'aquacalculator' ? T('icp.importedFromAquaCalculator') : a.source === 'import' ? T('icp.importedFromFile') : T('icp.importedViaLink')}</p>${rangeSource}</div>
      <a class="button" href="#icp">${T('icp.allAnalyses')}</a></div>
    ${outOfRange.length ? messages([{ level: 'warning', text: T('icp.outsideIdealRange') + ' ' + outOfRange.map(w => `${icpEl(w.element).name} ${icpValueText(w)}`).join(', ') }]) : ''}
    ${groups.map(g => { const rows = S.icpElements.filter(e => e.group === g).map(row).join(''); return rows ? `<div class="card"><h2>${esc(g)}</h2><table class="targets icp${homeColumns ? ' with-home' : ''}"><colgroup><col><col class="c-value">${homeColumns ? '<col class="c-home">' : ''}<col class="c-range">${labColumn ? '<col class="c-range">' : ''}${markColumn ? '<col class="c-mark">' : ''}<col class="c-dot"></colgroup><thead><tr><th>${T('icp.element')}</th><th class="num">${T('common.value')}</th>${homeColumns ? `<th class="num home">${T('icp.homeTest')}</th>` : ''}<th class="num">${T(byTarget ? 'icp.target' : 'icp.ideal')}</th>${labColumn ? `<th class="num">${T('icp.lab')}</th>` : ''}${markColumn ? '<th></th>' : ''}<th></th></tr></thead><tbody>${rows}</tbody></table></div>` : ''; }).join('')}
    ${icpLinkCard(a)}
    <div class="actions">${a.measurementId ? `<a class="button left" href="#measurement/${a.measurementId}">${T('icp.linkedMeasurement')}</a>` : ''}${webUrl(a.link) ? `<a class="button" href="${esc(webUrl(a.link))}" target="_blank" rel="noopener">${T('icp.reportAtLab')}</a>` : ''}<button type="button" class="button destructive" id="icp-remove">${T('common.delete')}</button></div>`;
  $('#icp-measurement')?.addEventListener('change', async ev => {
    const v = ev.target.value, box = $('#icp-link-status');
    ev.target.disabled = true;
    try {
      await api(`icp/${encodeURIComponent(a.id)}/measurement`, { method: 'PUT', body: { measurementId: v ? Number(v) : null } });
      await loadReadings(); hint(T('common.saved')); icpDetail(main, id);
    } catch (e) { box.innerHTML = messages([{ level: 'danger', text: e.message }]); ev.target.disabled = false; }
  });
  $('#icp-remove').addEventListener('click', async () => {
    if (!confirm(T('icp.deleteConfirm', { date: date(a.date) }))) return;
    try { await api(`icp/${encodeURIComponent(a.id)}`, { method: 'DELETE' }); await loadReadings(); hint(T('common.deleted')); location.hash = '#icp'; } catch (e) { hint(e.message); }
  });
}

/** Days around the sampling date in which own measurements are offered for linking. */
const ICP_LINK_DAYS = 7;
/** Card „Measurement of the same sample“ in the analysis (since 2026-12-08): link an own measurement by hand, nearest to the
 *  sampling date first, to compare its home tests with the lab (columns in the analysis); the measurement is not changed. */
function icpLinkCard(a) {
  const linked = a.measurementId != null ? S.measurements.find(m => m.id === a.measurementId) : null;
  const own = S.measurements.filter(m => m.source !== 'icp' && Math.abs(m.time - a.date) <= ICP_LINK_DAYS * DAY
    && (FORM_VALUES.some(id => m[id] != null) || Object.keys(m.additional || {}).length > 0))
    .sort((x, y) => Math.abs(x.time - a.date) - Math.abs(y.time - a.date));
  if (linked && !own.includes(linked)) own.unshift(linked);
  const label = m => `${date(m.time)} ${new Date(m.time * 1000).toLocaleTimeString(NUMBER_LOCALE, { hour: HOUR, minute: '2-digit' })}`
    + (['calcium', 'magnesium', 'kh'].filter(id => m[id] != null).map(id => ` · ${S.parameters[id]?.short || S.parameters[id]?.name} ${fmt(m[id], S.parameters[id]?.decimals)}`).join(''));
  return `<div class="card"><h2><label for="icp-measurement">${T('icp.sameSampleMeasurement')}</label></h2>
    <p class="muted small">${T('icp.linkHint', { days: ICP_LINK_DAYS })}</p>
    ${own.length ? `<select id="icp-measurement"><option value="">${T('icp.notLinked')}</option>${own.map(m => `<option value="${m.id}"${m === linked ? ' selected' : ''}>${esc(label(m))}</option>`).join('')}</select>`
      : `<p class="muted">${T('icp.noOwnMeasurementNearby', { days: ICP_LINK_DAYS })}</p>`}
    <div id="icp-link-status"></div></div>`;
}

function icpHistory(main, key) {
  const e = icpEl(key);
  const p = S.icp.map(a => ({ a, w: a.values.find(w => w.element === key) })).filter(x => x.w?.status === 'measured')
    // icp: analysis → diamond in lab color as in the Mac app; connected only with “ICP graph”
    .map(x => ({ t: x.a.date, v: x.w.value, a: x.a, w: x.w, icp: x.a, r: { min: x.w.idealMin ?? null, max: x.w.idealMax ?? null } })).sort((x, y) => x.t - y.t);
  const latest = [...p].reverse().find(x => x.w.idealMin != null || x.w.idealMax != null)?.w;
  const info = { id: 'icp-' + key, name: e.name, unit: e.unit, decimals: icpDecimals(p.at(-1)?.v), min: latest?.idealMin ?? null, max: latest?.idealMax ?? null };
  const others = S.icpElements.filter(x => S.icp.some(a => a.values.some(w => w.element === x.key && w.status === 'measured')));
  main.innerHTML = `<div class="head"><div><h1>${esc(e.name)} ${helpLink('icp')}</h1><p class="subtitle">${T('icp.icpHistory')} · ${T('icp.valueCount', { n: p.length })}${latest ? ' · ' + T('icp.idealRangeLatest', { from: fmt(latest.idealMin, icpDecimals(latest.idealMin)), to: fmt(latest.idealMax, icpDecimals(latest.idealMax)), unit: esc(e.unit), source: T(latest.idealSource === 'app' ? 'icp.rangeSourceApp' : 'icp.rangeSourceLab') }) : ''}</p></div><a class="button" href="#icp">${T('icp.allAnalyses')}</a></div>
    ${valuePickerHtml(others.map(x => ({ href: `#icp-history/${x.key}`, name: x.name, current: x.key === key })), T('icp.chooseElement'))}
    <div class="card"><div class="history-options"><div class="chips">${chipToggle('icp-trend', 'trend', T('common.trendLine'), T('history.trendShort'), { checked: !!loadLocal('icpTrend') })}${chipToggle('icp-line', 'graph', T('history.icpGraph'), T('history.icpGraphShort'), { checked: !!loadLocal('icpLine') })}</div></div><div class="chart" id="chart"></div></div>
    <div class="card"><h2>${T('icp.values')}</h2>${p.length ? `<dl class="list">${[...p].reverse().map(x => `<dt><a href="#icp/${encodeURIComponent(x.a.id)}">${date(x.t)}</a> <span class="icp-badge ${labClass(x.a.lab)}">${esc(x.a.lab)}</span></dt><dd class="${icpOffClass(x.w)}">${icpValueText(x.w)}</dd>`).join('')}</dl>` : `<p class="muted">${T('icp.noMeasuredValues')}</p>`}</div>`;
  // Line and trend remembered per device (localStorage reefvista.icpLine / reefvista.icpTrend), default off
  const render = () => chart($('#chart'), p, info, null, { icpLine: $('#icp-line').checked, trend: $('#icp-trend').checked });
  for (const [id, k] of [['icp-line', 'icpLine'], ['icp-trend', 'icpTrend']]) $('#' + id).addEventListener('change', ev => { save(k, ev.target.checked); render(); });
  render();
  fitChips();
}

// Tabs and loading note from index.html in the chosen language
const TABS = { help: T('help.title'), overview: T('app.tabOverview'), history: T('app.tabHistory'), measurements: T('common.measurements'), icp: T('common.icpAnalyses'), dosing: T('app.tabDosing'), tests: T('app.tabTests'), salt: T('common.salt'), settings: T('common.settings') };
$$('.tabs a[data-tab]').forEach(a => { const s = $('span', a); if (s && TABS[a.dataset.tab]) s.textContent = TABS[a.dataset.tab]; });
// short labels in the phone's bottom bar, where „Einstellungen“/„Impostazioni“/„Measurements“ were cut (since 2026-12-03)
for (const [tab, id] of [['settings', 'app.tabSettingsShort'], ['measurements', 'app.tabMeasurementsShort']]) {
  const s = $(`.tabs a[data-tab="${tab}"] .tab-short`); if (s) s.textContent = T(id);
}
$('.tabs')?.setAttribute('aria-label', T('app.sections'));
applyNav(); navDragging();
// Expand and collapse long notes (“more”/“less”, testHints)
document.addEventListener('click', ev => {
  const b = ev.target.closest('[data-more]'); if (!b) return;
  const h = b.closest('.notice-more'), expanded = b.getAttribute('aria-expanded') !== 'true';
  $('.h-short', h).hidden = expanded; $('.h-long', h).hidden = !expanded;
  b.setAttribute('aria-expanded', String(expanded)); b.textContent = expanded ? T('app.less') : T('common.more');
});
// Sidebar (from 900 px width) expand/collapse; state per device in localStorage reefvista.sidebar
function setSidebar(collapsed) {
  document.body.classList.toggle('side-closed', collapsed);
  const k = $('#side-button'); if (!k) return;
  k.setAttribute('aria-expanded', String(!collapsed));
  k.title = collapsed ? T('app.expandSidebar') : T('app.collapseSidebar');
  k.setAttribute('aria-label', k.title);
  $$('.tabs a[data-tab]').forEach(a => { if (collapsed) a.title = $('span', a)?.textContent || ''; else a.removeAttribute('title'); });
}
setSidebar(loadLocal('sidebar') === 'collapsed');
$('#side-button')?.addEventListener('click', () => { const collapsed = !document.body.classList.contains('side-closed'); setSidebar(collapsed); save('sidebar', collapsed ? 'collapsed' : 'expanded'); });
$$('#content .loading').forEach(p => p.textContent = T('common.loading'));
show();
