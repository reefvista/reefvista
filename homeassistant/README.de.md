<p align="center"><img src="images/reefvista.png" alt="ReefVista" width="128" height="128"></p>

<h1 align="center">ReefVista-Add-on für Home Assistant</h1>

<p align="center"><a href="README.md">English</a> · <b>Deutsch</b> · <a href="README.it.md">Italiano</a></p>

<p align="center"><a href="https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Freefvista%2Fhome-assistant-addon"><img src="https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg" alt="Repository zu meinem Home Assistant hinzufügen"></a></p>

[ReefVista](https://github.com/reefvista/reefvista) erfasst die Wasserwerte eines Meerwasser-Riffaquariums, zeigt ihren Verlauf mit
Zielbereichen und berechnet die Dosierung von Calcium, Magnesium und KH sowie Salz. Dieses Repository enthält das Add-on für Home
Assistant: den ReefVista-Server mit seiner Web-App, geöffnet aus der Seitenleiste von Home Assistant ohne zweite Anmeldung. Die Daten
bleiben auf deinem Home-Assistant-Rechner und sind Teil seiner Sicherungen. Oberfläche auf Deutsch, Italienisch und Englisch.

## Installieren

1. Klick auf den Knopf oben – oder trag `https://github.com/reefvista/home-assistant-addon` unter
   **Einstellungen → Add-ons → Add-on-Store → ⋮ → Repositorys** ein.
2. Installiere **ReefVista**, starte es und schalte **In Seitenleiste anzeigen** ein.
3. Öffne ReefVista aus der Seitenleiste und lege beim ersten Start den Benutzer an.

Die Wasserwerte als Sensoren in Home Assistant zeigt die [ReefVista-Integration](https://github.com/reefvista/home-assistant-integration)
(über HACS). Das Add-on meldet sich bei ihr: Sie erscheint unter **Einstellungen → Geräte & Dienste** als **Gefunden**, die Adresse ist
schon eingetragen.

Mehr in der Doku des Add-ons: [reefvista/DOCS.md](reefvista/DOCS.md) (auf Englisch, auch in Home Assistant zu sehen).

## Öffentliche Beta

ReefVista 2026.12.0 ist eine öffentliche Beta. Probleme oder Wünsche meldest du bitte im
[ReefVista-Repository](https://github.com/reefvista/reefvista/issues).

## Über dieses Repository

Es wird bei jedem Release aus dem Ordner `homeassistant/` des [ReefVista-Repositorys](https://github.com/reefvista/reefvista)
erzeugt – Änderungen gehören dorthin. Lizenz: GPL-3.0-or-later.
