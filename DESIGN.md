# Design system: ReefVista

How ReefVista looks and behaves today, for the web app (`Server/Public/`) and the Mac app (`ReefVista/`). **The code is the source of
truth**: colors and sizes in `Server/Public/app.css` (`:root` variables) and `ReefVista/Components.swift`; this file describes and points to
them. Change the code first, then this file. Technical rules (texts, tooltips, settings) are in [`CLAUDE.md`](CLAUDE.md) and are not
repeated here.

## Character

A calm tool for the reef tank, used daily and often on the phone next to the tank: values at a glance, few colors that always mean
something, no decoration. People read numbers here – they must be correct, complete and never cut off. The web app (any browser, iPhone and
iPad from the home screen) and the Mac app show the same views with the same rules; the Linux app shows the web app.

## Colors

Defined once per platform, light and dark. Web: CSS variables in `app.css` (`:root`, `prefers-color-scheme: dark`, `data-theme`).
Mac: system colors plus `Color.bordeaux` and `Color.variant` in `Components.swift`; the accent comes from `AccentColor` in the asset catalog.

| Token (web) | Light | Dark | Meaning |
|---|---|---|---|
| `--bg`, `--surface`, `--surface2` | `#f3f6f7`, `#ffffff`, `#eef3f5` | `#0c161b`, `#13222a`, `#182b34` | page, cards, fields |
| `--ink`, `--muted`, `--line` | `#14232b`, `#56707c`, `#d6e0e4` | `#e3eef2`, `#93aab4`, `#24363f` | text, secondary text, hairlines |
| `--accent` (`-soft`, `-ink`) | `#0b6e85` | `#4cc3dc` | actions, selection, links |
| `--ok` (`-soft`), `--band` | `#1d7a46` | `#7fd7a1` | in range; the target band in gauges, bars and charts |
| `--bordeaux` | `#8e2b47` | `#e08aa0` | **value outside its target or ideal range** |
| `--gold` | `#b08d1e` | `#ebcf7a` | **value just outside** its range (at most 25 % of the range width beyond the bound) |
| `--warn` (`-soft`) | `#9a5b00` | `#f2b866` | warnings only (unchecked, safety, timer) |
| `--destructive` (`-soft`) | `#b0281f` | `#f39189` | danger messages, deleting |
| `--variant` (`-soft`) | `#5b4bb7` | `#b3a9f2` | variants of a test step |
| `--fm`, `--tm`, `--ati` | green / orange / blue | | lab colors of ICP analyses (Fauna Marin, Tropic Marin, ATI) |

Named rules:
- **Bordeaux means “outside the range”, nothing else:** gauge dot and value, status dot and “worse” trend of the overview, range bars,
  chart points and tooltips, value lists, ICP table. It is muted on purpose – a value off target is information, not an alarm.
- **Gold means “just outside”:** the same places as bordeaux, for a value at most 25 % of the range width beyond the bound (with one
  bound only: 25 % of the bound); `nearRange` in `app.js` and the Mac app. Beyond that bordeaux. Trend arrows keep bordeaux for “worse”.
- **Orange is for warnings, red for danger:** never use them to mark a measured value.
- **Meaning never by color alone:** a position on a scale, a sign, a symbol or a word carries the same information.
- **Fixed colors per value** (`VALUE_COLOR` in `app.js`, `valueColor` in the Mac app): name tags of mini gauges and chart series; the
  same value has the same color everywhere. Sample colors of water tests follow the kit (`SAMPLE_COLOR`, `TestPictogram.sampleColors`).

## Typography

System font (SF on Apple devices); numbers in gauges with the rounded system font (`--round`, `.rounded`), always with tabular digits.
- Web: base 16 px; the browser's zoom applies. On touch devices (iPhone, iPad, also from the home screen) Settings → Display offers the
  same steps as the Mac app (85–200 %), applied through the viewport (`applyUiScale`), so the layout widths below follow the larger size.
- Mac: macOS has no Dynamic Type for apps, so ReefVista scales itself (View menu, 85–200 %): text only with `.scaledFont(…)`, fixed sizes
  that hold text with `.scaledFrame(…)`, group box headings through `BoxStyle`.

## Numbers and values

- Region format of the device (decimal comma or point, date order; month names in the app language) and **always with the unit**; no
  thousands separators in input fields.
- Show only the decimals the stored value has, at most the decimals of the parameter (`decimalsOf`): PO₄ `0.5`, not `0.500`.
- An empty value stays empty (“–”), never 0. Short names and formulas with subscripts: Ca, Mg, KH, NO₃, PO₄, NH₄.

## Components

- **Gauge** (`gauge` in `app.js`, `ValueGauge` in the Mac app): 270° arc with the target zone as green band, a ring for the value,
  bordeaux when outside; scale per parameter (`scaleMin`/`scaleMax`, else the default).
- **Range bar** (`rangeBar`, `ValueBar`) and **mini gauge** (`miniGauge`, `MiniGauge`) in the measurement list; **form bar** (`formBar`,
  `FormRangeBar`) next to each field of the measurement form – scale, green target band, a mark for the value, no bar without a scale.
- **Cards and lists:** content in cards on the page background (`.card`; Mac `ListCard`, `.cardRow()`, `.cardPage()`); lists grouped
  by month in cards; no card inside a card.
