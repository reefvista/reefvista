<p align="center"><img src="images/reefvista.png" alt="ReefVista" width="128" height="128"></p>

<h1 align="center">App ReefVista per Home Assistant</h1>

<p align="center"><a href="README.md">English</a> · <a href="README.de.md">Deutsch</a> · <b>Italiano</b></p>

<p align="center"><a href="https://my.home-assistant.io/redirect/supervisor_app/?app=4d7c3219_reefvista&repository_url=https%3A%2F%2Fgithub.com%2Freefvista%2Fhome-assistant-addon"><img src="https://my.home-assistant.io/badges/supervisor_app.svg" alt="Aggiungi il repository al mio Home Assistant"></a></p>

[ReefVista](https://github.com/reefvista/reefvista) registra i valori dell'acqua di un acquario marino di barriera, ne mostra
l'andamento rispetto agli intervalli obiettivo e calcola il dosaggio di calcio, magnesio e KH e il sale. Questo repository contiene
l'app per Home Assistant: il server ReefVista con la sua web app, aperto dalla barra laterale di Home Assistant senza un secondo
accesso. I dati restano sul tuo computer Home Assistant e fanno parte dei suoi backup. Interfaccia in italiano, tedesco e inglese.

## Installazione

1. Clicca il pulsante in alto – oppure aggiungi `https://github.com/reefvista/home-assistant-addon` in
   **Impostazioni → Applicazioni → Installa app → ⋮ → Archivi digitali**.
2. Installa **ReefVista**, avvialo e attiva **Mostra nella barra laterale**.
3. Apri ReefVista dalla barra laterale e crea l'utente al primo avvio.

I valori dell'acqua come sensori in Home Assistant li mostra l'[integrazione ReefVista](https://github.com/reefvista/home-assistant-integration)
(tramite HACS). L'app si annuncia all'integrazione: compare in **Impostazioni → Dispositivi e servizi** come **Rilevato**, con
l'indirizzo già inserito.

Altro nella documentazione dell'app: [reefvista/DOCS.md](reefvista/DOCS.md) (in inglese, visibile anche in Home Assistant).

## Beta pubblica

ReefVista 2026.12.0 è una beta pubblica. Segnala problemi o desideri nel
[repository di ReefVista](https://github.com/reefvista/reefvista/issues).

## Questo repository

Viene generato a ogni rilascio dalla cartella `homeassistant/` del [repository di ReefVista](https://github.com/reefvista/reefvista)
– le modifiche vanno fatte lì. Licenza: GPL-3.0-or-later.
