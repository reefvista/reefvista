# ReefVista – instructions for AI agents and contributors

ReefVista is a tool for marine reef aquariums: record water values, see their history against target ranges, calculate calcium,
magnesium and KH dosing, mix salt water, run water tests step by step and import ICP lab analyses. One server holds the data; a web
app (any browser, iPhone/iPad/Android via “Add to Home Screen”), a native Mac app and a Linux desktop window are clients.
User interface in **German, Italian and English**. License GPL-3.0-or-later.

Read this file first, then `README.md`, `CONTRIBUTING.md` (the way from an issue to a merged pull request) and `docs/installation.md`. Personal notes of a maintainer may live in an ignored
`CLAUDE.local.md`; they are not needed to work on the code.

## File map (go here first)

| Path | Content |
|---|---|
| `ReefCore/` | Swift package with **all calculation logic** (no UI, no server): chemistry, density ↔ salinity (EOS-80), dosing, salt, tank volume, products, additives, mixing recipes, number formatting, texts. Tests in `ReefCore/Tests` |
| `ReefCore/Sources/ReefCore/Dosing.swift` | dosing calculator (correction, daily dose from consumption, limits, rounding to dose steps) |
| `…/DosingAgent.swift`, `Products.swift`, `DosingProducts.swift`, `AgentSelection.swift`, `DosingProfile.swift` | built-in agents, products → forms → components, catalog dosing systems |
| `…/Additive.swift` | additives catalog model and `AdditiveCalculator` (correction, guideline dose, tables with conditions) |
| `…/Salt.swift`, `Density.swift`, `Chemistry.swift`, `TankVolume.swift`, `MixRecipe.swift`, `ReadingTable.swift` | salt calculator, density, stoichiometry, tank volume, “mix a solution”, test reading tables |
| `…/Texts.swift`, `Language.swift`, `NumberFormat.swift`, `Version.swift` | translations of ReefCore texts, language, locale number format, app version |
| `Server/` | Swift package `reefserver` (Hummingbird 2, SQLite): JSON API, MCP server, imports and exports |
| `Server/Sources/ReefServerLib/API.swift` | routes; `Store.swift` database and schema migrations (one transaction, copy before migrating); `SQLite.swift` thin SQLite wrapper with online backup; `Backup.swift` backups (`reefserver backup`, daily `--backup-dir`); `Gzip.swift` gzip of answers and web files |
| `Server/Sources/reefserver/main.swift` | command line; every option also as environment variable `REEFVISTA_<NAME>` |
| `…/Authentication.swift` | login, sessions, login throttle, proxy and host checks (`AuthMiddleware`) |
| `…/MCP.swift` | read-only MCP endpoint `/mcp` |
| `…/Exchange.swift`, `ExchangeFormats.swift`, `XMLReader.swift` | export/import of measurements and ICP analyses (CSV, XLSX, XML, JSON), own XML reader |
| `…/ICP.swift`, `ICPIdealRanges.swift` | ICP lab analyses (import by share link or file), ideal ranges |
| `…/Import.swift`, `AquaCalculator.swift` | optional import from a copy of an AquaCalculator database (read only) |
| `…/CalDAV.swift`, `CalendarSync.swift`, `CalDAVAPI.swift`, `CalendarFile.swift` | calendar: CalDAV client, entries written into the user's calendar (password sealed with the key file `caldav.key` next to the database), iCalendar file |
| `…/TestInstruction.swift`, `AdditionalParameters.swift`, `Setup.swift`, `DosingLog.swift`, `SaltLog.swift` | water test instructions, further test values, first-time setup, notes |
| `…/Texts.swift`, `Translation.swift` | server texts and translated names (`Names`) |
| `…/LegacyNames.swift` | the only place with old German names (migration of old databases) – do not add new code there |
| `Server/Public/` | web app without a build step: `index.html`, `app.js`, `app.css`, `i18n.js` (dictionary `TEXTS`), own SVG charts, no CDNs |
| `Server/Data/` | catalogs shipped with the server: test instructions, salts, dosing profiles, additives (each value with a manufacturer source, or confirmed by three users and marked) |
| `ReefVista/` | Mac app (SwiftUI, Swift Charts, macOS 26): a client of the JSON API; `DataStore.swift` state, `LocalCalculator.swift` offline calculators with ReefCore, `Translation.swift` dictionary |
| `Dockerfile`, `compose.yaml`, `docker/` | container image (build on `swift:<version>-jammy`, run on `ubuntu:24.04` as user 1000, data in `/data`), compose file, variant with Caddy for HTTPS |
| `UsageStats/` | receiver of the voluntary anonymous usage statistics (Scaleway Serverless Function behind `stats.reefvista.com`, Node without packages, `npm test`); the server side is `UsageStats.swift` |
| `homeassistant/` | Home Assistant add-on (`repository.yaml`, `reefvista/config.yaml`, docs, translations), published to the repository `reefvista/home-assistant-addon` with `homeassistant/publish.sh`; image from the `Dockerfile` target `addon`, trusted ingress proxy `--ingress-proxy` in `AuthMiddleware` |
| `macOS/` | `package-app.sh`: the Mac app as a release ZIP (neutral settings, Universal, signed ad hoc); `package-server.sh` + `install-server.sh`: the server as an archive with a LaunchAgent (no Xcode needed) |
| `Linux/` | Linux desktop window around the web app (`client/reefvista.py`, GTK 4, WebKitGTK) and scripts for the server (`install-server.sh`, `package-server.sh`) |
| `Ops/` | deployment of the maintainer's server (macOS LaunchAgents, backup, optional Apache); personal values in ignored `Ops/local.env` |
| `Config/` | build settings of the Mac app; personal values in ignored `Config/Local.xcconfig` (template `*.example`) |
| `docs/` | installation guide (en/de/it) and screenshots |
| `.claude/` | shared Claude Code settings (`settings.json`: databases and build output are not read) and skills for contributors: `add-test-instruction`, `add-catalog-entry`, `add-text`, `before-pr` |
| `DESIGN.md` | design system: colors and their meaning, components, widths, do and don't – read it before changing a view |

