---
name: before-pr
description: Checklist before committing or opening a pull request in ReefVista - tests, Mac build, three languages, personal data, security surface, AI attribution. Use before every commit that finishes a task and before every pull request.
---

# Before the pull request

1. **Tests:** `cd ReefCore && swift test` and `cd Server && swift test`.
2. **Mac app:** touched `ReefVista/` or `ReefCore/` → build it:
   `xcodebuild -project ReefVista.xcodeproj -scheme ReefVista -derivedDataPath build/DerivedData.noindex build`.
3. **See it:** start a test server with invented data and look at the change in the web app (phone width under 600 px too) and, if
   touched, the Mac app. Views follow `DESIGN.md`.
4. **Three languages:** every new text, catalog entry and doc change in German, Italian and English (skill `add-text`); new icon
   buttons have a tooltip.
5. **Calculations:** formulas only in ReefCore with unit tests; every new constant names its source in a comment, derived values say
   “derived” and how; manufacturer limits are never exceeded; dose amounts respect the dose step.
6. **Catalogs and test instructions** (`Server/Data/`): every new or changed value comes from the manufacturer, with source and date,
   or is a value measured by three different users in one issue (the issue is the source, the field is listed in `userMeasured`)
   (`CatalogOriginTests` checks that a source and date are there and that no other app's name or key appears). Ask the contributor
   where each value comes from if it is not obvious; never take values from another app's database, export or screen.
7. **Database:** a schema change is a new migration step at the end of `Store.swift`, never a change of an existing step.
8. **Personal data:** the diff contains no addresses, host names, team or bundle IDs, real measurements or names; tests use invented
   values only. `git diff | grep -niE '192\.168\.|\.local\b|@[a-z0-9-]+\.[a-z]'` and read what it finds.
9. **Security surface** (name it in the pull request; it is not merged before the maintainer has had it reviewed):
   `Authentication.swift`, `MCP.swift`, `Setup.swift`, `ICP.swift`, `Exchange.swift`, `ExchangeFormats.swift`, `XMLReader.swift`,
   `Import.swift`, `Backup.swift`, `Package.swift`/`Package.resolved`,
   `.github/workflows/`, `Ops/`, the `Linux/` and `macOS/` scripts. Routes under `/api` and `/mcp` stay behind `AuthMiddleware`; SQL
   only with bound parameters; links only http(s), colors only hex, escape what reaches HTML.
10. **Size:** about 300 changed lines at most, one concern; no new dependencies without discussion.
11. **AI attribution:** commits made with AI help end with `Co-Authored-By: <model> <email>` and `AI-Agent: <tool>`; the pull request
    ends with the “### 🤖 AI Process Reflection” block from `CONTRIBUTING.md` (Human-Steering, AI-Agency, Review-Focus,
    Security-Check, Calculation-Check). Commit messages and pull requests in English, imperative subject line.
