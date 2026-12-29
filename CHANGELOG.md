# Changelog

All notable changes to ReefVista. Versions are year.month.patch; a release is the git tag `v<version>`. The section of a version is
the text of its GitHub release.

## 2026.12.0

First release, after the public beta from 6 December 2026.

New since 2026.12.0-beta.10:

- **Several test timers at once:** each water test has its own timer, so phosphate can be measured while nitrate develops. Every row
  names the value, the test and the step and opens the test. Timers start from 20 seconds of waiting time (before: 30).
- **Source of the water tests** in the Mac app too, and in German, Italian and English.
- `ghcr.io/reefvista/reefvista:latest` is the image of the newest release.

All of 2026.12.0:

- **Server for Linux** as an archive without Swift (amd64 and arm64), with `install.sh` for a systemd user service.
- **Server for macOS** as an archive without Xcode (Apple chips and Intel), with `install.sh` for a LaunchAgent.
- **Mac app** as a ZIP (Apple chips and Intel); not notarized, macOS opens it after “Open Anyway”.
- **Docker image** `ghcr.io/reefvista/reefvista` (amd64 and arm64), data in `/data`, daily backups, health check.
- **Home Assistant app** in the sidebar through ingress, without a second login.
- Water values with history against target ranges, ICP lab analyses, dosing calculator for calcium, magnesium and KH, additives,
  salt calculator, water tests step by step, export and import (CSV, Excel, XML, JSON), read-only MCP server for AI agents.
- Every default target range names its source; values just outside their range appear in gold.
- **Help** in the web app and the Mac app, with frequently asked questions; AI agents read it over MCP.
- Own Balling batch with Parts A–D or as powder, presets Original and Maximal, solubility warnings and step-by-step batch
  instructions; nitrate and phosphate chemicals as a solution.
- Catalogs of dosing systems, additives and salts in all three languages.
- Interface in German, Italian and English. Own texts (own additives, names and notes of tank parts, notes of the ongoing dosing,
  salt comments) are written once; versions for the other languages can be added.
- **Sign-in required everywhere**, also in the home network; AI agents read with a key of their own.
- **Backups in the app:** daily backup, back up now, and download a backup without sign-in data (web and Mac).
- **Signed releases:** every file has an Ed25519 signature (`.sig`); `reefserver verify <file>` checks a download.
- **Update check** (off by default): when switched on, the server asks GitHub's release list once a day and the apps say when a
  newer version is out, betas only on request; it sends no data. Web app and Mac app show the version with its beta stage.
- **Anonymous usage statistics** (off by default): switched on at the setup, in the settings or by a one-time question, the server
  sends once a week a random ID, version, kind of installation, app language, processor and yes/no per area in use to
  `stats.reefvista.com` – never values or names. The apps show the exact report first ([privacy policy](https://reefvista.com/privacy.html#usage-statistics)).
- **Update from the app** for servers installed with `install.sh` (macOS and Linux archives): **Install now** downloads the new
  version, checks its signature and installs it; if it does not start, the previous version runs again.
- Powders dosed by scoop can be calculated in grams with your own scoop weight.
- **Settings in sections that fold:** a click on a heading closes or opens a section, “Collapse all” in the section bar; each
  device remembers which are closed. In the overview, the products of the ongoing dosing stand out and lead straight to their
  place in the settings.
- **Number of backups kept** set in the app (daily and by hand, at least 7); it stays through updates.
- Water test instructions for the eleven marine test kits of Elos.
- **Dosing calculator:** mark products as favourites (a folder at the top of the product menu, on every device), search in the
  product picker (“Search …” and ⌘F on the Mac), the form last chosen for a product comes back, and the values of the fresh water
  follow the water-change salt (one decimal). Product names without the form.
- **Dissolve a tank** with its date: it stays readable and comes last in the tank picker, but no longer changes; history and charts
  end on that day.
- **Compare two values** in the history: fixed pairs or any two values, each on its own axis with its target range, or both as
  position in their target range.
- **What's new** in the help: after an update the apps point to it once. A newer version shows at the top of the app, with
  “Install now” where the server installs it itself. Links to reefvista.com and the source code.
- Values entered on another device appear when you come back to the app; a Mac app left open learns of new versions on its own.
- **Dates in your calendar:** the water change as a series and the days of a dosing correction – in the Mac app into Reminders
  or a calendar, in the web app as a calendar file, and written by the server itself into an iCloud, Nextcloud, Fastmail or other
  CalDAV calendar (the app password is stored encrypted with a key file next to the database).
- **Menu per device:** order and show or hide the sections (web app: Settings → Menu and dragging in the sidebar; Mac app: dragging
  and the sidebar's context menu); on the phone you choose the four sections of the bottom bar. History in the web app's sidebar.
- **Check for Updates** in the Mac app's app menu. The update button waits for launchd before restarting the server.
- Numbers and dates in the device's region format; imperial units on request (°F, US gallons, inches, pounds).
- **ICP analyses** from Fauna Marin, Tropic Marin and ATI (share link or the labs' CSV export). Every imported analysis is a row
  of its own in the measurement list; linked to your own measurement of the same sample, it shows your home tests beside the lab
  values with their deviation. The ATI report button leads to the analysis in your ATI account, also after the share link is gone.
- **Code review before the release:** manufacturer limits are held in more cases, small batches get the right amounts,
  devices no longer overwrite each other's values, imports keep every entry, and a failed update brings the previous version back
  with its database.

### Upgrading from a beta with Docker

A `compose.yaml` from the beta names the image `ghcr.io/reefvista/reefvista:beta`. It gets this release too, and later every
pre-release. For releases only, change it to `ghcr.io/reefvista/reefvista:latest`, then `docker compose pull && docker compose up -d`.

### Upgrading from 2026.12.0-beta.9 or earlier

Editing one of these test instructions, or only ticking it as checked, dropped its conversion: copper (Salifert, Hanna, JBL, Elos),
iron (Red Sea, JBL), calcium and potassium (JBL). Results entered since then were stored 20 to 1000 times too low. The conversion
comes back on the first start; values already stored are not changed, please correct them in the measurements.

### Upgrading from 2026.12.0-beta.4 or earlier

Earlier versions turned each imported ICP analysis into a measurement holding the lab's calcium, magnesium, potassium and nitrate,
or wrote these values into a matching measurement of yours. On the first start the new version moves this data once (the server
copies the database to `backups/reefvista-before-v20-….sqlite` first):

- A measurement that holds nothing but the lab values of its analysis is deleted; the analysis now stands in the list itself.
  This also applies to such rows taken over from AquaCalculator.
- A measurement with values of its own (for example KH, temperature or an own note) stays as your measurement and remains linked
  to the analysis for the comparison. The lab values written into it back then cannot be restored to the earlier home test values.
- The Mac app of beta 4 still works with the new server but does not show the analyses in its measurement list; install the new
  Mac app.
