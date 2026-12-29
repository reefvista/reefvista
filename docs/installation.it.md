[English](installation.md) · [Deutsch](installation.de.md) · **Italiano**

# ReefVista – installazione di server, app e server MCP

Sostituisci i valori di esempio (`my-server`, `server.local`, `reef.example.com`, `com.example.ReefVista` …) con i tuoi.

## 1. Panoramica

| Parte | Cosa | Dove |
|---|---|---|
| **Server** `reefserver` | programma Swift (Hummingbird): database SQLite, API JSON, web app, server MCP | un Mac nella rete di casa, porta 8585 |
| **Web app** | HTML/CSS/JS, fornita dal server | qualsiasi browser; su iPhone/iPad «Aggiungi alla schermata Home» |
| **App per Mac** `ReefVista.app` | client SwiftUI dell'API JSON, continua a calcolare anche offline | `/Applications` |
| **App per Linux** | finestra GNOME attorno alla web app (GTK 4, WebKitGTK), vedi 8 | desktop Linux |
| **Immagine Docker** | il server come container per NAS, Raspberry Pi o qualsiasi server, vedi 9 | Docker, Docker Desktop |
| **Server MCP** | accesso in sola lettura per agenti IA su `/mcp` | incluso nel server, nessun servizio separato |

Configurazione tipica: il server gira in modo permanente su un Mac nella rete di casa (ad es. un Mac mini). Viene compilato su un
Mac di sviluppo e copiato sul server via SSH. Facoltativamente un reverse proxy con HTTPS (ad es. Apache, nginx, Caddy) lo rende raggiungibile dall'esterno.

## 2. Requisiti

- macOS 26 sul Mac di sviluppo e sul server.
- Xcode 27 (con Swift) sul Mac di sviluppo. Il server non ha bisogno di Xcode; vi si copia il programma già compilato.
- Accesso SSH dal Mac di sviluppo al server con chiave (senza richiesta di password), più `rsync` (incluso in macOS).
- Solo per l'accesso dall'esterno: un reverse proxy con certificato HTTPS (a scelta, vedi 3.4) e un nome DNS.
- Server su un Mac senza Xcode né SSH: archivio pronto, vedi 3.9.
- Linux invece di macOS: vedi 8.
- Solo per Claude Desktop: Node.js (per `npx mcp-remote`, vedi 6.4).

## 3. Server

### 3.1 Provarlo in locale

```bash
cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/test.sqlite --web Public --data Data
```

Poi apri `http://127.0.0.1:8586` nel browser. Un nuovo database parte con una vasca («La mia vasca», 100 l), un catalogo di sali,
un catalogo di sistemi di dosaggio (dati dei produttori) e istruzioni passo passo per i test dell'acqua – senza misurazioni.

Riga di comando di `reefserver`:

| Comando | Scopo |
|---|---|
| `reefserver serve [--host 0.0.0.0] [--port 8585] [--db PERCORSO] [--web CARTELLA] [--data CARTELLA] [--backup-dir CARTELLA]` | Avvia il server. Valori predefiniti: database `~/Library/Application Support/ReefVista/reefvista.sqlite`, web app e cataloghi da `Public/` e `Data/` accanto al programma. Tutte le opzioni: 3.5. |
| `reefserver user NOME [--db PERCORSO]` | Crea un utente o imposta una nuova password per l'accesso (chiude tutte le sessioni dell'utente). Il primo account nasce di solito nella prima configurazione (3.3), su un server in Internet con questo comando. |
| `reefserver import [--output seed.json] [--copy CARTELLA] [--tank NOME]` | Converte un database di AquaCalculator (copia) in un file seed (metodo più vecchio, vedi 3.6). |
| `reefserver load seed.json [--db PERCORSO]` | Carica un file seed. |
| `reefserver backup [--db PERCORSO] [--to CARTELLA] [--keep 30]` | Esegue subito un backup del database (3.5). |
| `reefserver verify FILE` | Verifica la firma di un file di release scaricato (3.9). |
| `reefserver version` | Mostra la versione del server e la sua versione dell'API. |

### 3.2 Distribuire sul server

1. Nella cartella del progetto crea `Ops/local.env` dal modello (il file è escluso da Git):

   ```bash
   cp Ops/local.env.example Ops/local.env
   ```

   | Chiave | Significato | Esempio |
   |---|---|---|
   | `HOST` | nome SSH del server | `my-server` |
   | `LABEL` | nome del LaunchAgent (backup manuale: `<LABEL>-backup-manual`); vuoto = `com.reefvista.server` | `com.reefvista.server` |
   | `BACKUP_DIR` | cartella di backup sul server (`$HOME` viene risolto lì) | `'$HOME/Library/Application Support/ReefVista/backups'` |
   | `PROXY` | accesso dall'esterno: `none` (predefinito, nessun proxy o uno tuo, vedi 3.4) oppure `apache` (lo script crea un vhost di Apache) | `none` |
   | `DOMAIN` | nome HTTPS dall'esterno: con `PROXY=apache` il nome del vhost; il server lo accetta sempre come nome host consentito (per ogni proxy che passa il nome, vedi 3.4) | `reef.example.com` |
   | `APACHE_INCLUDES` | solo con `PROXY=apache`: file include per il vhost (impostazioni di proxy e SSL), separati da spazi | `/private/etc/apache2/other/ssl.inc` |

2. Distribuisci:

   ```bash
   Ops/deploy.sh
   ```

   Lo script compila `reefserver` in versione release e copia il programma, `Public/` (web app) e `Data/` (cataloghi) in
   `~/.local/opt/reefvista/` sul server. Dai modelli crea i LaunchAgent
   (`~/Library/LaunchAgents/<LABEL>.plist` e `<LABEL>-backup-manual.plist`), con `PROXY=apache` anche il vhost di Apache, riavvia il
   servizio e controlla `http://127.0.0.1:8585/api/health`. Alla fine compare `ok — reefserver running`. Se `LABEL` è cambiato,
   lo script rimuove il servizio ReefVista con il vecchio nome, così due server non si contendono la porta 8585.

