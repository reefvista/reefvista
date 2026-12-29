<!-- ReefVista help (English). Same pages with the same IDs in help-de.md and help-it.md. -->

# Getting started {#start}
ReefVista helps you keep an eye on the water values of your reef tank: record measurements, see their history against your target ranges, dose calcium, magnesium and KH, mix salt water, run water tests step by step and import ICP analyses.

All data lives on your ReefVista server. The web app (in any browser, on iPhone and iPad also as an app on the Home Screen), the Mac app and the Linux window show the same data.

## Set up your tank
1. Open **Settings → Tank** and give the tank a name.
2. Enter the volume, either as the sum of its parts (display tank, sump …) or from the dimensions. With “from dimensions” the app takes glass thickness, baffles and a deduction for rock and equipment into account. The **effective volume** is the basis of all calculators.
3. Under **Water change** you set amount and interval; the app shows you the share per week.
4. Further tanks are added under **Manage tanks**; you then switch between them at the top of the app.

## Values and target ranges
Under **Settings → Test parameters** you switch on the values you measure and set a target range and scale for each. Values that are switched off do not appear in data entry, the overview and the tests. **↺ Default** brings back the defaults.

## First measurement
Tap **+** in the **Overview** or under **Measurements**. Enter only what you measured; empty fields stay empty. A measurement may also consist of just a note.

> Values within the target range are green, just outside gold, clearly outside burgundy.

