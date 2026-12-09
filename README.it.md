<p align="center">
  <img src="ReefVista/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="ReefVista" width="128" height="128">
</p>

<h1 align="center">ReefVista</h1>

<p align="center"><strong>Valori dell'acqua, andamento e dosaggio per l'acquario marino di barriera</strong></p>

<p align="center"><a href="README.md">English</a> · <a href="README.de.md">Deutsch</a> · <b>Italiano</b></p>

ReefVista è uno strumento per un acquario marino di barriera: registrare i valori dell'acqua, vederne l'andamento rispetto agli
intervalli obiettivo e calcolare quanto prodotto per calcio, magnesio e KH o quanto sale dosare. È composto da un piccolo server per
un Mac nella rete di casa, da una web app per qualsiasi browser (iPhone e iPad tramite «Aggiungi alla schermata Home») da un'app
nativa per Mac e da un'app desktop per Linux; il server funziona anche su Linux, come container Docker (NAS, Raspberry Pi) e come [add-on di Home Assistant](https://github.com/reefvista/home-assistant-addon). L'interfaccia è disponibile in tedesco, italiano e inglese.

> **Beta pubblica:** ReefVista 2026.12.0 è una beta pubblica (versione preliminare). È in uso ogni giorno, ma fino al rilascio di
> fine dicembre alcuni dettagli possono ancora cambiare. Segnala problemi o desideri come [issue](https://github.com/reefvista/reefvista/issues).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-it-dark-light.png">
    <img src="docs/images/hero-it-light-light.png" alt="ReefVista come app per Mac e su iPhone" width="900">
  </picture>
</p>

<details>
<summary>☾ Mostra l'app in modalità scura</summary>
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-it-dark-dark.png">
    <img src="docs/images/hero-it-light-dark.png" alt="ReefVista come app per Mac e su iPhone, modalità scura" width="900">
  </picture>
</p>
</details>

<p align="center">L'immagine mostra dati di esempio inventati. <a href="docs/screenshots.it.md">Altre schermate</a></p>

## Funzioni

- **Valori dell'acqua:** misurazioni con data e ora (calcio, magnesio, KH, potassio, nitrato, fosfato, temperatura, densità o
  salinità, pH e altri valori dei test casalinghi), panoramica con indicatori e tendenza, grafici dell'andamento con intervallo
  obiettivo, più vasche.
- **Analisi ICP:** importazione di analisi di laboratorio condivise (Fauna Marin, Tropic Marin, ATI) con tutti gli elementi e gli
  intervalli ideali; dove un laboratorio non li indica, valgono i tuoi intervalli obiettivo dei parametri dei test (ogni
  elemento ICP è uno di essi, con valori predefiniti secondo l'acqua di mare naturale e gli intervalli dei laboratori), con indicazione.
  Un'impostazione stabilisce quale intervallo valuta ovunque i valori ICP: l'intervallo ideale del laboratorio (predefinito) o il tuo
  intervallo obiettivo.
- **Calcolatore di dosaggio:** correzione dal valore misurato all'obiettivo e dose giornaliera dal consumo, entro i limiti giornalieri
  dei produttori; prodotti integrati, sostanze chimiche pure per il metodo Balling e un catalogo di sistemi di dosaggio dai dati dei
  produttori, ognuno con le fonti. Prodotti propri con ricetta di preparazione; come esempio una nuova installazione include una fonte
  di carbonio da preparare in casa (vodka ed essenza di aceto, agisce come Red Sea NO3:PO4-X).
- **Calcolatore del sale:** preparare acqua salata nuova e correggere la salinità, densità ↔ salinità in funzione della temperatura;
  catalogo di sali con i dati dei produttori.
- **Test dell'acqua:** istruzioni passo passo per i test kit più diffusi con timer, pittogrammi e trasferimento del risultato.
- **Esportazione e importazione:** misurazioni e analisi ICP come Excel, CSV, XML o JSON; importazione anche da file di altre
  app, con riconoscimento automatico delle colonne e anteprima.
- **Importazione da AquaCalculator:** a scelta, da una copia del suo database; AquaCalculator non viene mai modificato.
- **Server MCP:** accesso in sola lettura per agenti IA come Claude (dati e calcolatori), con una chiave di lettura
  revocabile, a casa come dall'esterno.

## Documentazione

- [Installazione di server, app e server MCP](docs/installation.it.md)

## Struttura

| Cartella | Contenuto |
|---|---|
| `ReefCore/` | pacchetto Swift con tutta la logica di calcolo (chimica, densità, dosaggio, sale, volume della vasca) e i relativi test |
| `Server/` | pacchetto Swift `reefserver` (Hummingbird, SQLite): API JSON, server MCP, importazione da AquaCalculator; in `Public/` la web app (HTML/CSS/JS senza fase di build), in `Data/` i cataloghi |
| `ReefVista/` | app per Mac (SwiftUI, Swift Charts) – un client dell'API JSON |
| `Config/` | impostazioni di compilazione dell'app per Mac; i valori personali vanno in `Config/Local.xcconfig` (modello `*.example`) |
| `Linux/` | app desktop per Linux (GTK 4, libadwaita, WebKitGTK; mostra la web app del server in una finestra propria) e script di installazione per app e server (servizio utente systemd) |
| `Ops/` | distribuzione: `deploy.sh`, modelli per LaunchAgent e (facoltativo) Apache, script di backup; i valori personali vanno in `Ops/local.env` |

Test: `cd ReefCore && swift test` e `cd Server && swift test`.

## Contribuire

I contributi sono benvenuti – da una traduzione migliorata o una nuova istruzione di test fino al codice. Vedi [CONTRIBUTING.md](CONTRIBUTING.md) (in inglese).
Domande, idee e la tua configurazione: [Discussions](https://github.com/reefvista/reefvista/discussions) (anche in italiano).
Per la prima pull request firmi un breve [accordo di licenza per i contributori](CLA.md) (CLA, in inglese): permette un'app a pagamento
per i dispositivi Apple accanto alla versione libera, che resta per sempre libera sotto la GPL.

## Sostieni il progetto

ReefVista è gratuito, senza pubblicità e senza tracciamento. Le statistiche d'uso anonime sono disattivate di fabbrica e vengono
inviate solo se le attivi: una volta alla settimana un identificativo casuale, la versione, il tipo di installazione, lingua,
processore e sì o no per ogni area usata, mai i tuoi valori ([cosa viene salvato](https://reefvista.com/privacy.html#usage-statistics), in inglese). Se ti aiuta con il tuo
acquario di barriera, puoi sostenerne lo sviluppo su [Ko-fi](https://ko-fi.com/reefvista) – grazie!

## Licenza

ReefVista è software libero rilasciato con la GNU General Public License, versione 3 o (a tua scelta) qualsiasi versione
successiva (GPL-3.0-or-later) – vedi [LICENSE](LICENSE). Vale anche per i cataloghi e i testi in `Server/Data` (sali, sistemi di
dosaggio, additivi, istruzioni dei test) e per la guida. È fornito senza alcuna garanzia. Il nome «ReefVista» e l'icona dell'app
non sono coperti dalla licenza.
