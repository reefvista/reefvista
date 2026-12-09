<p align="center">
  <img src="ReefVista/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="ReefVista" width="128" height="128">
</p>

<h1 align="center">ReefVista</h1>

<p align="center"><strong>Wasserwerte, Verlauf und Dosierung für das Meerwasser-Riffaquarium</strong></p>

<p align="center"><a href="README.md">English</a> · <b>Deutsch</b> · <a href="README.it.md">Italiano</a></p>

ReefVista ist ein Werkzeug für ein Meerwasser-Riffaquarium: Wasserwerte erfassen, ihren Verlauf mit Zielbereichen sehen und
berechnen, wie viel Calcium-, Magnesium- und KH-Mittel oder Salz zu dosieren ist. Es besteht aus einem kleinen Server für einen Mac
im Heimnetz, einer Web-App für jeden Browser (iPhone und iPad über „Zum Home-Bildschirm“) einer nativen Mac-App und einer Desktop-App für Linux;
der Server läuft auch unter Linux, als Docker-Container (NAS, Raspberry Pi) und als [Home-Assistant-Add-on](https://github.com/reefvista/home-assistant-addon). Die Oberfläche gibt es auf Deutsch, Italienisch und Englisch.

> **Öffentliche Beta:** ReefVista 2026.12.0 ist eine öffentliche Beta (Vorabversion). Es ist täglich im Einsatz, bis zum Release
> Ende Dezember kann sich aber noch einiges ändern. Probleme oder Wünsche meldest du bitte als [Issue](https://github.com/reefvista/reefvista/issues).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-de-dark-light.png">
    <img src="docs/images/hero-de-light-light.png" alt="ReefVista als Mac-App und auf dem iPhone" width="900">
  </picture>
</p>

<details>
<summary>☾ App im Dark Mode zeigen</summary>
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-de-dark-dark.png">
    <img src="docs/images/hero-de-light-dark.png" alt="ReefVista als Mac-App und auf dem iPhone, Dark Mode" width="900">
  </picture>
</p>
</details>

<p align="center">Das Bild zeigt erfundene Beispieldaten. <a href="docs/screenshots.de.md">Weitere Bildschirmfotos</a></p>

## Funktionen

- **Wasserwerte:** Messungen mit Datum und Uhrzeit (Calcium, Magnesium, KH, Kalium, Nitrat, Phosphat, Temperatur, Dichte oder
  Salinität, pH und weitere Heimtest-Werte), Übersicht mit Gauges und Trend, Verlaufsdiagramme mit Zielbereich, mehrere Becken.
- **ICP-Analysen:** Import geteilter Laboranalysen (Fauna Marin, Tropic Marin, ATI) mit allen Elementen und Idealbereichen; wo ein Labor keine nennt, gelten deine Zielbereiche aus den Testparametern (jedes ICP-Element ist einer, Vorgaben nach natürlichem Meerwasser und den Laborbereichen), mit Hinweis. Eine Einstellung legt fest, welcher Bereich ICP-Werte überall bewertet: der Idealbereich des Labors (Vorgabe) oder dein Zielbereich.
- **Dosierrechner:** Korrektur vom Messwert zum Ziel und Tagesdosis aus dem Verbrauch, innerhalb der Tageshöchstmengen der Hersteller;
  eingebaute Mittel, reine Chemikalien für die Balling-Methode und ein Katalog von Dosiersystemen aus Herstellerangaben, jeweils mit
  Quellen. Eigene Mittel mit Ansatzrezept; als Beispiel bringt eine neue Installation eine selbst angesetzte Kohlenstoffquelle
  (Wodka und Essigessenz, wirkt wie Red Sea NO3:PO4-X) mit.
- **Salzrechner:** Frischwasser ansetzen und Salinität korrigieren, Dichte ↔ Salinität temperaturabhängig; Salzkatalog mit
  Herstellerangaben.
- **Wassertests:** Schritt-für-Schritt-Anleitungen für gängige Testkits mit Timer, Piktogrammen und Übernahme des Ergebnisses.
- **Export und Import:** Messungen und ICP-Analysen als Excel, CSV, XML oder JSON; Import auch aus Dateien anderer Apps, mit
  automatischer Spaltenerkennung und Vorschau.
- **Import aus AquaCalculator:** auf Wunsch, aus einer Kopie seiner Datenbank; AquaCalculator selbst wird nie verändert.
- **MCP-Server:** lesender Zugang für KI-Agenten wie Claude (Daten und Rechner), mit einem zurücknehmbaren
  Lese-Schlüssel, zu Hause wie von außen.

## Dokumentation

- [Installation von Server, Apps und MCP-Server](docs/installation.de.md)

## Aufbau

| Ordner | Inhalt |
|---|---|
| `ReefCore/` | Swift-Paket mit der gesamten Rechenlogik (Chemie, Dichte, Dosierung, Salz, Beckenvolumen) und ihren Tests |
| `Server/` | Swift-Paket `reefserver` (Hummingbird, SQLite): JSON-API, MCP-Server, AquaCalculator-Import; in `Public/` die Web-App (HTML/CSS/JS ohne Build-Schritt), in `Data/` die Kataloge |
| `ReefVista/` | Mac-App (SwiftUI, Swift Charts) – ein Client der JSON-API |
| `Config/` | Build-Einstellungen der Mac-App; persönliche Werte gehören in `Config/Local.xcconfig` (Vorlage `*.example`) |
| `Linux/` | Desktop-App für Linux (GTK 4, libadwaita, WebKitGTK; zeigt die Web-App des Servers im eigenen Fenster) und Installationsskripte für App und Server (systemd-Benutzerdienst) |
| `Ops/` | Ausrollen: `deploy.sh`, Vorlagen für LaunchAgent und (optional) Apache, Backup-Skript; persönliche Werte gehören in `Ops/local.env` |

Tests: `cd ReefCore && swift test` und `cd Server && swift test`.

## Mitmachen

Beiträge sind willkommen – von einer verbesserten Übersetzung oder einer neuen Testanleitung bis zu Code. Siehe [CONTRIBUTING.md](CONTRIBUTING.md) (auf Englisch).
Fragen, Ideen und dein eigener Aufbau: [Discussions](https://github.com/reefvista/reefvista/discussions) (gern auf Deutsch).
Für den ersten Pull Request unterschreibst du eine kurze [Beitragsvereinbarung](CLA.md) (CLA, auf Englisch): Sie erlaubt eine bezahlte
App für Apple-Geräte neben der freien Variante, die für immer frei unter der GPL bleibt.

## Unterstützen

ReefVista ist kostenlos, ohne Werbung und ohne Tracking. Die anonyme Nutzungsstatistik ist ab Werk aus und wird nur gesendet, wenn du
sie einschaltest: einmal pro Woche eine Zufallskennung, die Version, die Installationsart, Sprache, Prozessor und je Bereich ja oder
nein, nie deine Werte ([was gespeichert wird](https://reefvista.com/privacy.html#usage-statistics), englisch). Wenn dir die App bei deinem Riff hilft, kannst du die Entwicklung auf
[Ko-fi](https://ko-fi.com/reefvista) unterstützen – danke!

## Lizenz

ReefVista ist freie Software unter der GNU General Public License, Version 3 oder (nach deiner Wahl) jeder späteren Version
(GPL-3.0-or-later) – siehe [LICENSE](LICENSE). Das gilt auch für die Kataloge und Texte in `Server/Data` (Salze, Dosiersysteme,
Zusatzmittel, Testanleitungen) und für die Hilfe. Sie kommt ohne jede Gewährleistung. Der Name „ReefVista“ und das App-Symbol
fallen nicht unter die Lizenz.