## Commands

```bash
cd ReefCore && swift test                       # calculation logic
cd Server && swift test                         # server, API, import/export, security
cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/test.sqlite --web Public --data Data   # try it locally
xcodebuild -project ReefVista.xcodeproj -scheme ReefVista -derivedDataPath build/DerivedData.noindex build  # Mac app
Linux/package-server.sh                         # Linux server archive (run on Linux)
macOS/package-app.sh                            # Mac app ZIP for a release (dist/)
macOS/package-server.sh                         # macOS server archive for a release (dist/)
```

On Linux build with `LANGUAGE=en LC_ALL=C.UTF-8` (SwiftPM cannot read translated `ld` output) and the packages `libsqlite3-dev`,
`zlib1g-dev`. Release archives are built on the oldest supported distribution (Ubuntu 22.04, e.g. `swift:<version>-jammy`).

## Don't read into context

Large files: find the place with `grep -n` and read with an offset and limit, never the whole file.
- `Server/Public/app.js` (~3,600 lines; views are functions like `dosingView`, `saltView`, `settingsView`), `ReefVista/SettingsView.swift`
  (~1,400 lines).
- Dictionaries: `Server/Public/i18n.js` and `ReefVista/Translation.swift` (~900 lines each), `ReefCore/Sources/ReefCore/Texts.swift`,
  `Server/Sources/ReefServerLib/Texts.swift` – search for the ID.
- Catalogs in `Server/Data/` (`test-instructions.json` ~460 KB, `dosing-profiles.json`, `additives.json`, `salts.json`) – search for the ID.
- Test fixtures (`Server/Tests/ReefServerTests/Fixtures`), screenshots in `docs/images`, build output (`.build/`, `build/`, `dist/`).

## Small, focused changes

- **Smallest viable diff:** about 500 changed lines at most and one concern per change or pull request; split larger work into steps.
- **Reuse first:** look for an existing function in ReefCore (calculations) or the server before writing a helper. **No new dependencies**
  (the server uses Hummingbird and the system SQLite only; the web app no libraries at all) unless discussed first.
- **No speculative scaffolding:** touch only what the task needs – no unrequested settings, protocols with a single implementation or
  fallback branches “just in case”.
- **Test behavior, not implementation:** every fix or feature comes with focused tests of what the user sees (results, messages, limits).
- **Database:** a schema change is a new step with a higher schema version at the end of the migrations in `Store.swift`; never change an
  existing step (old databases and backups must still open).

## Rules

**Data and privacy**
- Never commit personal values (addresses, host names, team or bundle IDs, measurements, names). The code holds only neutral
  defaults; local values live in ignored files (`Config/Local.xcconfig`, `Ops/local.env`). Tests use **invented values only**.
- No AquaCalculator data in the repository or in a new installation: AquaCalculator keys (`acalc-…`) may only appear when a user imports
  their own database. Catalogs contain no names or keys of another app (`CatalogOriginTests`; extend its `foreignMarkers` list when
  another program comes up). The AquaCalculator database is only ever read, from a copy.