3. **Fai un backup prima di ogni nuova distribuzione.** Il database resta al suo posto, ma una modifica dello schema all'avvio non si
   può annullare:

   ```bash
   ssh my-server 'launchctl kickstart gui/$(id -u)/com.reefvista.server-backup-manual'
   ```

Il servizio gira come LaunchAgent dell'utente connesso (`KeepAlive`, riparte dopo un arresto anomalo o un riavvio):
`~/.local/opt/reefvista/reefserver serve --host 0.0.0.0 --port 8585`, registri in `~/Library/Logs/ReefVista/server.log` e
`server.err.log`. Riavvio:

```bash
ssh my-server 'launchctl kickstart -k gui/$(id -u)/com.reefvista.server'
```

### 3.3 Prima configurazione

Un nuovo server non ha né utenti né indirizzi. La prima volta che si apre la web app nella rete di casa (ad es.
`http://server.local:8585`) compare la prima configurazione:

- **Utente e password** (almeno 10 caratteri) – l'account per l'accesso, nella rete di casa come tramite l'indirizzo internet.
- **Indirizzo nella rete di casa** – precompilato con l'indirizzo in uso.
- **Indirizzo internet** (facoltativo) – solo se il server è raggiungibile dall'esterno tramite un proxy HTTPS (3.4).
- **Statistiche d'uso anonime** (facoltative, solo se spuntate) – una volta alla settimana un identificativo casuale, versione, tipo di
  installazione, lingua dell'app, processore e sì o no per ogni area usata vanno a `stats.reefvista.com`, mai valori o nomi
  ([informativa sulla privacy](https://reefvista.com/privacy.html#usage-statistics), in inglese). Impostazioni → «Statistiche d'uso anonime» mostra il messaggio esatto e le disattiva;
  un server configurato prima chiede una volta nella panoramica.

La configurazione è possibile una sola volta e solo direttamente da una rete privata (ad es. `192.168.x.x`, `10.x.x.x`,
`172.16–31.x.x`, il server stesso, un indirizzo Tailscale `100.x.y.z`, indirizzi IPv6 locali), mai tramite il proxy. Dopo, il
browser ha già effettuato l'accesso. Prima dell'accesso solo i dispositivi in una rete privata vedono gli indirizzi salvati. L'app
per Mac offre la stessa configurazione al primo avvio (vedi 5). Gli indirizzi si possono cambiare più tardi nella web app in
Impostazioni → «Indirizzi del server».

Su un server in affitto in Internet (VPS) la configurazione non è possibile: crea l'utente sul server stesso con
`reefserver user NOME` (Linux 8, Docker 9), accedi e inserisci gli indirizzi in Impostazioni → «Indirizzi del server».

### 3.4 Accesso dall'esterno (facoltativo) e accesso con password

Senza altri passi il server è raggiungibile solo nella rete di casa. Per l'accesso da Internet serve un reverse proxy con HTTPS
davanti al server. Quale, lo scegli tu (Apache, nginx, Caddy, un servizio di tunnel …). Deve:

- offrire HTTPS con un certificato valido e inoltrare tutti i percorsi a `http://127.0.0.1:8585`, compreso `/mcp`;
- impostare l'header `X-Forwarded-For` – da questo `reefserver` riconosce le richieste dall'esterno (nessuna prima configurazione
  tramite il proxy) e distingue i dispositivi per il blocco dell'accesso;
- impostare `X-Forwarded-Proto: https` (altrimenti il cookie di sessione non è marcato «secure») e passare l'host originale
  (`Host` o `X-Forwarded-Host`; il server MCP lo usa per verificare l'origine delle richieste del browser).
- Se il proxy passa il nome pubblico come `Host` (Caddy, nginx con `proxy_set_header Host $host`, Nginx Proxy Manager, servizi di
  tunnel), il server deve conoscerlo: inserisci l'indirizzo internet in Impostazioni → «Indirizzi del server» o imposta
  `--allowed-hosts`. Altrimenti rifiuta le richieste (protezione contro pagine estranee che si spacciano per il tuo server); il log
  indica allora il nome. Un proxy che invia il proprio host (Apache senza `ProxyPreserveHost`) non ne ha bisogno.

> **Importante:** non aprire mai la porta 8585 direttamente nel router e non usare percorsi che non impostano `X-Forwarded-For`.
> La porta 8585 parla HTTP semplice: password e cookie di sessione passerebbero per Internet senza cifratura.

**Apache (supportato dallo script di distribuzione):** in `Ops/local.env` imposta `PROXY=apache`, `DOMAIN` e `APACHE_INCLUDES`
ed esegui `Ops/deploy.sh`. Poi una volta e dopo ogni modifica al vhost (serve `sudo` sul server, quindi eseguilo tu):

```bash
ssh -t my-server 'bash ~/.local/opt/reefvista/setup-apache.sh'
```

Copia `<DOMAIN>.conf` in `/etc/apache2/other/`, controlla la configurazione e ricarica Apache. Apache imposta `X-Forwarded-For`
da solo; `X-Forwarded-Proto` e l'host vengono dai file include, ad es.:

```apache
ProxyPreserveHost On
RequestHeader set X-Forwarded-Proto "https"
```

Se in seguito passi a `PROXY=none`, togli a mano `<DOMAIN>.conf` da `/etc/apache2/other/`.

**nginx** (estratto di un blocco `server` con HTTPS, configurato a mano):

```nginx
location / {
    proxy_pass http://127.0.0.1:8585;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

**Caddy** (`Caddyfile`; Caddy ottiene il certificato e imposta gli header da solo):

```
reef.example.com {
    reverse_proxy 127.0.0.1:8585
}
```

Con un servizio di tunnel verifica che imposti `X-Forwarded-For`.

L'account per l'accesso (obbligatorio per ogni accesso ai dati) nasce nella prima configurazione (3.3). Per reimpostare una password dimenticata o aggiungere un altro utente:

```bash
ssh -t my-server '~/.local/opt/reefvista/reefserver user NOME'
```

Regole:
- Ogni accesso ai dati richiede l'accesso con password, nella rete di casa come tramite l'indirizzo internet: l'API una sessione
  (accesso nell'app, cookie `reefvista_session`, 400 giorni), il server MCP una chiave di lettura (vedi 6.2) o una sessione. Senza
  accesso funzionano solo le pagine della web app, `/api/health`, `/api/version`, la prima configurazione e l'accesso stesso.
- Anche altri programmi che leggono la JSON API (ad es. un wiki, `curl`) hanno bisogno di un cookie di sessione; meglio usare il
  server MCP con una chiave di lettura.
- Dopo 5 tentativi falliti l'accesso è bloccato per 15 minuti.
- La password si può cambiare anche nell'app in Impostazioni → Accesso.

### 3.5 Backup

Il server fa ogni giorno alle 03:00 il backup del database in `BACKUP_DIR` (`--backup-dir`), anche mentre scrive, controlla la copia
e conserva gli ultimi 30 salvataggi (`reefvista-AAAA-MM-GG_HHMM.sqlite`). I backup manuali (LaunchAgent `<LABEL>-backup-manual`,
avviato con `launchctl kickstart`, vedi sopra; esegue `reefserver backup`) si chiamano `reefvista-manual-AAAA-MM-GG_HHMM.sqlite` e sono
conservati a parte (gli ultimi 20), così non sostituiscono quelli giornalieri. Fino a dicembre 2026 il backup lo faceva un LaunchAgent
`<LABEL>-backup` con uno script; `deploy.sh` li rimuove. Ripristino: ferma il servizio, ricopia un salvataggio come `reefvista.sqlite`, avvia il servizio.

**Backup del server stesso** (tutti i sistemi, anche Docker e Linux): `reefserver serve --backup-dir <cartella>` salva ogni giorno alle
03:00 ora locale (`--backup-at HH:MM`, fuso orario da `TZ`) e conserva gli ultimi 30 (`--backup-keep N`; un numero scelto nell'app in Impostazioni → Backup, almeno 7, lo sostituisce). `reefserver backup
[--to <cartella>] [--keep 30] [--prefix reefvista-]` salva subito, anche mentre il server è in funzione (ad es. prima di un aggiornamento
o da un cron job); senza `--to` nella cartella `backups` accanto al database. Prima di aggiornare un database di una versione precedente
il server lo copia lì in `reefvista-before-v<versione>-….sqlite` (restano gli ultimi 10); l'aggiornamento avviene in un'unica
transazione: in caso di errore il database resta com'era. Ogni copia è un unico file SQLite verificato. Il servizio Linux (8.2) salva ogni
giorno in `~/.local/share/ReefVista/backups`.

Il server crea backup e database leggibili solo dal proprio utente (file `600`, nuove cartelle `700`). Nell'app
**Impostazioni → Backup** mostra i backup nella cartella di `--backup-dir` (senza l'opzione nella cartella `backups` accanto al database),
con „Fai un backup ora“ ne crea subito uno (`reefvista-manual-…`, restano gli ultimi 20) e scarica una copia **senza dati di accesso**
(senza utenti, sessioni e chiavi MCP; un server con questo file chiede utente e password come in una nuova installazione).
Eliminare e ripristinare si fanno solo sul server.

**Impostazioni come variabili d'ambiente** (ad es. per i container): ogni opzione di `reefserver serve` si può
indicare anche come `REEFVISTA_<NOME>`; la riga di comando ha la precedenza:

| Variabile | Opzione | Predefinito |
|---|---|---|
| `REEFVISTA_HOST`, `REEFVISTA_PORT` | `--host`, `--port` | `0.0.0.0`, `8585` |
| `REEFVISTA_DB` | `--db` | macOS `~/Library/Application Support/ReefVista/reefvista.sqlite`, Linux `$XDG_DATA_HOME/ReefVista/reefvista.sqlite` |
| `REEFVISTA_WEB`, `REEFVISTA_DATA` | `--web`, `--data` | `Public` e `Data` accanto al programma |
| `REEFVISTA_BACKUP_DIR`, `REEFVISTA_BACKUP_AT`, `REEFVISTA_BACKUP_KEEP` | `--backup-dir`, `--backup-at`, `--backup-keep` | nessuna (nessun backup giornaliero), `03:00`, `30` |
| `REEFVISTA_ALLOWED_HOSTS` | `--allowed-hosts` | altri nomi host, separati da virgole |
| `REEFVISTA_INGRESS_PROXY` | `--ingress-proxy` | indirizzo del proxy ingress di Home Assistant; le sue richieste non richiedono l'accesso (sezione 10) |


### 3.6 Importare i dati da AquaCalculator

Nella web app o nell'app per Mac in Impostazioni → «Esportazione e importazione» → «Importazione da AquaCalculator». AquaCalculator non viene mai modificato; l'app
legge solo una copia di `aCalc.sqlite`, `aCalc.sqlite-wal` e `aCalc.sqlite-shm`. Sul Mac si trovano in
`~/Library/Containers/com.thallos.de.aCalcAbo/Data/Library/Application Support/AquaCalculator`.
Nel Finder la cartella `com.thallos.de.aCalcAbo` appare solo come „AquaCalculator“; con ⌘⇧G e questo percorso ci arrivi direttamente.

Nella finestra di dialogo scegli:
- ogni vasca, come nuova vasca o in una vasca esistente;
- misurazioni e analisi ICP;
- la conversione di calcio e magnesio da ppm a mg/l (× 1,023, solo per i test Salifert);
- sali e profili di dosaggio.

Le misurazioni esistenti restano; non viene eliminato nulla.

### 3.7 Esportazione e importazione (Excel, CSV, XML, JSON)

Nella web app o nell'app per Mac in Impostazioni → «Esportazione e importazione». L'importazione è disponibile anche
direttamente nelle misurazioni («Importa da file …») e nella finestra «Importa analisi ICP» («Scegli file CSV …» al posto dell'ID).

- **Esportazione:** misurazioni, analisi ICP o entrambe (non con CSV, che contiene una sola tabella), della vasca mostrata o di tutte
  le vasche, come Excel (`.xlsx`, un foglio ciascuna, date come vere date di Excel), CSV (tedesco e italiano: punto e virgola e
  virgola decimale; inglese: virgola e punto), XML o JSON. Intestazioni nella lingua dell'app con unità, ad es. «Calcio (mg/l)»;
  analisi ICP una riga per analisi e una colonna per elemento. XML e JSON contengono tutto (anche gli intervalli ideali dei
  laboratori).
- **Importazione:** gli stessi formati, anche file di altre app e fogli di calcolo. Le colonne vengono riconosciute dal nome in
  tedesco, italiano e inglese (anche forme brevi come Ca, NO3, KH, dKH) con l'unità nell'intestazione (KH in meq/l o ppm, °F, µg/l
  vengono convertiti). Date come `2025-03-12 19:30`, `12.03.2025` o con una colonna separata per l'ora. Prima di importare,
  un'anteprima mostra i numeri, le colonne riconosciute, avvisi sulle righe illeggibili e la vasca per ogni nome di vasca nel file
  (una esistente o una nuova).
- **ICP o misurazioni:** per ogni tabella (foglio Excel, file CSV) decidono le intestazioni. Una tabella con una colonna «Laboratorio»
  o con almeno quattro elementi misurati solo da un laboratorio (ad es. sodio, litio, bario, molibdeno) vale come analisi ICP;
  altrimenti come misurazioni. Se nelle analisi ICP manca la data del prelievo, vale la data di analisi. ReefVista riconosce
  l'esportazione CSV dei laboratori Tropic Marin e Fauna Marin (`icp-analysis-<numero>-de.csv`, entrambe nello stesso formato) con
  laboratorio, numero di analisi, ID campione e link, e l'esportazione CSV del laboratorio ATI (`analysis-<numero>.csv`, una riga per elemento; il PO₄ di ATI vale come fosfato totale);
  uno 0 nei valori ICP vale come «non rilevabile».
- Le misurazioni già presenti (stessa vasca, al massimo 60 s di distanza) e le analisi ICP già presenti vengono saltate; nulla viene
  sovrascritto o cancellato. I vecchi file `.xls` e i file Numbers non vengono letti: salvali prima come `.xlsx` o CSV.
- API: `GET /api/export?format=xlsx|csv|xml|json&content=measurements|icp|all&scope=tank|all`,
  `POST /api/import/file/preview?name=FILE` e `POST /api/import/file?name=FILE&options=JSON` con il file come corpo.

### 3.8 Aggiornare

Scarica la nuova versione (`git pull`), fai un backup, esegui `Ops/deploy.sh`. La web app è subito aggiornata perché il server invia
`Cache-Control: no-cache`; ricarica la pagina una volta. L'app per Mac si aggiorna separatamente (vedi 5).


La versione è la stessa per server, web app e app per Mac (`ReefCore/Sources/ReefCore/Version.swift` e `MARKETING_VERSION` in `Config/ReefVista.xcconfig`, un test le mantiene uguali). Le impostazioni di entrambe le app la mostrano; `GET /api/version` la restituisce insieme alla versione dell'API. L'app per Mac avvisa («Server non aggiornato») quando il suo server è più vecchio di quanto le serve.

### 3.9 Archivio server pronto per Mac (senza Xcode)

Per un Mac su cui deve girare solo il server, senza Xcode e senza Mac di sviluppo. Ogni release contiene
`reefvista-server-<versione>-macos.tar.gz` (chip Apple e Intel, da macOS 26) con accanto un file `.sha256`.

```bash
tar -xzf reefvista-server-*-macos.tar.gz
```
```bash
cd reefvista-server-*-macos && ./install.sh
```

**Firma:** ogni file di una release ha anche una firma `.sig`. Se ReefVista è già installato, verifica un nuovo archivio prima di estrarlo; il programma installato conosce la chiave del progetto:

```bash
~/.local/opt/reefvista/reefserver verify reefvista-server-*-macos.tar.gz
```

Risponde “Signature valid” solo per una release di ReefVista non modificata.

`install.sh` non richiede diritti di amministratore. Installa programma, web app e cataloghi in `~/.local/opt/reefvista/`, configura
il LaunchAgent `com.reefvista.server` (porta 8585, modificabile con `--port` e `--host`) e lo avvia. Il database si trova in
`~/Library/Application Support/ReefVista/`, il backup giornaliero (03:00, 30 copie) in `backups/` accanto, i log in
`~/Library/Logs/ReefVista/`. Poi apri l'indirizzo indicato dallo script e crea l'utente (3.3).

- **Non autenticato da Apple:** ReefVista non ha un account sviluppatore Apple a pagamento. Per questo `install.sh` toglie il segno di
  quarantena del download dai file di questo archivio, altrimenti macOS non avvia il programma.
- **Connessioni in entrata:** se macOS chiede se `reefserver` può accettare connessioni in entrata, consentilo, altrimenti gli altri
  dispositivi non raggiungono il server.
- **Gira finché hai effettuato l'accesso:** un LaunchAgent parte con il login. Per un Mac che serve senza nessuno davanti, attiva il
  login automatico.
- **Aggiornare:** estrai l'archivio della nuova versione ed esegui di nuovo `./install.sh`. Lo script fa prima un backup del database
  (`reefvista-before-update-…`), i dati restano. Porta e indirizzo restano quelli installati, a meno che tu non indichi di nuovo
  `--port`/`--host`. Se la nuova versione non si avvia, torna quella precedente con il database di prima dell'aggiornamento.
- **Aggiornare dall'app:** con il controllo degli aggiornamenti attivo (Impostazioni → Dati), un server installato così mostra
  **Installa ora** per una nuova versione. Scarica l'archivio dalla pagina della release, ne verifica la firma ed esegue il suo
  `install.sh` come sopra.
- **Rimuovere:** `./install.sh --uninstall`. Il database resta.
- `Ops/deploy.sh` (3.2) usa le stesse cartelle e lo stesso nome del servizio; un Mac usa l'una o l'altra via. Su un server installato con `install.sh`, `deploy.sh` non distribuisce (altrimenti **Installa ora** sparirebbe). Passare da `deploy.sh` all'archivio è possibile in ogni momento: prima fai un backup, poi esegui `install.sh` dell'archivio.

## 4. Web app

- Nella rete di casa: `http://server.local:8585` (nome o indirizzo IP del server); dall'esterno: `https://reef.example.com`.
  Entrambi chiedono l'accesso.
- iPhone/iPad: apri l'indirizzo in Safari → Condividi → «Aggiungi alla schermata Home». Tramite l'indirizzo della rete di casa senza
  HTTPS non c'è modalità offline.
- Ogni dispositivo ricorda la propria lingua (tedesco, italiano, inglese), le viste e la vasca scelta.

## 5. App per Mac

### 5.1 App pronta da una release

Ogni release contiene `ReefVista-<version>-macos.zip` (chip Apple e Intel, da macOS 26) nella
[pagina delle release](https://github.com/reefvista/reefvista/releases), accanto a un file `.sha256` per verificare il download.

1. Estrai lo ZIP e sposta `ReefVista.app` nella cartella Applicazioni.
2. L'app non è autenticata da Apple (ReefVista non ha un account sviluppatore a pagamento), quindi macOS rifiuta il primo avvio:
   apri Impostazioni di Sistema → Privacy e sicurezza, scorri fino a «ReefVista è stata bloccata …», scegli «Apri comunque» e
   conferma. macOS lo richiede dopo ogni aggiornamento.
3. Consenti l'accesso alla rete locale e configura la connessione come nel passo 3 di 5.3.

### 5.2 Aggiornamenti

Se il server è più recente dell'app, la riga di stato nella barra laterale mostra «Nuova app per Mac disponibile», e Impostazioni →
Dati indica entrambe le versioni con un link alla pagina delle release. Chiudi l'app, sostituisci `ReefVista.app` nella cartella
Applicazioni con quella nuova e avviala (di nuovo «Apri comunque», vedi 5.1; macOS potrebbe chiedere di nuovo anche la rete locale). Impostazioni, cache e accesso restano. L'app non può
aggiornarsi da sola: macOS lo consente solo ad app firmate e autenticate.

### 5.3 Compilarla da te

1. Crea le tue impostazioni personali (il file è escluso da Git):

   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   | Chiave | Significato | Esempio |
   |---|---|---|
   | `PRODUCT_BUNDLE_IDENTIFIER` | Bundle ID | `com.example.ReefVista` |
   | `DEVELOPMENT_TEAM` | team Apple per la firma (va bene anche un Personal Team gratuito) | `ABCDE12345` |
   | `REEFVISTA_HOME_SERVER` | server nella rete di casa, **senza** `http://` | `192.168.1.10:8585` |
   | `REEFVISTA_INTERNET_SERVER` | indirizzo internet, **senza** `https://`; vuoto = nessuno | `reef.example.com` |

   Senza questo file Xcode compila un'app neutra (`com.reefvista.app`) senza indirizzi del server; li chiede al primo avvio.
   Nei file xcconfig «//» inizia un commento, per questo gli indirizzi sono senza schema.

2. Compila e installa (chiudi prima l'app):

   ```bash
   xcodebuild -project ReefVista.xcodeproj -scheme ReefVista -configuration Release -derivedDataPath build/DerivedData.noindex build
   ```

   ```bash
   ditto build/DerivedData.noindex/Build/Products/Release/ReefVista.app /Applications/ReefVista.app
   ```

   Il suffisso `.noindex` tiene le copie di compilazione fuori da Spotlight (altrimenti ReefVista compare più volte).

3. Al primo avvio macOS chiede l'accesso alla rete locale: consentilo. Se l'app non conosce ancora l'indirizzo di un server, mostra
   la prima configurazione: inserisci l'indirizzo nella rete di casa e verificalo; l'indirizzo internet viene ripreso dal server
   (modificabile); con un server nuovo l'app crea anche l'account (utente e password, vedi 3.3). La finestra delle impostazioni (⌘,) contiene la connessione
   («Automatica»: rete di casa se raggiungibile, altrimenti indirizzo internet; entrambi con accesso), lingua, dimensione del testo e suono del
   timer.

## 6. Server MCP per agenti IA

### 6.1 Cosa offre

Su `/mcp` il server parla il Model Context Protocol (trasporto «Streamable HTTP», JSON-RPC 2.0, versioni del protocollo 2025-06-18,
2025-03-26 e 2024-11-05). Tutti gli strumenti sono **in sola lettura**; i calcolatori calcolano ma non salvano nulla.

| Strumento | Restituisce |
|---|---|
| `list_tanks` | vasche con ID, nome, volume, numero di misurazioni e di analisi ICP |
| `get_overview` | ultimo valore per parametro, ultima misurazione, intervalli obiettivo, impostazioni della vasca (dosaggio, cambio d'acqua, sale) |
| `list_measurements` | misurazioni, le più recenti per prime; `since`/`until` (data ISO o secondi Unix), `limit` (predefinito 50, massimo 1000) |
| `get_parameters` | tutti i parametri con nome, unità, intervallo obiettivo, scala, attivo/disattivo e test kit adatti |
| `list_icp_analyses` | analisi ICP con tutti gli elementi e gli intervalli ideali, `idealSource` `lab` o `app` (intervallo obiettivo dalle impostazioni; con l'impostazione “Il mio intervallo obiettivo” anche `labMin`/`labMax`) (`limit`, predefinito 20) |
| `list_salts` | profili dei sali con dati del produttore e valori misurati |
| `list_dosing_products` | prodotti del calcolatore di dosaggio in gruppi; l'ID è l'`agent` dei calcolatori |
| `calculate_dosing_correction` | quantità per passare dal valore misurato all'obiettivo, distribuita sui giorni entro il limite del produttore |
| `calculate_dosing_consumption` | dose di mantenimento da due misurazioni e dalla quantità giornaliera dosata finora |
| `calculate_fresh_salt_water` | grammi di sale per l'acqua salata nuova e il Ca, Mg e KH che apporta |
| `calculate_salinity_correction` | grammi di sale per aumentare la salinità della vasca |
| `get_help` | guida delle app: elenco delle pagine o una pagina in Markdown (lingua a scelta) |

Tutti gli strumenti accettano un `tank` facoltativo (ID da `list_tanks`); senza, si usa la prima vasca. I tempi Unix sono forniti
anche come data ISO (`timeISO`, `dateISO`). Unità: Ca, Mg, NO₃, PO₄, K in mg/l, KH in °dKH, salinità in ‰, temperatura in °C.

Indirizzi: nella rete di casa `http://server.local:8585/mcp`, dall'esterno `https://reef.example.com/mcp`.

### 6.2 Accesso e chiavi di lettura

- **Ogni agente** ha bisogno di una chiave di lettura nell'intestazione `Authorization: Bearer rv_…`, nella rete di casa come
  tramite l'indirizzo internet (funziona anche una sessione attiva).
- **Creare una chiave:** web app o app per Mac → Impostazioni → «Agenti IA (MCP)» → «Nuova chiave di lettura …», assegna un nome
  (ad es. il dispositivo o l'agente). La chiave viene mostrata **una sola volta**, insieme a un comando pronto per Claude Code. Il
  server salva solo un hash.
- L'elenco mostra nome, data di creazione e ultimo utilizzo; «Revoca» disattiva subito una chiave.
- Una chiave apre solo `/mcp`, mai il resto dell'API (`/api/…`).
- Le chiamate da pagine web estranee (intestazione `Origin` con un host diverso) vengono rifiutate.

### 6.3 Claude Code

Nella rete di casa (chiave dal punto 6.2):

```bash
claude mcp add --transport http reefvista http://server.local:8585/mcp --header "Authorization: Bearer rv_LA_TUA_CHIAVE"
```

Fuori casa:

```bash
claude mcp add --transport http reefvista https://reef.example.com/mcp --header "Authorization: Bearer rv_LA_TUA_CHIAVE"
```

Verifica con `claude mcp list`; in una sessione `/mcp` mostra il server e i suoi strumenti. Con `--scope user` la voce vale per tutti
i progetti, altrimenti solo per quello attuale.

### 6.4 Claude Desktop

Nella sua configurazione Claude Desktop avvia solo programmi locali. Per un server MCP in rete fa da ponte il pacchetto npm
`mcp-remote`; `npx` lo scarica al primo avvio (serve Node.js).

File: `~/Library/Application Support/Claude/claude_desktop_config.json` (in Claude Desktop: Impostazioni → Sviluppatore →
«Modifica configurazione»).

Nella rete di casa, con una chiave di lettura:

```json
{
  "mcpServers": {
    "reefvista": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "http://server.local:8585/mcp", "--allow-http", "--header", "Authorization:${REEFVISTA_AUTH}"],
      "env": { "REEFVISTA_AUTH": "Bearer rv_LA_TUA_CHIAVE" }
    }
  }
}
```

`--allow-http` serve perché altrimenti `mcp-remote` accetta solo indirizzi HTTPS.

Tramite l'indirizzo internet, con chiave di lettura:

```json
{
  "mcpServers": {
    "reefvista": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "https://reef.example.com/mcp", "--header", "Authorization:${REEFVISTA_AUTH}"],
      "env": { "REEFVISTA_AUTH": "Bearer rv_LA_TUA_CHIAVE" }
    }
  }
}
```

La chiave sta in una variabile d'ambiente perché gli spazi negli argomenti creano problemi su alcuni sistemi. Se esiste già una
sezione `mcpServers`, aggiungi solo il blocco `"reefvista": { … }`, con una virgola dopo la voce precedente. Poi chiudi Claude Desktop
con ⌘Q e riaprilo; gli strumenti compaiono sotto l'icona degli strumenti nel campo di inserimento.

Note:
- La chiave è salvata in chiaro nel file. Se perdi il dispositivo o condividi il file, revoca la chiave in ReefVista.
- Un «connettore personalizzato» nelle impostazioni di Claude non va bene: queste connessioni passano dai server di Anthropic, quindi
  non raggiungono una rete di casa, e dall'esterno richiedono OAuth invece di una chiave.

### 6.5 Altri client e prova manuale

Qualsiasi client MCP con «Streamable HTTP» funziona con l'indirizzo e l'intestazione `Authorization`. Prova con `curl`:

```bash
curl -s -H 'Content-Type: application/json' -H 'Authorization: Bearer rv_LA_TUA_CHIAVE' http://server.local:8585/mcp -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

```bash
curl -s -H 'Content-Type: application/json' -H 'Authorization: Bearer rv_LA_TUA_CHIAVE' http://server.local:8585/mcp -d '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_overview","arguments":{}}}'
```

Il server risponde sempre in JSON (nessun flusso di eventi); `GET /mcp` restituisce 405.

## 7. Installazione di prova accanto a quella vera

Un secondo checkout del repository può girare con un proprio database senza toccare i dati veri:

```bash
cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/reefvista-test.sqlite --web Public --data Data
```

Web app: `http://127.0.0.1:8586` (solo su questo Mac). Una build di debug dell'app per Mac si collega con il parametro di avvio
`-connection.home`:

```bash
open -n build/DerivedData.noindex/Build/Products/Debug/ReefVista.app --args -connection.home http://127.0.0.1:8586
```

## 8. Linux: app desktop e server

### 8.1 App desktop

`Linux/client/reefvista.py` è un piccolo programma GNOME (Python, GTK 4, libadwaita, WebKitGTK 6). Come l'app per Mac non ha dati
propri: mostra la web app del tuo server in una finestra propria. Sceglie il server come l'app per Mac («Automatica»: l'indirizzo di
casa se risponde entro 2 secondi, altrimenti l'indirizzo Internet), resti connesso, le esportazioni si salvano con una
finestra di salvataggio, i link ad altri siti si aprono nel browser predefinito e zoom (Ctrl + / Ctrl − / Ctrl 0) e dimensione della
finestra vengono ricordati. Non c'è una modalità offline.

1. Pacchetti (Ubuntu/Debian; Fedora: `python3-gobject gtk4 libadwaita webkitgtk6.0`):

   ```bash
   sudo apt install python3-gi gir1.2-gtk-4.0 gir1.2-adw-1 gir1.2-webkit-6.0
   ```

2. Installare per il proprio utente (senza root; programma in `~/.local/opt/reefvista-client`, avvio `~/.local/bin/reefvista`, voce
   nel menu delle applicazioni):

   ```bash
   Linux/install-client.sh
   ```

3. Al primo avvio l'app chiede gli indirizzi (es. `http://server.local:8585` e `https://reef.example.com`) e può verificarli; in
   seguito dal menu → «Connessione …». Impostazioni: `~/.config/reefvista/client.json`; accesso e dati web:
   `~/.local/share/reefvista-client`. La lingua segue il sistema (tedesco, italiano, inglese). Rimuovere: `Linux/install-client.sh --uninstall`.

### 8.2 Server su Linux

`reefserver` si compila anche su Linux (provato con Ubuntu 26.04, ARM64). Al posto dei moduli di macOS usa SQLite e zlib del sistema
e swift-crypto per gli hash; tutto il resto è uguale.

**Archivio pronto (senza Swift).** `reefvista-server-<versione>-linux-<arch>.tar.gz` contiene il programma compilato, la web app,
i cataloghi e `install.sh`. Il sistema ha bisogno solo di systemd e delle librerie SQLite, zlib e libcurl, presenti nella
maggior parte dei sistemi (`install.sh` indica quelle mancanti); nessuna interfaccia grafica, quindi funziona anche su un server puro:

```bash
tar -xzf reefvista-server-<versione>-linux-<arch>.tar.gz
cd reefvista-server-<versione>-linux-<arch>
./install.sh --port 8585
```

**Firma:** ogni file di una release ha anche una firma `.sig`. Se ReefVista è già installato, verifica un nuovo archivio prima di estrarlo; il programma installato conosce la chiave del progetto:

```bash
~/.local/opt/reefvista/reefserver verify reefvista-server-*-linux-*.tar.gz
```

Risponde “Signature valid” solo per una release di ReefVista non modificata.

Installa come il passo 2 qui sotto e imposta anche `loginctl enable-linger` (il server parte all'avvio senza login; disattivabile
con `--no-linger`). L'`install.sh` di un archivio più recente aggiorna: programma, web app e cataloghi vengono sostituiti, il database
resta e prima viene copiato in `~/.local/share/ReefVista/backups`; porta e indirizzo restano quelli installati e, se la nuova versione
non si avvia, torna quella precedente con il database di prima dell'aggiornamento. **Installa ora** in Impostazioni → Dati fa lo
stesso dall'app (con il controllo degli aggiornamenti attivo): download, verifica della firma, poi l'`install.sh` dell'archivio.
L'archivio si crea con `Linux/package-server.sh`
sulla distribuzione più vecchia su cui deve funzionare (usa le librerie di quel sistema).

**Dal codice sorgente:**

1. Swift 6.2 o successivo da swift.org, ad es. con [swiftly](https://www.swift.org/install/linux/) (si installa nella cartella
   utente); swiftly indica i pacchetti di sistema necessari. Inoltre:

   ```bash
   sudo apt install libsqlite3-dev zlib1g-dev pkg-config
   ```

2. Compilare e installare come servizio utente systemd (`~/.local/opt/reefvista`, database `~/.local/share/ReefVista/reefvista.sqlite`):

   ```bash
   Linux/install-server.sh --port 8585
   ```

   Lo script compila con il runtime Swift collegato staticamente e nel locale C (SwiftPM non riesce a leggere l'output tradotto della
   versione di GNU ld). Stato e log: `systemctl --user status reefvista-server`, `journalctl --user -u reefvista-server`. Perché il
   servizio funzioni anche senza utente connesso: `loginctl enable-linger $USER`. Rimuovere: `Linux/install-server.sh --uninstall`.

3. Primo avvio: aprire `http://<computer-linux>:8585` e creare l'utente (vedi 3.3). Su un server raggiungibile solo tramite
   Internet crealo lì: `~/.local/opt/reefvista/reefserver user NOME`. Il servizio salva il database ogni giorno in
   `~/.local/share/ReefVista/backups` (vedi 3.5). I test funzionano anche su Linux: `cd ReefCore && swift test`, `cd Server && swift test`.

## 9. Docker (NAS, Raspberry Pi, qualsiasi server; Windows e Mac con Docker Desktop)

Il server funziona anche come container (`linux/amd64` e `linux/arm64`). L'immagine contiene il programma, la web app e i cataloghi; il
database e i backup stanno nel volume `/data`. L'immagine è pubblicata come `ghcr.io/reefvista/reefvista` (`:latest`: la release
più recente, `:2026.12`: la più recente di quel mese, `:beta`: anche le versioni preliminari). Ti basta `compose.yaml` in una cartella vuota (Docker o uno strumento compatibile, ad es.
Docker Desktop, OrbStack, Podman):

```bash
mkdir reefvista && cd reefvista
curl -O https://raw.githubusercontent.com/reefvista/reefvista/main/compose.yaml
docker compose up -d
```

Per creare l'immagine da te, usa `build: .` nel `compose.yaml` di una copia di questo repository.

Poi apri `http://<questo computer>:8585` e crea l'utente (vedi 3.3). Su un server in affitto in Internet crealo invece nel
container: `docker compose exec reefvista /opt/reefvista/reefserver user NOME`. `compose.yaml` nella cartella principale imposta porta, fuso orario
(`TZ`, per le date e il backup giornaliero alle 03:00) e volume; dopo un riavvio del computer il container riparte
(`restart: unless-stopped`).

- **Dati:** database `/data/reefvista.sqlite`, backup giornalieri in `/data/backups` (ne restano 30, `REEFVISTA_BACKUP_KEEP`) e una copia
  prima di ogni aggiornamento del database. Backup immediato: `docker compose exec reefvista /opt/reefvista/reefserver backup`. Una cartella
  propria al posto del volume deve appartenere all'utente 1000 (`sudo chown 1000:1000 <cartella>`).
- **Indirizzi dei dispositivi:** Docker inoltra le connessioni tramite un proprio indirizzo privato. Il server vede quindi ogni accesso
  alla porta 8585 come proveniente dalla rete privata, anche uno da internet. Su un computer raggiungibile da internet non pubblicare
  mai la porta 8585 prima di aver creato l'utente (oppure crealo nel container con `reefserver user NOME`).
- **Impostazioni:** le variabili d'ambiente del 3.5 (ad es. `REEFVISTA_BACKUP_KEEP`, `REEFVISTA_ALLOWED_HOSTS`). Cambia la porta a
  sinistra in `ports`, non `REEFVISTA_PORT` (il controllo di stato usa 8585 nel container).
- **Aggiornare:** prima fai un backup (`docker compose exec reefvista /opt/reefvista/reefserver backup`, vedi sopra), poi `docker compose pull && docker compose up -d` (con un'immagine creata da te: `docker compose up -d --build` con una copia più recente).
- **Passare dalla beta pubblica:** nel tuo `compose.yaml` c'è ancora l'immagine `…/reefvista:beta`. Riceve anche questa release e in seguito ogni versione preliminare. Se vuoi solo le release, cambiala in `…/reefvista:latest` e aggiorna come sopra.
- **Aggiornare senza Compose** (avviato con `docker run`): fai un backup (`docker exec <container> /opt/reefvista/reefserver backup`), `docker pull ghcr.io/reefvista/reefvista:latest`, `docker stop <container> && docker rm <container>`, poi lo stesso comando `docker run` dell'installazione, con lo stesso volume per `/data`. Su un NAS (Synology Container Manager, QNAP, Unraid): scarica la nuova immagine, poi ricrea il progetto o il container; i dati restano nel volume. Con Podman scrivi `podman` invece di `docker` (`podman compose` per Compose).
- **Dall'esterno con HTTPS:** `docker/compose.caddy.yaml` aggiunge Caddy con un certificato di Let's Encrypt (un dominio che punta a
  questo computer, porte 80 e 443 inoltrate): `cd docker && REEFVISTA_DOMAIN=reef.example.com docker compose -f compose.caddy.yaml up -d`.
  Lì la porta 8585 è aperta solo su questo computer (`127.0.0.1:8585:8585`), perché Docker mostra ogni visitatore come indirizzo
  privato e la prima configurazione sarebbe altrimenti possibile da Internet. Crea l'utente nel browser su questo computer
  (`http://localhost:8585`) o con `reefserver user NOME` (sopra). A casa puoi poi scrivere `8585:8585`, così i dispositivi della rete
  di casa raggiungono il server direttamente; su un server in affitto mai.
- **Windows:** Docker Desktop (WSL 2). Fai avviare Docker Desktop con l'accesso e consenti la porta nel firewall di Windows per la rete
  domestica, così telefono e tablet la raggiungono. Il PC deve essere acceso finché usi l'app.
- **Synology, QNAP, Unraid:** un progetto compose (ad es. Container Manager → Progetto) con lo stesso `compose.yaml`.

## 10. App di Home Assistant

Su Home Assistant OS (o Supervised) ReefVista funziona come app e si apre nella barra laterale di Home Assistant, senza un secondo
accesso (ingress). Si installa dal repository di app `https://github.com/reefvista/home-assistant-addon`: aggiungilo in
**Impostazioni → Applicazioni → Installa app → ⋮ → Archivi digitali** (oppure apri [questo link](https://my.home-assistant.io/redirect/supervisor_app/?app=4d7c3219_reefvista&repository_url=https%3A%2F%2Fgithub.com%2Freefvista%2Fhome-assistant-addon), che lo
fa nel tuo Home Assistant), poi installa **ReefVista**. I file dell'app stanno qui in `homeassistant/` e vengono copiati là a ogni
rilascio (`reefvista/DOCS.md` è la documentazione mostrata da Home Assistant).

- **Accesso:** le richieste dal proxy ingress di Home Assistant (`REEFVISTA_INGRESS_PROXY`, sempre `172.30.32.2`) non richiedono l'accesso
  a ReefVista; il server si fida dell'indirizzo della connessione, non delle intestazioni. Tutto il resto richiede l'accesso,
  come per ogni server ReefVista.
- **Fuori da Home Assistant:** la porta `8585/tcp` dell'app è inizialmente disattivata. Se attivata, serve l'app per Mac, il server MCP e
  i browser, sempre con l'accesso a ReefVista.
- **Fuori casa:** con l'accesso remoto di Home Assistant stesso (Home Assistant Cloud o il suo indirizzo HTTPS) ReefVista si apre nella
  barra laterale come a casa. La porta parla solo HTTP – non inoltrarla su internet; per l'app per Mac o MCP fuori casa usa una VPN (ad es.
  l'app Tailscale) o un reverse proxy con HTTPS davanti alla porta (sezione 3.4). Entrambi richiedono la porta dell'app, aperta
  solo nella rete di casa:
  - **App Tailscale:** installala, accedi a Tailscale dalla sua interfaccia web, installa Tailscale con lo stesso account sul Mac
    o sull'iPhone e apri `http://<indirizzo-tailscale>:8585` – l'indirizzo `100.x.y.z` o il nome breve senza punti; un nome completo
    `….ts.net` solo dopo averlo inserito in **Impostazioni → Indirizzi del server**.
  - **App Nginx Proxy Manager** (richiede l'app MariaDB): un nome per la tua connessione (dominio proprio o l'app DuckDNS), porte
    80 e 443 inoltrate dal router a Home Assistant, un proxy host `reef.example.com` → IP di Home Assistant, porta `8585`, con certificato
    Let's Encrypt e **Force SSL**. Le porte 80/443 servono una sola app (non insieme all'app NGINX SSL proxy).
    Inserisci l'indirizzo `https://reef.example.com` in **Impostazioni → Indirizzi del server** come indirizzo internet, altrimenti il
    server rifiuta le richieste con questo nome (vedi 3.4).
- **Dati:** `/data` dell'app, incluso in ogni backup di Home Assistant (l'app si ferma durante il backup: `backup: cold`).
- **Immagine:** `docker build --target addon .` (gira come root come d'uso per le app; `/data` del Supervisor appartiene a root).
