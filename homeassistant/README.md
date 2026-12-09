<p align="center"><img src="images/reefvista.png" alt="ReefVista" width="128" height="128"></p>

<h1 align="center">ReefVista app for Home Assistant</h1>

<p align="center"><b>English</b> · <a href="README.de.md">Deutsch</a> · <a href="README.it.md">Italiano</a></p>

<p align="center"><a href="https://my.home-assistant.io/redirect/supervisor_app/?app=4d7c3219_reefvista&repository_url=https%3A%2F%2Fgithub.com%2Freefvista%2Fhome-assistant-addon"><img src="https://my.home-assistant.io/badges/supervisor_app.svg" alt="Add the repository to my Home Assistant"></a></p>

[ReefVista](https://github.com/reefvista/reefvista) records the water values of a marine reef aquarium, shows their history against
target ranges and calculates calcium, magnesium and KH dosing and salt. This repository holds the Home Assistant app: the
ReefVista server with its web app, opened from the Home Assistant sidebar without a second login. The data stays on your Home
Assistant machine and is part of its backups. Interface in English, German and Italian.

## Install

1. Click the button above – or add `https://github.com/reefvista/home-assistant-addon` under
   **Settings → Apps → Install app → ⋮ → Repositories**.
2. Install **ReefVista**, start it and turn on **Show in sidebar**.
3. Open ReefVista from the sidebar and create the user on the first start.

The water values as sensors in Home Assistant come with the [ReefVista integration](https://github.com/reefvista/home-assistant-integration)
(through HACS). The app announces itself to it: it shows up under **Settings → Devices & services** as **Discovered**, with the
address already filled in.

More in the app's documentation: [reefvista/DOCS.md](reefvista/DOCS.md) (also shown in Home Assistant).

## Public beta

ReefVista 2026.12.0 is a public beta. Please report problems or wishes in the
[ReefVista repository](https://github.com/reefvista/reefvista/issues).

## About this repository

It is generated from the folder `homeassistant/` of the [ReefVista repository](https://github.com/reefvista/reefvista) at every
release – changes go there. License: GPL-3.0-or-later.