## Current dosing
Under **Settings → Current dosing** you enter what you dose regularly. The [dosing calculator](#help/dosing) takes your previous daily amount from it, and the overview shows the dosing.

## Finding help
- The **?** next to a heading opens the help for that section.
- In the Mac app the help is in the **Help** menu (⌘?), in the web app on a computer in the sidebar.
- The search at the top of the help finds pages that contain all the words you enter.
- Answers to typical questions are under [Frequently asked questions](#help/faq).

More about ReefVista, news and installation are on [reefvista.com](https://reefvista.com/).

# Dosing calculator {#dosing}
The dosing calculator tells you how much of a product your tank needs. It calculates with the effective volume of the chosen tank and keeps to the manufacturers' maximum amounts.

## Product and form
- **Product:** open the picker and choose the product. At the top of the menu you switch between **By manufacturer** and **By category**. The star ☆ next to the field marks the chosen product as a favourite; your favourites then appear at the very top of the menu, on every device.
- **Form:** what you dose – *Solution (ready-made)*, *Solution from powder* or *Powder directly*. For solutions from powder the card **Prepare the solution** appears below the result.
- **Components:** for systems in several parts the calculator uses the part that raises the chosen value (calcium, KH or magnesium).
- Catalog products are deleted with the bin next to the picker. Under **Settings → Product → Deleted catalog products** you bring them back.

## Correction
For a one-off raise: enter the measured value and your target. The calculator shows the total amount, the amount per day and the side effects on other values.
- If the amount exceeds the manufacturer's daily maximum or your **Maximum rise per day** (Settings), the calculator spreads it over several days and tells you so.
- **Record as one-off dose** saves the dose as a note with your measurements.
- **Remind Me…** (Mac app only) creates a reminder for each day of the correction, with that day's amount – or, if you choose, an appointment in one of your calendars.
- **Add to calendar…** (web app) creates a calendar file with one appointment per day of the correction and that day's amount.

## Daily dose from consumption
For your current dosing: enter two measurements, the days in between and your previous daily amount. The calculator shows the consumption and the amount that holds the value.
- **Water change in between** takes a change into account.
- **Bring to target (within 7 days)** moves the value slowly to your target.
- **Adopt as ongoing dosing** saves the new daily amount under Settings → Current dosing and records the change as a note.
- Whatever you record within three hours – one-off doses and the current dosing – goes into one shared note.

The previous daily amount comes from your current dosing. Measured values are filled in on first opening and after every newer measurement; **Take from measurements** fetches them at any time. Your entries stay when you switch product or form.

## Amounts and rounding
- Measuring scoops, drops and capsules are calculated in whole units, grams to 0.1 g.
- For products dosed by scoop you enter the **weight of a level scoop** below the form; the calculator then also shows the grams, in total and per day, from the rounded scoops. The effect per scoop stays the manufacturer's statement.
- If you prefer to weigh, switch on **Calculate exactly**: the calculator then works exactly to 0.1 g instead of whole scoops, and shows the scoops only approximately. A daily dose you adopt goes into the ongoing dosing in grams.
- Millilitres are rounded to your **Dosing step** (Settings → Product: 0.1, 0.5 or 1 ml), never above the manufacturer's limit.

## Own Balling recipe
Under **Balling – own recipe** you mix Part A (calcium), Part B (KH), Part C (magnesium) and Part D (NaCl-free salt) yourself.
- **Preset Original** fills in Balling's recipe. **Maximum** sets each salt to 95% of its solubility at 20 °C – stronger solutions, but without Part D.
- **Part C** is a mixture of magnesium chloride and magnesium sulfate. You set its ratio (default 2 : 1) right in the calculator.
- As the salt for Part B you choose sodium bicarbonate (NaHCO₃) or sodium carbonate (Na₂CO₃); the grams are converted so that Part B stays equally strong.
- **Part D at 0 g/l** means without NaCl-free salt (known as “Balling-Light”). Then only the water change evens out the table salt that builds up; 10% of the gross volume per week is advised. The calculator compares this with your water change.
- The form **Powder directly (A, B, C)** doses the salts in grams, also without Part D.

> If a part is above its solubility, the card Prepare the solution warns you. Keep the solutions at room temperature; in the cold some salt can crystallise.

## Prepare the solution
The card shows the ingredients and the steps with pictures for each container. Under **Batch per container** you set how much you mix; the amounts are converted. **↺ Manufacturer's amount** resets it. The app adapts the starting water to the amount of powder, so you can top up to the right volume at the end.

## Additives
For products that raise or lower nitrate and phosphate, carbon sources and trace elements there are two modes:
- **Guideline dose:** the manufacturer's amount for your tank, depending on tank type and the latest measurements. With **Start**, **Recommendation**, **Next step** and **Maximum** you choose the amount you adopt.
- **Correction:** as above, from your value to the target.

Above the manufacturer's maximum the calculator warns and asks once more before adopting.

# Overview {#overview}
The overview shows the state of your tank at a glance. With several tanks you choose at the top which one you see; each device remembers the choice.

## Tiles
Every switched-on value has a tile with the latest reading, a scale with the target range and an arrow for the change since the previous measurement.
- **Green** is within the target range, **gold** just outside (up to a quarter of the range's width), **burgundy** clearly outside.
- A burgundy arrow means the value has moved away from the target.
- If an ICP analysis is newer than your latest own measurement of a value, the tile shows the analysis value with its date. If the lab did not detect the value, it shows **n. d.**; it is then rated as 0.
- The small chart at the bottom of the tile shows the last 180 days, but at least the last five values, from your measurements and the ICP analyses.
- With **Arrange** you drag the tiles by the handle ⠿ or move them with ‹ ›. The order applies on all devices; **Default order** resets it.

## Other cards
- **Current dosing** and **Water change** as set in the settings.
- **Note on the latest measurement**; long notes open with **Show more**.
- **+** adds a new measurement.

# Measurements {#measurements}
Here are all measurements of the tank by month, newest at the top, together with every imported ICP analysis on the day of its sample (with the lab's badge, see [ICP analyses](#help/icp)).

## New measurement
1. Tap **+**.
2. Date and time are set to now; change them if you measured earlier.
3. Enter only the values you measured. Empty fields stay empty, never 0.
4. Next to each value a bar shows where it lies in the target range.
5. You can always write a note; a measurement may also consist of just a note.

Results of the water tests come in by themselves: results of the last three hours go into the same measurement.

## List
- **Bars | Gauges** switches how the values are shown; each device remembers the choice.
- The notes button shows or hides notes. Hidden, entries that are only a note disappear too.
- Entries without values carry a label: **Note**, **Dosing** (from the dosing calculator or the current dosing) or **Salt** (from the salt calculator).
- Tap a measurement to change or delete it.
- Values you have switched off since stay visible in old measurements.

## Importing
With the import button you read measurements from a file (CSV, Excel, XML or JSON). ReefVista recognises the columns, converts units and shows you a preview before importing. Existing measurements are skipped. More under **Settings → Export and import**.

> In the Mac app you can enter new measurements without a connection to the server. They wait in the list and are sent at the next connection.

# History {#history}
The history shows one value over time. Open it from a tile of the overview or, in the Mac app and in the web app on a computer or iPad, from **History** in the sidebar or the bottom bar.
- Choose the **value** and the period at the top: **3 months**, **6 months**, **1 year** or **All**.
- The green band is your target range. Points outside are gold or burgundy as in the overview.
- **Trend line** draws a straight line through the points of the period and gives the change per month or per year.
- **ICP analyses** shows the values of your lab analyses as diamonds in the lab's colour.
- **ICP graph** draws a line through the diamonds, e.g. for values only the lab measures. The setting also applies to the history per element.
- On the iPhone the switches are called **Trend**, **ICP**, **Graph** and, for phosphate or silicate, **ΣPO₄** or **SiO₄** for short; switched-on ones have a coloured background. If they do not fit in one row, they show only their symbol (◆ ICP analyses, ◇ lab series); the name is in the tooltip.
- Below the chart the readings are listed.

## Compare two values
**Compare two values** shows two values in one chart: fixed pairs such as **Calcium · Magnesium**, **KH · Calcium**, **Nitrate · Phosphate**, **Salinity · Temperature** and **KH · pH**, or any two values with **Free choice**.
- **Axes:** each value has its own axis, the left one on the left, the right one on the right (dashed, square points). Its target range appears as a band in its colour. **Target ranges** hides the bands; the axes stay the same.
- **Position in target range:** both values as their position in their target range – 0 % is the lower limit, 100 % the upper limit. You see at a glance whether both are on target. The real values are in the tooltip and the list.
- **Single value** goes back to the history of one value.

## Phosphate and silicate from the ICP
The lab measures phosphorus, that is all phosphate including organic phosphate; home tests measure only dissolved orthophosphate. That is why the phosphate history shows total phosphate as a separate series with hollow diamonds (**Total phosphate (ICP)**). The same for silicate: the lab's silicon is converted to silicate (Si × 3.42) and shown as a separate series.

# ICP analyses {#icp}
An ICP analysis from the lab measures many elements at once. ReefVista reads analyses from Fauna Marin, Tropic Marin and ATI.

## Import an analysis
1. Open **ICP analyses** and choose **Import analysis**.
2. Choose the **lab** and enter the **analysis ID or share link**. The analysis ID is shown with the analysis in your lab account, not on the tube. For **ATI** only the share link works (…/share/…): you create it with the analysis in your ATI account. The link `…/view/<number>` only opens with your ATI login and cannot be imported. If you delete the share link at ATI, the analysis can no longer be loaded through it; it stays in ReefVista. That is why **Report at the lab** opens it in your ATI account (`…/view/<number>`, with your ATI login), not through the share link.
3. For Tropic Marin you enter the **sampling date**; Fauna Marin provides it itself. ATI only states when the sample arrived at the lab: best enter the sampling date.
4. Instead of the ID you can also choose a **CSV file**: the lab's export or a table of your own. ATI's CSV export has no ideal ranges, only an ideal value; the values are then rated by your target ranges. The share link brings the lab's ranges.

Every imported analysis is a row of its own in the **Measurements**, at its sampling date and with the lab's badge; a click opens it. If you measured the same sample yourself, choose your measurement in the analysis under **Measurement of the same sample** (measurements up to 7 days around the sampling date are offered). The analysis then shows the columns **Home test** and **Deviation**, so you see how far your tests are from the lab. Phosphate and silicate are not compared: the lab measures total phosphate and silicon. Your measurement stays unchanged and carries the lab's badge in the list. Importing an analysis again replaces it and keeps the link. Lab values you type in yourself as a measurement are an ordinary measurement.

## Viewing an analysis
The analysis shows each element with value and ideal range, sorted by groups, and counts the values outside. “Not detectable” counts as 0. Where the lab gives no range for an element, your target range applies; such values carry a *.

## History by element
Under **History by element** you see one element across all analyses. **ICP graph** draws a line through the points, **Trend line** shows the direction.

## Lab or your own target range
Under **Settings → Test parameters → Rating of ICP values** you choose how ICP values are rated everywhere: **Lab's ideal range** or **My target range** (on the iPhone just **Lab** and **My target**). There you can also switch on the elements only the lab measures; they then also appear in the overview (with the value of the newest analysis), in data entry and in the history.

# Salt calculator {#salt}
The salt calculator tells you how much salt you need for the water change and how to adjust the salinity of the tank.

## Choosing the salt
- Choose your salt at the top. Next to the picker you edit, copy, add or delete salts. Salts apply to all tanks.
- For salts from the catalog the *manufacturer data* cannot be changed: they are brought up to date with every update. Enter your own values, for example from a measurement or another label, under *Measured values*, or copy the salt; you can change the copy completely.
- **Values:** *Manufacturer data* or *Measured values*. If the salt lacks the chosen data set or a value in it, the calculator uses the other one and tells you so.
- Deleted catalog salts come back under **Settings → Salt profiles → Deleted catalog salts**.

## Tank values before
Optional: enter calcium, magnesium and KH of your tank or fetch them with **Take from measurements**. The calculator then shows how the water change and the correction change these values (before → after).

## Mix fresh salt water
1. Enter the **Water change volume** and the **Target salinity**. The calculator shows the grams of salt and the values the salt brings.
2. If you mix in a smaller container, choose **Mix in a smaller container, top up the rest with RO water** and enter the amount in the container. The calculator warns when the water in the container gets too salty; calcium carbonate can then precipitate.
3. **Adjust the tank's salinity at the same time** mixes the fresh water so that the tank has the target salinity after the change. It needs the reading below.
4. **Record water change** (on the iPhone just **Log**) saves the change as a note with the measurements.

## Adjust salinity in the tank
Enter the reading: salinity, density or relative density with the temperature. The calculator tells you how much salt to add or how much tank water to replace with RO water. Larger changes are spread over several days; the limit per day is set under **Settings → Maximum rise per day**. **Record salinity adjustment** saves it as a note.

> ReefVista converts density and salinity with the seawater formula UNESCO/EOS-80, depending on the temperature.

# Water tests {#tests}
Under **Tests** ReefVista guides you step by step through the water tests of many manufacturers, with a timer for the waiting times.

## Finding a test
- Choose the value and, if you like, the manufacturer. With ☆ you mark tests as **favourites**; they are at the top.
- Only values switched on under **Settings → Test parameters** are shown. **Show switched-off values** shows the others too.

## Running a test
- At the top is a strip of cards like on the leaflet: one picture per step with its key detail. Tap a card to tick off the step; if it has a waiting time, the **timer** starts.
- Below are the steps in full. Reagents are highlighted like on the bottle.
- The timer sounds an alarm. You choose the sound under **Settings → Timer**, in the Mac app in the settings window (⌘,). While a test is open the screen stays on.
- While a timer runs you can start another test, for example phosphate while nitrate is waiting: **each test has its own timer**, and every row of the timer bar names the value, the test and the step. Tap the name to switch to that test. Within one test there is only ever one timer; a new one replaces it.
- When the last step is done, the app jumps to the **Result**.

## Saving the result
1. Enter the result. If the test uses another unit or a table, enter what you read off; the app converts it and shows both.
2. **Add to measurement** saves the value. If there is a measurement from the last three hours it is added to it, otherwise a new one is made.
3. With **Note the test in the measurement's note** the note says which test you used.

For combined tests (e.g. calcium and magnesium from the same sample) **Continue with …** takes you to the second part.

## Your own tests and changes
With **Edit** you change an instruction, with **+ Custom test** you add a new one. Changed instructions are no longer overwritten by an update. With **↺ Template** in the editor you get the bundled version back. If an update brings a new template for a test you changed, the test tells you: use the new template or keep your version.

> The leaflet of your test is always authoritative. Safety notes, cleaning and shelf life are at the end of the instructions.

# Settings {#settings}
The settings are divided into sections; at the top you jump straight to each one. Changes are saved at once. Only what you change is saved, so two devices do not overwrite each other.

## For this device
- **Language and display:** the language follows the device automatically or is fixed to German, Italian or English. On iPhone and iPad you also set the size of text and icons here; on a computer you use the browser's zoom.
- **Menu** (web app): the order of the sections with ↑/↓ and which ones are shown; on a computer you can also drag them in the sidebar. The overview stays at the top, the settings at the bottom. On a phone the bottom bar shows the first four sections that are switched on; you reach the others at the top of the settings under **More sections**.
- **Sidebar** (Mac app): drag sections to another place in the sidebar; right-click to hide one, show hidden ones again or reset everything. The overview stays at the top, the settings at the bottom.
- **Units:** metric or imperial (US). Imperial shows temperatures in °F, volumes in US gallons, dimensions of the tank parts in inches and the salt amount in pounds as well ("2,500 g (5.5 lb)"). Data is always stored metric, and the choice applies to this device only. Manufacturer statements and recipes ("per 100 l", "Prepare the solution"), doses, concentrations, salinity, density and KH stay metric, as do the export and AI agents.
- **Timer:** alarm sound and volume of the water tests.

In the Mac app these are in the settings window (⌘,), together with the connection to the server.

## Per tank
- **Manage tanks:** add, show and delete tanks. Deleting a tank also deletes its measurements and ICP analyses. A tank that no longer exists can be **dissolved** instead (with the day it was dissolved): it keeps all its data, appears last in the tank picker with “(dissolved)” and is read-only. History and charts end on the day it was dissolved; “3 months” are then the three months before. “Put back in use” makes it editable again.
- **Tank:** name, tank type, set-up date and the volume from its parts. For each part you enter the volume or calculate it **from dimensions**: length, width and water level, measured inside or outside, glass thickness, baffles and a **Deduction** for rock, substrate and equipment (the ⓘ gives guide values).
- **Current dosing:** what you dose regularly. **+ From catalogue** picks a product with form and components, **+ Own product** a free entry. For each component you give amount and rhythm (per day or per week); ↑ ↓ orders the list. **Record as note** writes the dosing and the changes since last time as a note with the measurements.
- **Water change:** amount, interval, mixed batch, target salinity and salt. The app shows the share per week. In the Mac app, **Add…** under **Reminder** enters the water change as a series in your reminders, to tick off; or in one of your calendars (any your Mac knows). If you change the interval, **Update…** replaces the series.
- **Add to calendar…** (web app, with the water change) creates a calendar file with the water change as a series. On iPhone and iPad it opens right away with "Add All", on a computer from the downloads. If you add it again after a change, Apple Calendar replaces the old series.
- **Calendar (CalDAV):** if you connect a calendar here (iCloud, Nextcloud, Fastmail, Synology or another CalDAV service; not Google or Outlook), **Add to calendar…** (web app) adds the entries there directly instead of creating a file; in the Mac app it is the third choice next to Reminders and Calendar in **Add…** and **Remind Me…**. The server then keeps them up to date itself, even when no device is on: change the water change interval and the series changes; delete or dissolve a tank and it disappears; a new correction of the same value replaces the old one. If you change one of these entries in the calendar, ReefVista overwrites it at its next own change. If you delete an entry in the calendar, it disappears in ReefVista too and is not created again. Use an **app password** (iCloud at appleid.apple.com, Nextcloud in Settings → Security); it is stored encrypted on the server, no app gets it back, and the downloaded backup does not contain the connection. **Disconnect** deletes the password and, if you like, the added entries.

## For all tanks
- **Test parameters:** switch values on and off, target range and scale per value, **↺ Default** for the defaults, and the rating of ICP values.
- **Product:** dosing step, your own recipes and deleted catalog products.
- **Own additives:** additives that are not in the catalog, also with your own recipe.
- **Maximum rise per day:** limits for calcium, KH, magnesium and salinity where the manufacturer gives none.
- **Salt profiles:** which values the calculators use (manufacturer data or measured) and deleted catalog salts.

## Server and data
- **Server addresses:** the address on the home network and the one from the internet; the Mac app takes them over.
- **Sign-in:** change the password. Afterwards all other devices are signed out.
- [Export and import](#help/exchange), [AI agents (MCP)](#help/mcp).
- **Backup:** whether and when the server backs up daily, with the list of backups. **Back up now** makes one right away (at most once a minute, the last 20 are kept). There you choose how many daily backups and backups by hand are kept, at least 7; the server removes the oldest at the next backup. Downloading gives you a copy without login data: no user, password, sessions or MCP keys. Deleting and restoring are done on the server itself on purpose.
- **Data:** the version of server and app. If you like, the server looks for new versions once a day (**Look for new versions**, off at first; it asks the list of versions on GitHub and sends nothing of yours). When it finds one, the overview and this place show it with a link to the release page and the steps for your installation; **Also report beta versions** includes betas. On a server installed with `install.sh` from the macOS or Linux archive, **Install now** installs the new version: the server downloads it, checks its signature, backs up your data and restarts; if the new version does not start, the previous one runs again. In the Home Assistant app, Home Assistant offers the updates itself.
- **Anonymous usage statistics:** Off by default. If you switch them on, the server sends a short report to the project about once a week and after every update: a random ID, the version, the kind of installation (Docker, Home Assistant app, macOS, Linux), the app language, the processor and, per area, only yes or no whether you use it (ICP analyses, ongoing dosing, own additives, salt notes, water tests, AI agents, several tanks). Never measured values, names, notes or addresses. **This is what is sent** shows the report exactly as it is sent. Switching them off deletes the ID; switching them on again makes a new one. Existing installations are asked once in the overview; without an answer the statistics stay off.

# Export and import {#exchange}
Under **Settings → Export and import** you save your values as a file or read values from other programs.

## Export
Choose the content (measurements, ICP analyses or both), the format (CSV, Excel, XML or JSON) and whether only this tank or all. **Create file** downloads the file. CSV holds only one table; XML and JSON hold everything.

## Import from a file
1. **Choose file …** and pick a file from ReefVista, from a lab or a table of your own.
2. The preview shows the recognised columns with their conversion, the number of measurements and notes. If the file names a tank, you choose which tank it goes into.
3. **Import**. Measurements that already exist are skipped.

ReefVista recognises column names in German, Italian and English and converts common units (e.g. KH in meq/l or ppm, µg/l). Save files in the old Excel format (.xls) or from Numbers as .xlsx or CSV first.

## Import from AquaCalculator
If you have used AquaCalculator so far, ReefVista takes over its measurements, ICP analyses, salts and dosing profiles. The database is only read; it consists of three files: `aCalc.sqlite`, `aCalc.sqlite-wal` and `aCalc.sqlite-shm`. On the Mac they are in the folder `~/Library/Containers/com.thallos.de.aCalcAbo/Data/Library/Application Support/AquaCalculator`. In the Finder the folder `com.thallos.de.aCalcAbo` shows up as just “AquaCalculator”; with ⌘⇧G and this path you get there directly. How you select them depends on the app:

- **Mac app:** click “Choose folder …”. The window already opens in the right folder; you only confirm it. The app takes the three files from it by itself.
- **Web app:** click “Choose files …” and select all three files together (holding ⌘). The browser does not know the folder: in the file window, open it with ⌘⇧G and paste the path above. Without `aCalc.sqlite-wal` the latest entries may be missing.

# AI agents (MCP) {#mcp}
ReefVista has an MCP server. With it, AI agents such as Claude can read your values and use the calculators, for example to interpret the history or work out a dose. They cannot change anything.

## Setting up
- The address is under **Settings → AI agents (MCP)**.
- Every agent needs a read key, on the home network as over the internet: **New read key …** creates one. It is shown only once; copy it right away. **Revoke** blocks it again.
- The example below the key shows the command for Claude Code.

## Claude Code
One command in the terminal is enough. Use the address under **Settings → AI agents (MCP)** instead of the example. On the home network:

```bash
claude mcp add --transport http reefvista http://server.local:8585/mcp --header "Authorization: Bearer rv_YOUR_KEY"
```

Over the internet address, with your read key:

```bash
claude mcp add --transport http reefvista https://reef.example.com/mcp --header "Authorization: Bearer rv_YOUR_KEY"
```

- With `--scope user` the entry applies to all projects, otherwise only to the current one.
- `claude mcp list` shows whether the connection works; in a session `/mcp` shows the tools.

## Claude Desktop
Claude Desktop only starts programs on your computer. The bridge to the server is the package `mcp-remote`; it needs Node.js. In Claude Desktop open **Settings → Developer → Edit Config** (file `claude_desktop_config.json`) and add the server.

On the home network, with your read key:

```json
{
  "mcpServers": {
    "reefvista": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "http://server.local:8585/mcp", "--allow-http", "--header", "Authorization:${REEFVISTA_AUTH}"],
      "env": { "REEFVISTA_AUTH": "Bearer rv_YOUR_KEY" }
    }
  }
}
```

Over the internet address, with your read key:

```json
{
  "mcpServers": {
    "reefvista": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "https://reef.example.com/mcp", "--header", "Authorization:${REEFVISTA_AUTH}"],
      "env": { "REEFVISTA_AUTH": "Bearer rv_YOUR_KEY" }
    }
  }
}
```

- If there is already an `mcpServers` section, add only the block `"reefvista": { … }`, with a comma after the previous entry.
- Then quit Claude Desktop completely (⌘Q) and open it again.
- A **custom connector** in the Claude settings does not fit: it runs through Anthropic's servers, cannot reach your home network and expects a sign-in with OAuth instead of a key.

## Home Assistant
The [ReefVista integration](https://github.com/reefvista/home-assistant-integration) shows the latest water values as sensors in Home Assistant. It reads through the same MCP server and needs a read key; best create one just for it.
- If ReefVista runs as the Home Assistant app, it shows up under **Settings → Devices & services** as **Discovered**, with the address filled in; the app's port does not need to be open.
- Otherwise enter the server's address, e.g. `http://server.local:8585`.

## Other agents
Any MCP client with the “Streamable HTTP” transport works: the address and the header `Authorization: Bearer rv_…`.

> The key is stored in plain text in the configuration. If you lose a device or pass the file on, revoke the key in ReefVista.

## What an agent can read
Tanks, overview, measurements, test parameters and target ranges, ICP analyses, salts and dosing products; plus the dosing and salt calculators and this help.

# Connection and devices {#connection}
All data lives on your ReefVista server. The apps show it.

## Web app
- Open your server's address in the browser.
- On iPhone and iPad: in Safari **Share → Add to Home Screen**. ReefVista then starts like an app.
- You sign in with your ReefVista user, at home as away. The sign-in lasts.

## Mac app
- In the settings window (⌘,) you choose the connection: **Automatic** uses the server directly at home and the internet address when you are away.
- Without a connection the app shows the last state. It keeps new measurements and test results and sends them at the next connection; the calculators keep working.
- If the server is newer than the app, it tells you; the new version is on the releases page.

## Linux
The Linux window shows your server's web app like the Mac app: directly at home, through the internet address when you are away.

# Frequently asked questions {#faq}

## I did not measure a value. Do I enter 0?
No, leave the field empty. 0 is a reading and counts in the history, the overview and the calculators.

## Why is a value gold or burgundy?
Gold means just outside your target range (up to a quarter of its width), burgundy clearly outside. You set the target range under **Settings → Test parameters**.

## Why does the dosing calculator spread the amount over several days?
Because the amount is above the manufacturer's daily maximum or your **Maximum rise per day**. The calculator never exceeds these limits: it spreads the amount and tells you so. More in the [dosing calculator](#help/dosing).

## Why does my home test differ from the ICP?
Often the two do not measure the same thing. For phosphate the lab measures all phosphorus, home tests only dissolved orthophosphate; the same goes for silicate. On top come the tolerances of home tests. That is why the [history](#help/history) shows total phosphate and silicon as separate series.

## Does a change apply on all devices?
Almost everything does: tanks, measurements, dosing, test parameters, salts and products are on the server. Only language, display size, timer sound and some views (e.g. bars or gauges) are kept by each device itself.

## A product is missing from the catalog. What can I do?
In the current dosing you enter it with **+ Own product**. If the calculator should use it, add it under **Settings → Own additives** with its effect per ml or g. The catalog holds manufacturer statements only.

## I deleted a catalog product or salt. How do I get it back?
Under **Settings → Product → Deleted catalog products** or **Settings → Salt profiles → Deleted catalog salts** with **Restore**.

## What does “unchecked” mean for a test?
The instructions have not yet been compared with the leaflet. The leaflet is always authoritative; you correct mistakes with **Edit**.

## How do I back up my data?
Everything is in one database on the server. The server can back it up every day; the installation guide explains how. Under **Settings → Backup** you see the backups, make one right away and download a copy, so it is not only on the server. Under **Settings → Export and import** you can also save your measurements and ICP analyses as a file.

## I forgot my password.
Whoever has access to the server sets a new one there: `reefserver user <name>`. Afterwards all devices are signed out.

## Does the Mac app work without a connection?
Yes. It shows the last state, the calculators keep working, and new measurements are sent at the next connection. More under [Connection and devices](#help/connection).

## A text is translated wrongly.
Italian and English are partly machine-translated. Please report the mistake and where it appears.

# What's new {#news}

What changed from version to version, the newest first. After an update the app points you to this page once.

## 2026.12.0 Beta 10

Before the final version we went through the whole code once more. This beta mainly corrects what we found.

> **Please check:** have you edited one of these test instructions or ticked it as checked: copper (Salifert, Hanna, JBL, Elos), iron (Red Sea, JBL), calcium or potassium by JBL? Then results since that moment were stored 20 to 1000 times too low. The conversion comes back by itself with this update, values already stored do not change: please correct them in the measurements.

- **Dosing calculator:** additives and corrections beside an ongoing dose stay within the manufacturer's daily maximum. “Daily dose from consumption” only uses measurements of the chosen value.
- **Preparing a solution:** small batches get the right amount of start water and exact grams (0.14 g instead of 0.1 g).
- **Salt calculator:** it takes over newer measurements again and recalculates right after a change of tank.
- **Several devices:** a test result no longer overwrites values you just entered on another device. A double tap no longer stores twice.
- **Export and import:** entries of the same minute are no longer lost, US dates are read consistently, NO₃-N and PO₄-P are converted.
- **Mac app:** the days of an additive correction can go into the calendar or Reminders too, and the Mac stays awake during a test timer.
- **Updates:** if a new version does not start or copying it is cut off, the previous one comes back with its database.
- Units such as drops appear in the app language everywhere; plus many smaller corrections.

## 2026.12.0 Beta 9

- **Dates in the Mac app:** the water change (as a series) and the days of a correction from the dosing calculator straight into Reminders (to tick off) or into a calendar of your choice; “Update…” replaces the series.
- **Dates in the web app:** “Add to calendar…” gives you a calendar file; on iPhone and iPad it opens right away with “Add All”.
- **Calendar over CalDAV:** in Settings you connect iCloud, Nextcloud, Fastmail or another CalDAV service. The server then adds the dates itself and keeps them up to date, even when no device is running.
- **Your own menu:** order and show or hide the sections per device – in the web app under Settings → Menu (on a computer also by dragging), in the Mac app by dragging and right-clicking in the sidebar. On the iPhone you choose the four sections of the bottom bar; the others are under “More sections”.
- **History** now also in the web app's sidebar.
- **Check for Updates** in the Mac app's app menu.
- Notices and tank switcher of the web app across the full width; an update by button restarts the server more reliably.

## 2026.12.0 Beta 8

- **Favourites in the dosing calculator:** the star next to the product marks favourites; they appear as a folder at the top of the picker, on every device.
- **Search in the product picker:** a search field in the web app's menu, “Search …” or ⌘F in the Mac app.
- The calculator remembers the **form per product**, and the **fresh water** values follow the water-change salt (one decimal). Product names come without the form.
- **Dissolve a tank:** a tank that no longer exists is marked with the day it was dissolved. It stays readable, comes last in the picker and no longer changes; history and charts end on that day.
- **Compare two values in the history:** fixed pairs or free choice, each value on its own axis with its target range, or both as position in their target range.
- **What's new** like this page, with a notice after every update, and links to reefvista.com and the source code.
- **New version at the top of the app:** when the update check finds a newer version, it shows above the content – with “Install now” where your server can update itself.
- Values you enter on another device appear as soon as you come back to the app.

## 2026.12.0 Beta 7

- **Tidier settings:** every section can be opened and closed.
- **Ongoing dosing:** the products stand out in the overview; a click opens the dosing in the settings.
- **Backups:** how many daily and manual backups are kept is now set in the app (at least 7).
- **Water tests:** eleven Elos test kits added; six Salifert instructions checked against the printed leaflets.
- **Voluntary anonymous usage statistics:** off by default; when switched on, the server reports about once a week only which areas are used – never measured values, names or addresses.
- **Home Assistant:** the add-on is now called an “app” there and installs with one click.

## 2026.12.0 Beta 6

- **New versions:** a voluntary update check (off by default) tells you when a newer version is out.
- **Install now:** a server installed with `install.sh` updates right from the app; it backs up the database first and goes back when the new version does not start.
- **Signed releases:** every file of a release is signed; the server checks the signature before an update.
- The version shows its beta stage in the web app and the Mac app.
- ATI analyses link to your account page instead of the share link.

## 2026.12.0 Beta 5

- **ICP analyses in the measurement list:** analyses appear between the measurements and can be compared with your home tests.
- ICP analyses can be linked to one of your measurements by hand.
- **ATI lab:** analyses from ATI can be imported.
- The Home Assistant app has its own repository and announces itself to the ReefVista integration.

## 2026.12.0 Beta 4

The first public beta: water values with history and target ranges, ICP analyses, dosing calculator for calcium, magnesium and KH, additives, salt calculator, water tests step by step, export and import, help and MCP access for AI agents – as a web app, Mac app, Docker image and Home Assistant app.

Older versions and all technical changes are in the [list of releases on GitHub](https://github.com/reefvista/reefvista/releases).