- **What a catalog value may be** (rule of 2026-12-06): every value needs a **source** – a manufacturer statement (label, website,
  leaflet, data sheet) with its date – **or the confirmation of three different users** who measured it where the manufacturer states
  nothing (e.g. the weight of a level scoop; the measurements in one GitHub issue, which is linked as the source). Values derived from
  manufacturer statements are marked “derived” with the derivation. Catalog changes come only through a pull request the maintainer
  approves, and the maintainer may decide otherwise in either direction. Values that came in through users, without a manufacturer
  source, are **marked**: the entry lists them in `userMeasured` (dosing systems: per solution, e.g. `["powderGramsPerUnit"]`), and the
  apps show them as measured by users (`DosingComponentInfo.scoopGramsByUsers`, text `dosing.scoopWeightDefaultUsers`). A measurement of
  the maintainer (repository owner) needs no further confirmation: its statement says “measured by the maintainer (YYYY-MM-DD)”, and it is
  marked the same way.
- No analytics or tracking SDKs, no calls to third-party services except where the user asks for it (e.g. ICP lab links) or switches it
  on (the voluntary update check, off by default, asks only GitHub's release list and sends no data). The one exception that sends
  data: the **voluntary anonymous usage statistics** (`UsageStats.swift`), off by default, switched on only by the user (setting, setup
  question or a one-time question), sent about weekly to the project's own receiver. A report holds only a random ID (new each time it is
  switched on), version, kind of installation, app language, processor and yes/no per area in use – never values, names, notes or
  addresses – and the apps show it before it is sent. Adding a field to it needs the maintainer's decision.

**Security** (lessons of the code review)
- SQL only with bound parameters (`SQLite.swift`), never string-built statements.
- Every route under `/api` and `/mcp` goes through `AuthMiddleware`: a session everywhere, also in the home network (MCP also with a read
  key; only the Home Assistant ingress and the free endpoints login/me/health/version/setup are exempt), host check on the Host of the connection (also through a proxy), writing
  requests with a foreign `Origin` → 403. Keep new routes there and do not add exceptions without a test in `SecurityTests`; tests of
  other features use `access: .noLogin`. The first-time setup works only from a private network (`fromPrivateNetwork`).
- Treat imported or stored text as untrusted: links only `http(s)`, colors only hex, escape everything that reaches HTML.
- Read files with limits (size, cells, columns, tanks: `ExchangeLimit`; finite numbers only); open foreign SQLite files with
  `limitUntrusted()`; never resolve external references in XML (`XMLReader`); CSV exports guard against formulas.
- Passwords only as PBKDF2 hashes, compared outside the `Store` actor; never log secrets or tokens.
- **Security surface – a pull request that touches it is never merged unchecked:** name it in the description; the maintainer has it
  reviewed before merging (a security review with Claude Code counts) and decides. Files: `Authentication.swift`, `MCP.swift`,
  `Setup.swift`, `ICP.swift`, `CalDAV.swift`, `CalendarSync.swift`, `CalDAVAPI.swift` (network access; the CalDAV password), `Exchange.swift`, `ExchangeFormats.swift`, `XMLReader.swift`, `Import.swift` (reading
  files), `Backup.swift` (downloads), `Package.swift`/`Package.resolved` (dependencies), `.github/workflows/`, `Ops/` and the `Linux/`
  and `macOS/` scripts.
- **Proportionate:** ReefVista stores the water values of a hobby tank, no payment or identity data. Protections stay simple and fit
  that; add stronger ones only for a concrete threat.

**Calculations**
- All formulas live in **ReefCore**, as pure functions with unit tests (Swift Testing). Server and Mac app call ReefCore; the web app only
  displays results from the API.
- Every calculation constant names its **source** in a comment (manufacturer statement, label, data sheet, paper). Values derived from
  others are marked “derived” with the derivation.
- **Manufacturer safety limits are never exceeded:** amounts above a daily limit are spread over several days, with a warning.
- Dose amounts respect the dose step (whole scoops/drops/capsules, ml in the configured step, never above a limit after rounding).

**Texts and languages**
- **Every change is complete in German, Italian and English.** Nothing user-visible ships in one or two languages only: texts of the apps
  and the server, catalog data in `Server/Data/` (fields like `translations`, or `{de, it, en}` texts), the Linux client and the
  documentation (`README*.md`, `docs/*`, Home Assistant add-on). Machine translation is fine; a reviewer checks it. A catalog entry without
  its translations is a bug, and catalog tests check them.
- Every user-visible text goes through the translation function with a short ID `area.name` and **German, Italian and English**:
  `T(id, values)` in ReefCore/server/web (`ReefCore/Texts.swift`, `Server/Sources/ReefServerLib/Texts.swift`, `Server/Public/i18n.js`),
  `tr(id, values)` in the Mac app (`ReefVista/Translation.swift`). Placeholders `{name}` use English names. Missing language → English.
