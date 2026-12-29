---
name: add-test-instruction
description: Add or change a water test instruction (step-by-step guide of a test kit) in Server/Data/test-instructions.json. Use when someone wants to add a test kit, fix a test's steps, reagents, colors or unit conversion.
---

# Add a water test instruction

Test instructions live in `Server/Data/test-instructions.json` (~460 KB: search for the `id`, never read the whole file). Every
server adds new ones at start; instructions a user edited or marked as checked are never overwritten.

1. **Source:** the manufacturer's leaflet (PDF on the manufacturer's site or the printed leaflet). Put its link in `source`, or
   `Beipackzettel …` with the leaflet's title when there is no link (`CatalogOriginTests` fails without a source). Never take an
   instruction from another app.
2. **Own words:** write every step yourself – never copy or closely translate the leaflet. One action per step (add a reagent, swirl,
   wait, read). German in `steps[].text`; a wait gets `durationSeconds`.
3. **Fields:** `id` (`<maker>-<parameter>`, lower case), `manufacturer`, `name`, `parameter` (app ID such as `kh`, `calcium`,
   `nitrate`, `phosphate`, `potassium`, `no2`, `sio4` – compare with existing entries), `measuringRange` (long ranges split into lines at
   `;`), `uncertain` (what you could not check), optional `startColor`/`endColor`, `followUpTest` (combined tests with one sample).
4. **Units:** the result is stored in the app's unit. Leaflet unit differs → `inputUnit` and `inputFactor` (ppm → mg/l × 1.023,
   mg/l → µg/l × 1000) or a `readingTable` `{unit, rows: [[reading, result], …]}` (at least 2, at most 500 rows).
5. **Safety and care:** hazard statements of the reagents into `safety`, rinsing, cuvette care and shelf life into `care`. No
   cleaning steps in the procedure.
6. **Translations:** `translations.it` and `translations.en` with `name`, `measuringRange`, `uncertain`, `safety`, `care`, `source`
   (only when it is a leaflet in words, not a link) and `steps` (same count and order as the German steps; machine translation is fine). Italian addresses the user with “tu”.
7. **Check it:** start a test server with invented data
   (`cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/test.sqlite --web Public --templates Data/test-instructions.json`)
   and open `http://127.0.0.1:8586/#test/<id>` in German, Italian and English. Pictogram, key detail above it and reagent label
   below it are derived from the German text; if one is wrong, rephrase the step or set `pictogram`, `short` (≤ 14 characters) or
   `reagent` (`-` = none) on the step. `sample` sets the sample color after a step (`start`, `end`, `colorless`, `same`, `#rrggbb`).
8. Run `cd Server && swift test`, then follow the `before-pr` skill.