- **Forms:** one row per value – name with target range below on the left, field (right-aligned) and unit on the right; grouped in cards.
  Note fields grow with their text. Fields of a card fill the width on the phone and keep a sensible width from 600 px (e.g. at most
  280 px in „Mix a solution“) instead of stretching across the card.
- **Messages:** `.message.warning` / `.message.danger` with a border, a colored bar on the left, a round symbol and the text in the text
  color (Mac `MessagesView`). Safety notes of water tests as an orange box at the end of the test.
- **Long names** (tank, salt, product, test) are limited in length (`TextLimit`) and wrap, also inside a word, instead of widening the page.
- **Long text** is shortened with “Show more / Show less” (`noteWithMore`, `NoteWithMore`) – the button only when something was cut. On the
  phone (under 600 px) explanations and info boxes of five lines or more show three lines with “Show more” (`shortenLongTexts`);
  warnings, dangers, safety notes, test steps, field hints and the help always stay whole.
- **Chart switches** (history, ICP history per element) are chips with a line icon and text (`chipToggle`): on = tinted in the accent color,
  a real checkbox inside; below 600 px the short text (Trend, ICP, Graph); if a row still does not fit, `fitChips` shortens it (long → short → icons
  only, the long text stays tooltip and screen-reader name). ICP analyses have a filled diamond, lab series a hollow one. On the phone the time range below them takes the full width,
  from 600 px it stays compact. The Mac app keeps checkboxes in the toolbar.
- **Icon-only buttons** use line icons like the navigation (`ICONS`/`icon()` on the web, SF Symbols on the Mac) and always a tooltip.
- **Pictograms** of water tests and mixing recipes are drawn in code (SVG on the web, Canvas on the Mac) and look the same on both.
- **Links** to sources are recognizable: accent color, underlined (web `linkify`, Mac `linkRun`/`linkedText`).
- **Product names in the current dosing** of the overview are in the accent color and semibold, so each product stands out of its gray
  form, remark and component lines (also “Water change”; web `dl.dosinglist`, Mac `OverviewView`). They are links into the settings
  (web `#settings/dosing-<n>` marks the product there, `#settings/water`), underlined only on hover.
- **Help headings** are the one use of the accent color for text that is not a link: section and subheadings in the accent color, sections
  with a hairline above, the page title larger in the text color (web `.help-page`, Mac `HelpView`); commands and configuration as code
  blocks that scroll sideways inside their box.

## Layout and widths

Web (`app.css`):
- **Phone, under 600 px:** one column; rows that would scroll sideways become a select box (settings sections, tank switcher, dosing form
  and calculation kind, test value filter); fields use the full width; long values go below their label. The bottom tab bar keeps six items.
- **Buttons on the phone** never wrap into a ragged second row: two choices share the row half and half (`seg` with a short text as
  third option, `phoneText` – the long text stays tooltip and accessible name), buttons with text fill the row (rows of actions share it, a single button takes the full width; from 600 px they keep their own width), the tank switcher and the button rows of the overview and measurement heads span the width, a destructive action
  next to others becomes an icon (test editor), and very small phones (under 360 px) get a separate row or a slightly smaller font.
- **From 600 px:** grids of equal columns (e.g. range bars ≥ 150 px), form bars between name and field.
- **From 900 px:** collapsible sidebar (210 px, collapsed 68 px with icons only and the name as tooltip); content up to `1210 px − sidebar`.
- Sticky bars (settings sections, tank bar, timer) stay at the top while scrolling.

Mac (`PageWidth` in `Components.swift`, applied as content margins so the scroll bar stays at the window edge):
- `.pageWidth(.form)` up to 720 pt for calculators and water tests; `.pageWidth(.table)` up to 1000 pt for ICP and settings; full width for
  overview, history and measurements. Widths grow with the font scale.
- Toolbar items as `ToolbarElement` in the Liquid Glass capsules, never narrower than high; no `Link` in the toolbar.

## Do and don't

Do:
- Reuse the existing variables, components and helpers before adding a new color, size or element.
- Build a feature for web and Mac together, with the same texts, order and rules.
- Look at every changed view light and dark, at phone width (390 px) and on the desktop, in German, Italian and English, and on the Mac
  at a large font scale – with invented demo data.
- Write messages that say what to do next.

Don't:
- No gradients, shadows or color as decoration; no new accent colors.
- No values in warning colors; no alarm red for a value that is merely off target.
- No truncated numbers or units; let the label wrap or shorten the name instead.
- No horizontal page scrolling on the phone; no scrolling row of buttons when a select box would do.
- No external fonts, icon sets or UI libraries in the web app.

## Web and Mac

- Same accent (`#0b6e85` light, `#4cc3dc` dark; Mac `AccentColor` in the asset catalog).
- **Intended:** the Mac app uses the system green, orange and red (they follow “Increase contrast” and other accessibility settings) where
  the web app uses `--ok`, `--warn` and `--destructive`; the meaning is the same on both. Bordeaux and the variant color are own colors on both.
- Phone width on the web is everything **under 600 px** (`max-width: 599px`; from 600 px `min-width: 600px`) – use these two only.
