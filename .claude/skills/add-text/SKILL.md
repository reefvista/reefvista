---
name: add-text
description: Add or change a user-visible text (label, message, button, hint) in ReefVista in German, Italian and English. Use whenever a change shows new text to the user in the web app, the Mac app, the server or ReefCore.
---

# Add a user-visible text

Every text has a short ID `area.name` (e.g. `settings.tankVolume`, `dosing.lastDayLess`) and German, Italian and English. A missing
language falls back to English, but shipping one or two languages only is a bug. Search the dictionaries for the ID; never read them whole.

| Where the text appears | Dictionary | Call |
|---|---|---|
| Web app | `Server/Public/i18n.js` (`TEXTS`: `'id': ["de", "it", "en"]`) | `T('id', { name })` |
| Mac app | `ReefVista/Translation.swift` (`"id": ["de", "it", "en"]`) | `tr("id", ["name": …])` |
| Calculation messages, product and chemical names | `ReefCore/Sources/ReefCore/Texts.swift` (`"id": ("de", "it", "en")`) | `T("id", ["name": …])` |
| Server messages and errors | `Server/Sources/ReefServerLib/Texts.swift` (same form) | `T("id", …)` |

Rules:
- Placeholders `{name}` use English names and get already formatted values.
- Address the user informally: German “du”, Italian “tu”.
- Numbers in the format of the language (decimal comma in German and Italian, point in English) and always with their unit – use the
  existing formatters, don't build numbers into the text.
- Icon-only buttons always have a tooltip: web `iconLabel(text)` (sets `title` and `aria-label`), Mac `.help(tr("…"))`.
- Keep the web app and the Mac app in step: a new text in one usually needs the same ID in the other.
- Machine translation is fine; a reviewer checks it. Documentation (`README*.md`, `docs/*`, help in `Server/Public/help/help-*.md`)
  also changes in all three languages.
