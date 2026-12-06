---
name: add-catalog-entry
description: Add or correct a salt, a dosing system (calcium, KH, magnesium) or an additive (nitrate, phosphate, trace elements, carbon source, adsorber) in the server's catalogs from manufacturer statements. Use for any change to Server/Data/salts.json, dosing-profiles.json or additives.json.
---

# Add a catalog entry

Every catalog value needs a **source**: a manufacturer statement (label, manufacturer website, manual or data sheet) with source link
and date. Where the manufacturer states nothing (e.g. the weight of a level scoop), a value **measured by three different users** may
take its place: the measurements in one GitHub issue, which becomes the source; the statement says “measured by users” and the field
goes into `userMeasured` (per solution in dosing systems), so the apps mark it. A measurement of the maintainer needs no three users:
the statement says “measured by the maintainer (YYYY-MM-DD)” instead of linking an issue, and it is marked the same way. Catalog changes come through a pull request the
maintainer approves; the maintainer may decide otherwise. A retailer
copy is allowed but marked. Never take values from another app's database, export or screen – not even when you own the app; the
test `CatalogOriginTests` fails on names or keys of other apps and on entries without a source (web link, or `Etikett …` for the
printed label) and date. Products that are no longer sold are not added. Values you
derive yourself are marked as derived, with the derivation.

The catalogs are large: search for the `id`, never read a whole file. Use an existing entry of the same kind as the pattern.

- **Salt** (`Server/Data/salts.json`): a `manufacturer` data set with calcium, magnesium, KH, grams per liter and the reference
  salinity the values refer to, plus `source` and date. Italian and English go into `translations`.
- **Dosing system** (`Server/Data/dosing-profiles.json`) and **additive** (`Server/Data/additives.json`): the maintainer generates
  these files from research notes that are not in the repository. Open an issue (or a pull request that changes the JSON) with the
  product, every value with its manufacturer statement and source link, and what you derived and how; the maintainer carries it into
  the catalog. Say in the pull request that the JSON was edited by hand.

Every new German text needs Italian and English (`translations` of the entry, or `{de, it, en}` texts).

Finish with `cd Server && swift test` (catalog tests: manufacturer statements only, translations, units), check the entry in the dosing
or salt calculator of a test server with invented data, then follow the `before-pr` skill (Calculation-Check: name every new value and
its source).
