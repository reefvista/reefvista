# Changelog

## 2026.12.0

The first final version after the public beta.

- **Several test timers at once:** while nitrate is waiting you can already measure phosphate. Each test has its own timer, and every
  row names the value, the test and the step. Timers start from 20 seconds of waiting time.
- **Source of the water tests** in all three languages.
- **Coming from beta 9 or earlier:** please read the note on water tests under 2026.12.0-beta.10.
- The app is no longer marked as experimental.

## 2026.12.0-beta.10

A full code review before the release; this version mainly corrects what it found.

- **Water tests, please check:** if you edited or ticked as checked a test for copper (Salifert, Hanna, JBL, Elos), iron (Red Sea, JBL)
  or JBL calcium or potassium, results since then were stored 20 to 1000 times too low. The conversion comes back by itself;
  values already stored do not change, please correct them.
- **Dosing:** additive amounts and corrections beside an ongoing dose stay within the manufacturer's daily limit; small batches get
  the right water and gram amounts.
- **Salt calculator:** takes over newer measurements again.
- **Nothing lost:** two devices no longer overwrite each other's values, a double tap no longer stores twice, export and import keep
  every entry.
- The language of the units follows the app (e.g. drops), and the update check and calendar report problems more reliably.

## 2026.12.0-beta.9

- **Dates in your calendar:** the water change as a series and the days of a dosing correction – as a calendar file, or written
  by ReefVista itself into an iCloud, Nextcloud, Fastmail or other CalDAV calendar and kept up to date.
- **Your own menu:** order and show or hide the sections per device; on the phone you choose the four sections of the bottom bar.
- **History** in the sidebar.

## 2026.12.0-beta.8

- **Dosing calculator:** mark products as favourites, search in the product picker, the form last chosen for a product comes back,
  and the fresh water follows the water-change salt.
- **Dissolve a tank** with its date: readable, but no longer changed; the history ends on that day.
- **Compare two values** in the history, each on its own axis or as position in the target range.
- **What's new** in the help, with a notice after an update; a newer version shows at the top of the app. Links to reefvista.com
  and the source code.
- Values entered on another device appear when you come back to the app.

## 2026.12.0-beta.7

- **Anonymous usage statistics** (off by default): the app asks once whether you want to take part. If you say yes, ReefVista
  sends once a week a random ID, version, kind of installation, app language, processor and yes/no per area in use – never values
  or names. The settings show the exact report first, and you can switch it off at any time.
- **Settings in sections that fold**, with “Collapse all”; each device remembers which sections are closed.
- **Ongoing dosing in the overview:** the products stand out and lead to their place in the settings.
- **Number of backups kept** set in the settings (at least 7).
- Water test instructions for the eleven marine test kits of Elos.
- The texts say “app” instead of “add-on”, as Home Assistant does since 2026.12.

## 2026.12.0-beta.6

- **Version with its beta stage** in the settings of the app, e.g. “2026.12.0 Beta 6”.
- **ICP analyses from ATI**: the report button leads to the analysis in your ATI account, also after you deleted the share link.
  On the first start the add-on copies the database, then moves the links of ATI analyses imported earlier.
- Release files are signed. For the add-on nothing changes: Home Assistant offers the update as before.

## 2026.12.0-beta.5

- **ICP analyses from the ATI lab**: import by share link or from ATI's CSV export, like those of Fauna Marin and Tropic Marin.
- **ICP analyses in the measurement list**: every imported analysis is a row of its own at its sampling date. Link it to your own
  measurement of the same sample, and the analysis shows your home tests beside the lab values with their deviation.
- **Update from an earlier version**: on the first start the add-on copies the database, then removes once the measurements that
  earlier versions created as mere copies of the lab values; measurements with values of your own stay and remain linked.
- Announces itself to the ReefVista integration, which then shows up as “Discovered” with the add-on's address.

## 2026.12.0-beta.4

- First version of the add-on: ReefVista inside Home Assistant through ingress, data in the add-on's own storage.