- Numbers, numeric dates and times in the **region format of the device** (Mac: System Settings, `NumberFormat.standardLocale`; web: the
  browser's locale, `NUMBER_LOCALE`; the server gets it as header `X-Locale`), words such as month names in the app language; numbers always
  with their unit. Input fields never show thousands separators.
- Address the user informally in German and Italian (du/tu).

**Code style**
- Code, comments, file and identifier names, JSON fields, database tables and columns, API paths, CSS classes and storage keys in English.
- Commit messages, pull request titles and descriptions, issues and release notes in English (imperative subject line, e.g. “Add salt note for water changes”).
- **Names users type have a length limit** (`TextLimit` in ReefCore, above the longest catalog name): web `maxlength` from `MAXLEN` in
  `app.js`, Mac `TextField(…, text: $x.limited(TextLimit.…))`, and the server cuts longer names (imports, other clients). New name fields get one too.
- **Icon-only buttons always have a tooltip:** Mac `.help(…)`, web `title` and `aria-label` (`iconLabel(text)`).
- Settings are saved as **changes only** against the state the page started from (web `putSettings(body, base)`, Mac
  `ReefAPI.saveSettings(_:base:)`), never as a whole object that could overwrite another device's changes.
- Mac app: fonts with `.scaledFont(…)`, fixed sizes with `.scaledFrame(…)` (own font scale); toolbar items as `ToolbarElement`.
- Web app: no build step, no external libraries or CDNs; links only `http(s)` (`webUrl`), colors only hex (`hexColor`), escape with `esc`.
- Keep features in step between web app and Mac app; the Linux client shows the web app.
- Views follow [`DESIGN.md`](DESIGN.md) (e.g. bordeaux only for values outside their range, select boxes instead of scrolling rows on the phone).

**Versions**
- One version for server, web app, Mac app, Linux client and Home Assistant add-on: `ReefCore/Sources/ReefCore/Version.swift`,
  `Config/ReefVista.xcconfig` (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`), `VERSION` in `Linux/client/reefvista.py` and `version` in
  `homeassistant/reefvista/config.yaml` (with a `CHANGELOG.md` entry); the test `versionMatchesXcconfig` keeps Version.swift, the xcconfig and the
  add-on equal (a pre-release carries its stage there, e.g. `2026.12.0-beta.4`: the image tag). Raise `apiVersion` when an app needs a newer server.
- Every release, betas included, gets a section at the top of the help page „What's new“ (`# … {#news}` at the end of
  `Server/Public/help/help-{de,it,en}.md`): the changes users notice since the previous version, in German, Italian and English. After an
  update the apps point to it once. At the final release the beta sections of that version are folded into one section of the release,
  which starts with a short list „since the last beta“; the page keeps about the last six releases and ends with a link to the full list
  of releases on GitHub.
- After a release, once its images exist: `homeassistant/publish.sh --push` copies the add-on into https://github.com/reefvista/home-assistant-addon,
  which Home Assistant reads; only then does it offer the update.

## AI attribution

Work done with AI help is marked, so a reviewer knows what to check. This is a self-report; never put personal data or secrets in it.
- **Commits** written with AI help end with trailers naming the model that actually took part (never another one):
  `Co-Authored-By: <Model> <email>` (e.g. `Co-Authored-By: Claude <noreply@anthropic.com>`) and `AI-Agent: <tool>` (e.g. `Claude Code`,
  `Cursor`, `Codex`) or `AI-Model: <model>`.
- **Pull requests** written with AI help end with this block (German, Italian or English is fine; the five labels stay as written):
  ```
  ### 🤖 AI Process Reflection
  - **Human-Steering:** what the human specified or decided (scope, design, calculation rules)
  - **AI-Agency:** what the AI decided on its own (names, structure, edge cases)
  - **Review-Focus:** where a reviewer should look first
  - **Security-Check:** what was checked for personal data and secrets, and whether the security surface was touched; "Nothing relevant: <why>" is valid
  - **Calculation-Check:** new or changed constants with their source, manufacturer limits kept, tests with invented values; "No calculation touched: <why>" is valid
  ```
- **Contributors keep their credit:** when a contributor's pull request is merged by squashing or finished on another branch, keep their
  authorship (`git commit --author`) or add `Co-Authored-By: <Name> <id+login@users.noreply.github.com>` (from `git log --format='%an <%ae>'`
  of their commit) to the squash commit, so GitHub counts them as a contributor.

## Before you finish

- Review the change with `/code-review` (Claude Code) and fix what it finds; pull requests get the same review.
- Run the ReefCore and server tests; build the Mac app when you touched `ReefVista/` or `ReefCore/`.
- Check that everything new is there in German, Italian and English (texts, catalog data, docs) and new icon buttons have tooltips.
- Check the diff for personal values before committing.
- Add the AI trailers to commits and the “AI Process Reflection” block to pull requests made with AI help.
