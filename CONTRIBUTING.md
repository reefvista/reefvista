# Contributing to ReefVista

Thanks for helping! Issues and pull requests are written in English; if English is hard for you, write in German or Italian and
someone will translate. [`CLAUDE.md`](CLAUDE.md) describes how the code is built and which rules apply; this file describes the way
from an idea to a merged pull request.

**Privacy first:** never commit or attach your own measurements, ICP analyses, tank names, addresses, host names, passwords or keys,
and no data from other apps' databases (for example a copy of an AquaCalculator database). Tests and screenshots use invented
values only.

Found a security problem? Please report it privately, see [SECURITY.md](SECURITY.md).

## Setup

You need Swift 6.4 (Xcode 27 on macOS, or the Swift toolchain on Linux). The Mac app needs macOS 26.

```bash
cd ReefCore && swift test          # calculation logic
cd Server && swift test            # server, API, import/export, security
cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/reefvista-test.sqlite --web Public --data Data
```

Open `http://127.0.0.1:8586`, create a user in the first-time setup and enter a few invented measurements. A fresh database starts
with one tank, the catalogues of test instructions, salts, dosing systems and additives, and no personal data.

The Mac app (`ReefVista.xcodeproj`) builds without a signing team; copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`
only if you want your own bundle ID or server address. To point it at your test server:
`open build/DerivedData.noindex/Build/Products/Debug/ReefVista.app --args -connection.home http://127.0.0.1:8586`
(`-language de|it|en`, `-appearance light|dark`, `-start overview` help with checking views).

On Linux, build with `LANGUAGE=en LC_ALL=C.UTF-8` and the packages `libsqlite3-dev` and `zlib1g-dev`. More in
[docs/installation.md](docs/installation.md).

## Good first contributions

