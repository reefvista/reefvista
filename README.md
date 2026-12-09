<p align="center">
  <img src="ReefVista/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="ReefVista" width="128" height="128">
</p>

<h1 align="center">ReefVista</h1>

<p align="center"><strong>Water values, history and dosing for the marine reef aquarium</strong></p>

<p align="center"><b>English</b> · <a href="README.de.md">Deutsch</a> · <a href="README.it.md">Italiano</a></p>

ReefVista is a tool for a marine reef aquarium: record water values, see their history against target ranges, and calculate how
much calcium, magnesium and KH (alkalinity) supplement or salt to dose. It consists of a small server for a Mac on the home network,
a web app for any browser (iPhone and iPad via “Add to Home Screen”), a native Mac app and a desktop app for Linux. The server also
runs on Linux, as a Docker container (NAS, Raspberry Pi) and as a [Home Assistant add-on](https://github.com/reefvista/home-assistant-addon). The user interface is available in German,
Italian and English.

> **Public beta:** ReefVista 2026.12.0 is a public beta (pre-release). It is in daily use, but details may still change before the
> release at the end of December. Please report problems or wishes as an [issue](https://github.com/reefvista/reefvista/issues).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-en-dark-light.png">
    <img src="docs/images/hero-en-light-light.png" alt="ReefVista as a Mac app and on the iPhone" width="900">
  </picture>
</p>

<details>
<summary>☾ Show the app in dark mode</summary>
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-en-dark-dark.png">
    <img src="docs/images/hero-en-light-dark.png" alt="ReefVista as a Mac app and on the iPhone, dark mode" width="900">
  </picture>
</p>
</details>

<p align="center">The picture shows invented demo data. <a href="docs/screenshots.md">More screenshots</a></p>

## Features

- **Water values:** measurements with date and time (calcium, magnesium, KH, potassium, nitrate, phosphate, temperature, density or
  salinity, pH and further home-test values), overview with gauges and trend, history charts with target range, several tanks.
- **ICP analyses:** import of shared lab analyses (Fauna Marin, Tropic Marin, ATI) with all elements and ideal ranges; where a lab gives none, your target ranges from the test parameters apply (every ICP element is one, with defaults from natural seawater and the lab ranges), and the analysis says so. A setting decides which range rates ICP values everywhere: the lab's ideal range (default) or your target range.
- **Dosing calculator:** correction from the measured value to the target and daily dose from consumption, within the manufacturer's
  daily limits; built-in products, pure chemicals for the Balling method and a catalogue of dosing systems from manufacturer
  statements, each with sources. Own additives with a mixing recipe; as an example a new installation includes a home-made carbon
  source (vodka and vinegar essence, acting like Red Sea NO3:PO4-X).
- **Salt calculator:** mixing fresh salt water and correcting the salinity, density ↔ salinity depending on temperature; salt
  catalogue with manufacturer statements.
- **Water tests:** step-by-step instructions for common test kits with timer, pictograms and taking over the result.
- **Export and import:** measurements and ICP analyses as Excel, CSV, XML or JSON; import also from other apps' files, with
  automatic column recognition and a preview.
- **Import from AquaCalculator:** optional, from a copy of its database; AquaCalculator itself is never changed.
- **MCP server:** read-only access for AI agents such as Claude (data and calculators), with a revocable read key,
  at home as from outside.

## Documentation

- [Installing the server, the apps and the MCP server](docs/installation.md)

## Structure

| Folder | Content |
|---|---|
| `ReefCore/` | Swift package with all calculation logic (chemistry, density, dosing, salt, tank volume) and its tests |
| `Server/` | Swift package `reefserver` (Hummingbird, SQLite): JSON API, MCP server, AquaCalculator import; `Public/` holds the web app (HTML/CSS/JS without a build step), `Data/` the catalogues |
| `ReefVista/` | Mac app (SwiftUI, Swift Charts) – a client of the JSON API |
| `Config/` | build settings of the Mac app; personal values go into `Config/Local.xcconfig` (template `*.example`) |
| `Linux/` | Linux desktop app (GTK 4, libadwaita, WebKitGTK; shows the server's web app in its own window) and install scripts for the app and the server (systemd user service) |
| `Ops/` | deployment: `deploy.sh`, LaunchAgent and (optional) Apache templates, backup script; personal values go into `Ops/local.env` |

Tests: `cd ReefCore && swift test` and `cd Server && swift test`.

## Contributing

Contributions are welcome – from a corrected translation or a new test instruction to code. See [CONTRIBUTING.md](CONTRIBUTING.md).
Questions, ideas and your own setup: [Discussions](https://github.com/reefvista/reefvista/discussions) (English, German or Italian).
The first pull request needs a short [contributor license agreement](CLA.md): it allows a paid app for Apple platforms next to
the free version, which stays free under the GPL for good.

## Support

ReefVista is free, without ads and without tracking. The anonymous usage statistics are off by default and are sent only if you
switch them on: once a week a random ID, the version, the kind of installation, language, processor and yes/no per area in use,
never your values ([what is stored](https://reefvista.com/privacy.html#usage-statistics)). If ReefVista helps you with your reef, you can support its development on
[Ko-fi](https://ko-fi.com/reefvista) – thank you!

## License

ReefVista is free software under the GNU General Public License, version 3 or (at your option) any later version
(GPL-3.0-or-later) – see [LICENSE](LICENSE). This also applies to the catalogs and texts in `Server/Data` (salts, dosing
systems, additives, test instructions) and to the help. It comes without any warranty. The name “ReefVista” and the app icon are not covered
by the license.