Many useful contributions need little or no programming – they need reef knowledge and care with sources.
You do not have to change files yourself: open an [issue](https://github.com/reefvista/reefvista/issues/new/choose) with the
form for a bug, a catalogue value or a water test instruction, and the maintainer takes it from there. Questions, ideas and your own
setup belong in [Discussions](https://github.com/reefvista/reefvista/discussions) – in English, German or Italian.

### A water test instruction

Test instructions live in [`Server/Data/test-instructions.json`](Server/Data/test-instructions.json) and are added to every server
at start.

1. Find the manufacturer's leaflet (PDF on the manufacturer's site, or the printed leaflet). Put its link in `source` – or, for a
   printed leaflet without a link, `Beipackzettel …` with its title; a test fails without a source.
   Only have a printed leaflet? Attach a photo of the relevant part to an issue, or send photos of the whole leaflet to
   contact@reefvista.com if you prefer them not to be public. The leaflet itself never goes into the repository – only the facts,
   in our own words.
2. Write the steps **in your own words** – never copy or closely translate the leaflet. One action per step (add a reagent, shake,
   wait, read). Put the German text in `steps`, Italian and English in `translations`.
3. Convert the result to the app's unit with `inputUnit`/`inputFactor` (e.g. ppm → mg/l × 1.023, mg/l → µg/l × 1000) or a
   `readingTable`; say in `uncertain` what you could not check.
4. Hazard statements of the reagents go into `safety`, storage and cleaning into `care` (no cleaning steps in the procedure).
5. Start the test server and open the test (`#test/<id>`): the pictograms, key details and reagent labels are derived from the
   German text. If one is wrong, rephrase the step or set `pictogram`, `short` or `reagent` explicitly.

### A salt, dosing system or additive

[`salts.json`](Server/Data/salts.json), [`dosing-profiles.json`](Server/Data/dosing-profiles.json) and
[`additives.json`](Server/Data/additives.json) contain **manufacturer statements** – values from the label, the manufacturer's
website or data sheet, each with its source and date. Mark values you derived yourself as derived and explain how.

Every value needs a source. Where the manufacturer states nothing (for example the weight of a level measuring scoop), a **value
you measured yourself** takes the place of the source once **three different users** have confirmed it. Open an issue “Measured value:
product, value” with your value and how you measured it (scale and its resolution, how many scoops or samples, date); others add their
measurements to the same issue. The value then comes in through a pull request: it names the issue as its source, says in its
statement that it was measured by users, and lists the field in `userMeasured`, so the apps show it as measured by users. The
maintainer's own measurements need no further confirmation; they are marked the same way. Every
catalogue change is a pull request the maintainer approves, and the maintainer may decide otherwise in either direction. Products that are
no longer sold are not added. The server tests check the catalogues (`swift test` in `Server/`): every entry needs a source – a web
link, or `Etikett …` for the printed label – and its date (`yyyy-MM-dd`), and no catalogue may contain names or keys of another app
(`CatalogOriginTests`).

**Never copy values from another program** – not from a reef app's database, export or screen, even if you own a licence. Its
collection is not ours to publish; take every value from the manufacturer again.

### Translations

User-visible texts have a short ID and a German, Italian and English version: `Server/Public/i18n.js` (web app),
`ReefVista/Translation.swift` (Mac app), `ReefCore/Sources/ReefCore/Texts.swift` and `Server/Sources/ReefServerLib/Texts.swift`.
Address the user informally (du/tu). Search for the ID; the dictionaries are long.

### Default target ranges

Every default target range names its source in a comment (`WaterParameter.targetDefault` in
`Server/Sources/ReefServerLib/Models.swift`, `AdditionalParameters.swift`). A better or newer source is welcome – with a link.

## Contributing with an AI coding tool

You can work on an issue with Claude Code, Cursor, Codex or similar; `CLAUDE.md` tells the tool the structure and the rules.
Comment on the issue first (see below), clone your fork and give the tool a prompt like this (replace `#123`):

```text
Read CLAUDE.md and CONTRIBUTING.md and implement issue #123. First check the rules for privacy, calculations (sources, manufacturer
limits) and texts in three languages, propose a short plan, then implement it with tests. Run the ReefCore and server tests, start a
test server with invented data and check the change in the web app (and the Mac app if you touched it).
```

When it looks right:

```text
Create a branch, commit with the AI attribution trailers and open a pull request for #123 with the "### 🤖 AI Process Reflection"
block (including Security-Check and Calculation-Check).
```

Review what the tool wrote before you open the pull request – you are its author.

With Claude Code the repository brings skills for the usual contributions: `/add-test-instruction`, `/add-catalog-entry`,
`/add-text` and `/before-pr` (in `.claude/skills/`). Claude also picks them up by itself when they fit the task. Other tools can read
the same files as instructions.

## Larger features

Open an issue **before** writing code for anything larger than a fix or a catalogue entry: what is missing today, the planned steps,
open design questions and the small pull requests you intend. New views follow [`DESIGN.md`](DESIGN.md) and need the web app and the
Mac app to stay in step. New dependencies are discussed first (the server uses Hummingbird and the system SQLite only; the web app no
libraries at all).

## Picking up an issue

1. **Ask first:** comment on the issue that you would like to take it, and wait for a reply – except for tiny fixes (typos, one-line
   bugs).
2. **One issue, one person:** if someone already works on it, talk to them before starting a second implementation.
3. **Link your pull request** with `Closes #123` (or `Refs #123` if it covers only part).
4. **Let go if plans change:** say so on the issue, so someone else can pick it up.

## Labels

Labels say what an issue or pull request is about and, more importantly, what it waits for:

| Label | Means |
|---|---|
| `needs decision` | Waits for a decision of the maintainer (scope, design, a catalogue rule). A comment says what has to be decided; it is not merged before, even with every check green. |
| `waiting for author` | Waits for you: a source, a change asked for in the review, or the signed CLA. |
| `needs confirmation` | A measured value waits for three different users to confirm it in the issue. |
| `blocked` | Depends on something else, such as another pull request or a release. |
| `security surface` | Touches a file of the security surface ([CLAUDE.md](CLAUDE.md)): reviewed before the maintainer decides. |

Area labels (`calculation`, `web app`, `mac app`, `server`, `installation`, `translation`, `catalogue`, `test instruction`) only
sort; the maintainer sets them.

## Pull requests

- **Small and focused:** one concern per pull request, about 500 changed lines at most; split larger work into steps.
- **Tests:** every fix or feature comes with focused tests of what the user sees (results, messages, limits), with invented values.
- **Database:** a schema change is a new step at the end of the migrations in `Store.swift`; never change an existing step.
- **Version:** leave the version numbers alone; the maintainer raises them for a release.
- **License:** ReefVista is licensed under GPL-3.0-or-later; your first pull request needs the
  [contributor license agreement](#contributor-license-agreement-cla).

### Checklist

Tick what applies and write "n/a: <why>" for the rest.

- [ ] ReefCore and server tests pass (`swift test` in both packages); the Mac app builds if you touched `ReefVista/` or `ReefCore/`.
- [ ] New texts in German, Italian and English; numbers in the format of the language and with their unit.
- [ ] Icon-only buttons have a tooltip (web `title` and `aria-label`, Mac `.help(…)`).
- [ ] No personal values, only invented test data.
- [ ] **Catalogues:** every new or changed value comes from the manufacturer (label, website, leaflet or data sheet), with its source
      and date, or is a value measured and confirmed by three different users in one issue and marked in `userMeasured` – never from
      another app's database, export or screen.
- [ ] **Security:** SQL only with bound parameters; imported or stored text is escaped, links only `http(s)`, colours only hex;
      files are read with limits. Changes to the security surface listed in `CLAUDE.md` (authentication, MCP, setup, network access,
      file imports, backups, dependencies, workflows, scripts) are named in the description; such a pull request is not merged before
      the maintainer has had it reviewed.
- [ ] **Calculations:** every new or changed constant names its source; derived values are marked as derived; manufacturer daily
      limits are never exceeded and doses respect the dose step.

### AI attribution

Pull requests written with AI help carry the trailers on every AI-written commit and the reflection block at the end of the
description, as described in [`CLAUDE.md`](CLAUDE.md#ai-attribution):

```
### 🤖 AI Process Reflection
- **Human-Steering:** what you specified or decided
- **AI-Agency:** what the tool decided on its own
- **Review-Focus:** where a reviewer should look first
- **Security-Check:** what was checked for personal data and secrets, and whether the security surface was touched
- **Calculation-Check:** new or changed constants with their source, manufacturer limits kept, tests with invented values
```

"Nothing relevant: <why>" and "No calculation touched: <why>" are valid answers; an empty one is not.

## Contributor license agreement (CLA)

ReefVista is free software under GPL-3.0-or-later, and it stays that way. Before your first pull request is merged, you sign the
contributor license agreement in [CLA.md](CLA.md) once: a bot asks for it in the pull request, and you answer with one comment
(`I have read the CLA Document and I hereby sign the CLA`). If the check stays red afterwards, comment `recheck`.

**Why a CLA?** Next to the free version, the maintainer plans a paid app for Mac, iPhone and iPad. Apple only accepts apps from a
paid developer account, and the App Store terms do not fit the GPL, so such an app cannot be published under the GPL alone. The CLA
allows the maintainer to use contributions in that app as well; its income covers the developer account and further work on
ReefVista.

**What stays free:** everything in this repository – server, web app, Mac app, Linux client, Docker image and Home Assistant app –
stays free under GPL-3.0-or-later for good, including every contribution merged here (section 6 of the CLA). You keep the copyright
of your contribution and may use it however you like.
