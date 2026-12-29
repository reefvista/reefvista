[English](installation.md) · **Deutsch** · [Italiano](installation.it.md)

# ReefVista – Installation von Server, Apps und MCP-Server

Die Beispielwerte (`my-server`, `server.local`, `reef.example.com`, `com.example.ReefVista` …) für die eigene Installation ersetzen.

## 1. Überblick

| Teil | Was | Wo |
|---|---|---|
| **Server** `reefserver` | Swift-Programm (Hummingbird): SQLite-Datenbank, JSON-API, Web-App, MCP-Server | ein Mac im Heimnetz, Port 8585 |
| **Web-App** | HTML/CSS/JS, wird vom Server ausgeliefert | jeder Browser; auf iPhone/iPad „Zum Home-Bildschirm“ |
| **Mac-App** `ReefVista.app` | SwiftUI-Client der JSON-API, rechnet offline weiter | `/Applications` |
| **Linux-App** | GNOME-Fenster um die Web-App (GTK 4, WebKitGTK), siehe 8 | Linux-Desktop |
| **Docker-Image** | der Server als Container für NAS, Raspberry Pi oder jeden Server, siehe 9 | Docker, Docker Desktop |
| **MCP-Server** | lesender Zugang für KI-Agenten unter `/mcp` | im Server enthalten, kein eigener Dienst |

Typische Einrichtung: Der Server läuft dauerhaft auf einem Mac im Heimnetz (z. B. einem Mac mini). Gebaut wird auf einem
Entwicklungs-Mac und per SSH auf den Server kopiert. Optional ist der Server über einen Reverse Proxy mit HTTPS (z. B. Apache,
nginx, Caddy) von außen erreichbar.

## 2. Voraussetzungen

- macOS 26 auf Entwicklungs-Mac und Server.
- Xcode 27 (mit Swift) auf dem Entwicklungs-Mac. Der Server braucht kein Xcode; dorthin wird das fertige Programm kopiert.
- SSH-Zugang vom Entwicklungs-Mac zum Server mit Schlüssel (ohne Passwortabfrage), dazu `rsync` (in macOS enthalten).
- Nur für den Zugang von außen: ein Reverse Proxy mit HTTPS-Zertifikat (frei wählbar, siehe 3.4) und ein DNS-Name.
- Server auf einem Mac ohne Xcode und SSH: fertiges Archiv, siehe 3.9.
- Linux statt macOS: siehe 8.
- Nur für Claude Desktop: Node.js (für `npx mcp-remote`, siehe 6.4).

## 3. Server

### 3.1 Lokal ausprobieren

```bash
cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/test.sqlite --web Public --data Data
```

Dann `http://127.0.0.1:8586` im Browser öffnen. Eine neue Datenbank beginnt mit einem Becken „Mein Becken“ (100 l), einem
Salzkatalog, einem Katalog von Dosiersystemen (Herstellerangaben) und Schritt-für-Schritt-Anleitungen für Wassertests – ohne
Messungen.

Kommandozeile von `reefserver`:

| Befehl | Zweck |
|---|---|
| `reefserver serve [--host 0.0.0.0] [--port 8585] [--db PFAD] [--web ORDNER] [--data ORDNER] [--backup-dir ORDNER]` | Server starten. Ohne Angaben: Datenbank `~/Library/Application Support/ReefVista/reefvista.sqlite`, Web-App und Kataloge aus `Public/` bzw. `Data/` neben dem Programm. Alle Optionen: 3.5. |
| `reefserver user NAME [--db PFAD]` | Benutzer anlegen oder neues Passwort für die Anmeldung setzen (beendet alle Sitzungen des Benutzers). Das erste Konto entsteht normalerweise bei der Ersteinrichtung (3.3), auf einem Server im Internet mit diesem Befehl. |
| `reefserver import [--output seed.json] [--copy ORDNER] [--tank NAME]` | AquaCalculator-Datenbank (Kopie) in eine Seed-Datei umwandeln (älterer Weg, siehe 3.6). |
| `reefserver load seed.json [--db PFAD]` | Seed-Datei einspielen. |
| `reefserver backup [--db PFAD] [--to ORDNER] [--keep 30]` | Datenbank sofort sichern (3.5). |
| `reefserver verify DATEI` | Signatur einer geladenen Release-Datei prüfen (3.9). |
| `reefserver version` | Version des Servers und seine API-Version anzeigen. |

### 3.2 Auf den Server ausrollen

1. Im Projektordner `Ops/local.env` aus der Vorlage anlegen (die Datei ist von Git ausgeschlossen):

   ```bash
   cp Ops/local.env.example Ops/local.env
   ```

   | Schlüssel | Bedeutung | Beispiel |
   |---|---|---|
   | `HOST` | SSH-Name des Servers | `my-server` |
   | `LABEL` | Name des LaunchAgents (Sicherung von Hand: `<LABEL>-backup-manual`); leer = `com.reefvista.server` | `com.reefvista.server` |
   | `BACKUP_DIR` | Backup-Ordner auf dem Server (`$HOME` wird dort aufgelöst) | `'$HOME/Library/Application Support/ReefVista/backups'` |
   | `PROXY` | Zugang von außen: `none` (Vorgabe, kein Proxy oder ein eigener, siehe 3.4) oder `apache` (das Skript erzeugt einen Apache-Vhost) | `none` |
   | `DOMAIN` | HTTPS-Name von außen: bei `PROXY=apache` der Name des Vhosts; der Server nimmt ihn immer als erlaubten Hostnamen (für jeden Proxy, der den Namen weitergibt, siehe 3.4) | `reef.example.com` |
   | `APACHE_INCLUDES` | nur bei `PROXY=apache`: Include-Dateien für den Vhost (Proxy- und SSL-Einstellungen), durch Leerzeichen getrennt | `/private/etc/apache2/other/ssl.inc` |

2. Ausrollen:

   ```bash
   Ops/deploy.sh
   ```

   Das Skript baut `reefserver` als Release, kopiert Programm, `Public/` (Web-App) und `Data/` (Kataloge) nach
   `~/.local/opt/reefvista/` auf dem Server. Es erzeugt aus den Vorlagen die LaunchAgents
   (`~/Library/LaunchAgents/<LABEL>.plist` und `<LABEL>-backup-manual.plist`), bei `PROXY=apache` auch den Apache-Vhost, startet den
   Dienst neu und prüft `http://127.0.0.1:8585/api/health`. Am Ende steht `ok — reefserver running`. Wurde `LABEL` geändert,
   entfernt das Skript den ReefVista-Dienst unter dem alten Namen, damit nicht zwei Server um Port 8585 konkurrieren.

3. **Vor jedem erneuten Ausrollen ein Backup machen.** Die Datenbank bleibt beim Ausrollen erhalten, aber ein Umbau des Schemas beim
   Start lässt sich nicht rückgängig machen:

   ```bash
   ssh my-server 'launchctl kickstart gui/$(id -u)/com.reefvista.server-backup-manual'
   ```

Der Dienst läuft als LaunchAgent des angemeldeten Benutzers (`KeepAlive`, startet nach Absturz und Neustart wieder):
`~/.local/opt/reefvista/reefserver serve --host 0.0.0.0 --port 8585`, Protokolle in `~/Library/Logs/ReefVista/server.log` und
`server.err.log`. Neu starten:

```bash
ssh my-server 'launchctl kickstart -k gui/$(id -u)/com.reefvista.server'
```

### 3.3 Ersteinrichtung

Ein neuer Server hat keinen Benutzer und keine Adressen. Beim ersten Öffnen der Web-App im Heimnetz (z. B.
`http://server.local:8585`) erscheint die Ersteinrichtung:

- **Benutzer und Passwort** (mindestens 10 Zeichen) – das Konto für die Anmeldung, im Heimnetz wie über die Internet-Adresse.
- **Adresse im Heimnetz** – vorbelegt mit der gerade benutzten Adresse.
- **Internet-Adresse** (optional) – nur wenn der Server über einen HTTPS-Proxy von außen erreichbar ist (3.4).
- **Anonyme Nutzungsstatistik** (optional, nur wenn angehakt) – einmal pro Woche gehen eine Zufallskennung, Version, Installationsart,
  App-Sprache, Prozessor und je Bereich ja oder nein an `stats.reefvista.com`, nie Werte oder Namen ([Datenschutzerklärung](https://reefvista.com/privacy.html#usage-statistics),
  englisch). Einstellungen → „Anonyme Nutzungsstatistik“ zeigt die genaue Meldung und schaltet sie wieder aus; ein früher eingerichteter
  Server fragt einmal in der Übersicht.

Die Einrichtung geht nur einmal und nur direkt aus einem privaten Netz (z. B. `192.168.x.x`, `10.x.x.x`, `172.16–31.x.x`, der
Server selbst, eine Tailscale-Adresse `100.x.y.z`, lokale IPv6-Adressen), nie über den Proxy. Danach ist der Browser gleich
angemeldet. Vor der Anmeldung sehen nur Geräte in einem privaten Netz die gespeicherten Adressen. Die Mac-App bietet dieselbe
Einrichtung beim ersten Start (siehe 5). Die Adressen lassen sich später in der Web-App unter Einstellungen → „Server-Adressen“ ändern.

Auf einem gemieteten Server im Internet (VPS) geht die Einrichtung nicht: Lege den Benutzer auf dem Server selbst mit
`reefserver user NAME` an (Linux 8, Docker 9), melde dich an und trag die Adressen unter Einstellungen → „Server-Adressen“ ein.

### 3.4 Zugang von außen (optional) und Anmeldung

Ohne weitere Schritte ist der Server nur im Heimnetz erreichbar. Für den Zugang aus dem Internet gehört ein Reverse Proxy mit HTTPS
vor den Server. Welcher, ist frei wählbar (Apache, nginx, Caddy, ein Tunnel-Dienst …). Er muss:

- HTTPS mit gültigem Zertifikat anbieten und alle Pfade an `http://127.0.0.1:8585` weiterleiten, auch `/mcp`;
- den Header `X-Forwarded-For` setzen – daran erkennt `reefserver` Anfragen von außen (keine Ersteinrichtung über den Proxy) und
  unterscheidet die Geräte für die Anmeldesperre;
- `X-Forwarded-Proto: https` setzen (sonst wird das Sitzungs-Cookie nicht als „secure“ markiert) und den ursprünglichen Host
  weitergeben (`Host` oder `X-Forwarded-Host`; der MCP-Server prüft damit die Herkunft von Browser-Anfragen).
- Gibt der Proxy den öffentlichen Namen als `Host` weiter (Caddy, nginx mit `proxy_set_header Host $host`, Nginx Proxy Manager,
  Tunnel-Dienste), muss der Server ihn kennen: die Internet-Adresse unter Einstellungen → „Server-Adressen“ eintragen oder
  `--allowed-hosts` setzen. Sonst lehnt er die Anfragen ab (Schutz gegen fremde Webseiten, die sich als dein Server ausgeben); das
  Protokoll nennt dann den Namen. Ein Proxy, der seinen eigenen Host schickt (Apache ohne `ProxyPreserveHost`), braucht das nicht.

> **Wichtig:** Port 8585 nie direkt im Router freigeben und keinen Weg nutzen, der `X-Forwarded-For` nicht setzt. Port 8585 spricht
> einfaches HTTP: Passwörter und Sitzungs-Cookies gingen unverschlüsselt durchs Internet.

**Apache (vom Ausrollskript unterstützt):** In `Ops/local.env` `PROXY=apache`, `DOMAIN` und `APACHE_INCLUDES` setzen und
`Ops/deploy.sh` ausführen. Danach einmalig bzw. nach Änderungen am Vhost (braucht `sudo` auf dem Server, deshalb von Hand):

```bash
ssh -t my-server 'bash ~/.local/opt/reefvista/setup-apache.sh'
```

Das kopiert `<DOMAIN>.conf` nach `/etc/apache2/other/`, prüft die Konfiguration und lädt Apache neu. Apache setzt
`X-Forwarded-For` von selbst; `X-Forwarded-Proto` und den Host liefern die Include-Dateien, z. B.:

```apache
ProxyPreserveHost On
RequestHeader set X-Forwarded-Proto "https"
```

Wer später auf `PROXY=none` wechselt, entfernt `<DOMAIN>.conf` aus `/etc/apache2/other/` von Hand.

**nginx** (Ausschnitt eines `server`-Blocks mit HTTPS, von Hand eingerichtet):

```nginx
location / {
    proxy_pass http://127.0.0.1:8585;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

**Caddy** (`Caddyfile`; Caddy besorgt das Zertifikat und setzt die Header von selbst):

```
reef.example.com {
    reverse_proxy 127.0.0.1:8585
}
```

Bei einem Tunnel-Dienst prüfen, dass er `X-Forwarded-For` setzt.

Das Konto für die Anmeldung (Pflicht für jeden Zugriff auf die Daten) entsteht bei der Ersteinrichtung (3.3). Ein vergessenes Passwort zurücksetzen oder einen weiteren Benutzer anlegen:

```bash
ssh -t my-server '~/.local/opt/reefvista/reefserver user NAME'
```

Regeln:
- Jeder Zugriff auf die Daten braucht die Anmeldung, im Heimnetz wie über die Internet-Adresse: die API eine Sitzung (Anmeldung in
  der App, Cookie `reefvista_session`, 400 Tage), der MCP-Server einen Lese-Schlüssel (siehe 6.2) oder eine Sitzung. Ohne Anmeldung
  gehen nur die Seiten der Web-App, `/api/health`, `/api/version`, die Ersteinrichtung und die Anmeldung selbst.
- Andere Programme, die die JSON-API lesen (z. B. ein Wiki, `curl`), brauchen ebenfalls ein Sitzungs-Cookie; besser den MCP-Server mit
  einem Lese-Schlüssel nutzen.
- Nach 5 Fehlversuchen ist die Anmeldung 15 Minuten gesperrt.
- Das Passwort lässt sich auch in der App unter Einstellungen → Anmeldung ändern.

### 3.5 Backup

Der Server sichert die Datenbank täglich um 03:00 selbst nach `BACKUP_DIR` (`--backup-dir`), auch während er schreibt, prüft die Kopie
und behält die letzten 30 Stände (`reefvista-JJJJ-MM-TT_HHMM.sqlite`). Sicherungen von Hand (LaunchAgent `<LABEL>-backup-manual`,
gestartet mit `launchctl kickstart`, siehe oben; er ruft `reefserver backup` auf) heißen `reefvista-manual-JJJJ-MM-TT_HHMM.sqlite` und
werden getrennt aufgehoben (die letzten 20), damit sie keine täglichen verdrängen. Bis Dezember 2026 sicherte ein eigener LaunchAgent
`<LABEL>-backup` mit einem Skript; `deploy.sh` entfernt beide. Wiederherstellen: Dienst stoppen, Sicherung als `reefvista.sqlite` zurückkopieren, Dienst starten.

**Sicherung durch den Server selbst** (alle Systeme, auch Docker und Linux): `reefserver serve --backup-dir <Ordner>` sichert jeden Tag
um 03:00 Ortszeit (`--backup-at HH:MM`, Zeitzone aus `TZ`) und behält die letzten 30 (`--backup-keep N`; eine in der App unter Einstellungen → Sicherung gewählte Anzahl, mindestens 7, tritt an ihre Stelle). `reefserver backup
[--to <Ordner>] [--keep 30] [--prefix reefvista-]` sichert sofort, auch während der Server läuft (z. B. vor einem Update oder aus einem
Cron-Job); ohne `--to` in den Ordner `backups` neben der Datenbank. Bevor eine Datenbank einer älteren Version umgestellt wird, kopiert
der Server sie dort nach `reefvista-before-v<Version>-….sqlite` (die letzten 10 bleiben); die Umstellung läuft in einer Transaktion,
bei einem Fehler bleibt die Datenbank, wie sie war. Jede Kopie ist eine einzelne, geprüfte SQLite-Datei. Der Linux-Dienst (8.2) sichert
täglich nach `~/.local/share/ReefVista/backups`.

Sicherungen und Datenbank legt der Server nur für den eigenen Benutzer lesbar an (Dateien `600`, neue Ordner `700`). In der App zeigt
**Einstellungen → Sicherung** die Sicherungen im Ordner von `--backup-dir` (ohne die Option im Ordner `backups` neben der Datenbank),
legt mit „Jetzt sichern“ sofort eine an (`reefvista-manual-…`, die letzten 20 bleiben) und lädt eine Kopie **ohne Anmeldedaten** herunter
(ohne Benutzer, Sitzungen und MCP-Schlüssel; ein Server mit dieser Datei fragt wie bei einer Neuinstallation nach Benutzer und Passwort).
Löschen und Wiederherstellen gehen nur auf dem Server.

**Einstellungen als Umgebungsvariablen** (z. B. für Container): Jede Option von `reefserver serve` geht auch als
`REEFVISTA_<NAME>`, die Befehlszeile hat Vorrang:

| Variable | Option | Vorgabe |
|---|---|---|
| `REEFVISTA_HOST`, `REEFVISTA_PORT` | `--host`, `--port` | `0.0.0.0`, `8585` |
| `REEFVISTA_DB` | `--db` | macOS `~/Library/Application Support/ReefVista/reefvista.sqlite`, Linux `$XDG_DATA_HOME/ReefVista/reefvista.sqlite` |
| `REEFVISTA_WEB`, `REEFVISTA_DATA` | `--web`, `--data` | `Public` und `Data` neben dem Programm |
| `REEFVISTA_BACKUP_DIR`, `REEFVISTA_BACKUP_AT`, `REEFVISTA_BACKUP_KEEP` | `--backup-dir`, `--backup-at`, `--backup-keep` | keine (keine tägliche Sicherung), `03:00`, `30` |
| `REEFVISTA_ALLOWED_HOSTS` | `--allowed-hosts` | weitere Hostnamen, durch Kommas getrennt |
| `REEFVISTA_INGRESS_PROXY` | `--ingress-proxy` | Adresse des Ingress-Proxys von Home Assistant; seine Anfragen brauchen keine Anmeldung (Abschnitt 10) |


### 3.6 Daten aus AquaCalculator übernehmen

In der Web- oder Mac-App unter Einstellungen → „Export und Import“ → „Import aus AquaCalculator“. AquaCalculator selbst wird nie verändert; die App liest
nur eine Kopie von `aCalc.sqlite`, `aCalc.sqlite-wal` und `aCalc.sqlite-shm`. Auf dem Mac liegen sie in
`~/Library/Containers/com.thallos.de.aCalcAbo/Data/Library/Application Support/AquaCalculator`.
Im Finder heißt der Ordner `com.thallos.de.aCalcAbo` nur „AquaCalculator“; mit ⌘⇧G und diesem Pfad kommst du direkt hin.

Im Dialog wählst du:
- die Becken einzeln, jeweils als neues oder in ein vorhandenes Becken;
- Messungen und ICP-Analysen;
- die Umrechnung von Calcium und Magnesium von ppm in mg/l (× 1,023, nur bei Salifert-Tests);
- Salze und Dosierprofile.

Vorhandene Messungen bleiben, es wird nichts gelöscht.

### 3.7 Export und Import (Excel, CSV, XML, JSON)

In der Web- oder Mac-App unter Einstellungen → „Export und Import“. Importieren geht außerdem direkt bei den Messungen
(„Aus Datei importieren …“) und im Dialog „ICP-Analyse importieren“ (statt der Analysen-ID „CSV-Datei wählen …“).

- **Export:** Messungen, ICP-Analysen oder beides (nicht bei CSV, das nur eine Tabelle fasst), vom angezeigten Becken oder von allen
  Becken, als Excel (`.xlsx`, je ein Blatt, Datum als echtes Excel-Datum), CSV (Deutsch und Italienisch: Semikolon und
  Dezimalkomma; Englisch: Komma und Punkt), XML oder JSON. Spaltenüberschriften in der App-Sprache mit Einheit, z. B.
  „Calcium (mg/l)“; ICP-Analysen eine Zeile je Analyse und eine Spalte je Element. XML und JSON enthalten alles (auch die
  Idealbereiche der Labore).
- **Import:** dieselben Formate, auch Dateien anderer Apps und Tabellen. Spalten werden am Namen erkannt, auf Deutsch, Italienisch
  und Englisch (auch Kurzformen wie Ca, NO3, KH, dKH), mit der Einheit aus der Überschrift (KH in meq/l oder ppm, °F, µg/l werden
  umgerechnet). Datum z. B. `2025-03-12 19:30`, `12.03.2025` oder mit eigener Spalte für die Uhrzeit. Vor dem Übernehmen zeigt eine
  Vorschau die Anzahl, die erkannten Spalten, Hinweise zu unlesbaren Zeilen und das Becken je Beckenname der Datei (ein vorhandenes
  oder ein neues).
- **ICP oder Messungen:** Je Tabelle (Excel-Blatt, CSV-Datei) entscheiden die Überschriften. Als ICP-Analysen gilt eine Tabelle mit
  einer Spalte „Labor“ oder mit mindestens vier Elementen, die nur ein Labor misst (z. B. Natrium, Lithium, Barium, Molybdän);
  sonst als Messungen. Fehlt bei ICP-Analysen das Entnahmedatum, gilt das Analysedatum. Den CSV-Export der Labore Tropic Marin und Fauna
  Marin (`icp-analysis-<Nummer>-de.csv`, beide im selben Format) erkennt ReefVista mit Labor, Analysen-Nummer, Proben-ID und Link, ebenso den CSV-Export des Labors ATI (`analysis-<Nummer>.csv`, eine Zeile je Element; PO₄ von ATI gilt als Gesamtphosphat); eine 0 gilt bei ICP-Werten als „nicht
  nachweisbar“.
- Schon vorhandene Messungen (gleiches Becken, höchstens 60 s Abstand) und ICP-Analysen werden übersprungen; nichts wird
  überschrieben oder gelöscht. Alte `.xls`- und Numbers-Dateien liest ReefVista nicht: vorher als `.xlsx` oder CSV speichern.
- API: `GET /api/export?format=xlsx|csv|xml|json&content=measurements|icp|all&scope=tank|all`,
  `POST /api/import/file/preview?name=DATEI` und `POST /api/import/file?name=DATEI&options=JSON` mit der Datei als Inhalt.

### 3.8 Aktualisieren

Neuen Stand holen (`git pull`), Backup auslösen, `Ops/deploy.sh`. Die Web-App ist danach sofort aktuell, weil der Server
`Cache-Control: no-cache` sendet; im Browser einmal neu laden. Die Mac-App wird getrennt aktualisiert (siehe 5).


Die Version ist für Server, Web-App und Mac-App dieselbe (`ReefCore/Sources/ReefCore/Version.swift` und `MARKETING_VERSION` in `Config/ReefVista.xcconfig`, ein Test hält beide gleich). Die Einstellungen beider Apps zeigen sie; `GET /api/version` liefert sie mit der API-Version. Die Mac-App warnt („Server veraltet“), wenn ihr Server älter ist, als sie braucht.

### 3.9 Fertiges Server-Archiv für den Mac (ohne Xcode)

Für einen Mac, auf dem nur der Server laufen soll, ohne Xcode und ohne Entwicklungs-Mac. Jedes Release hat
`reefvista-server-<version>-macos.tar.gz` (Apple-Chips und Intel, ab macOS 26) mit einer `.sha256`-Datei daneben.

```bash
tar -xzf reefvista-server-*-macos.tar.gz
```
```bash
cd reefvista-server-*-macos && ./install.sh
```

**Signatur:** Jede Datei eines Releases hat außerdem eine Signatur `.sig`. Ist ReefVista schon installiert, prüfst du ein neues Archiv vor dem Entpacken; das installierte Programm kennt den Schlüssel des Projekts:

```bash
~/.local/opt/reefvista/reefserver verify reefvista-server-*-macos.tar.gz
```

Nur bei einem unveränderten ReefVista-Release meldet es „Signature valid“.

`install.sh` braucht keine Administratorrechte. Es installiert Programm, Web-App und Kataloge nach `~/.local/opt/reefvista/`, richtet
den LaunchAgent `com.reefvista.server` ein (Port 8585, `--port` und `--host` ändern das) und startet ihn. Die Datenbank liegt in
`~/Library/Application Support/ReefVista/`, die tägliche Sicherung (03:00, 30 Stände) in `backups/` daneben, die Protokolle in
`~/Library/Logs/ReefVista/`. Danach die Adresse öffnen, die das Skript nennt, und den Benutzer anlegen (3.3).

- **Nicht beglaubigt:** ReefVista hat kein bezahltes Apple-Entwicklerkonto. `install.sh` entfernt deshalb die Quarantäne-Markierung
  des Downloads von den Dateien dieses Archivs, sonst startet macOS das Programm nicht.
- **Eingehende Verbindungen:** Fragt macOS, ob `reefserver` eingehende Verbindungen annehmen darf, erlauben, sonst erreichen andere
  Geräte den Server nicht.
- **Läuft, solange du angemeldet bist:** Ein LaunchAgent startet mit der Anmeldung. Für einen Mac, der ohne jemanden davor dient, die
  automatische Anmeldung einschalten.
- **Aktualisieren:** das Archiv der neuen Version entpacken und `./install.sh` noch einmal ausführen. Das Skript sichert die Datenbank
  vorher (`reefvista-before-update-…`), die Daten bleiben. Port und Adresse bleiben wie installiert, außer du gibst `--port`/`--host`
  erneut an. Startet die neue Version nicht, kommt die vorherige mit der Datenbank von vor dem Update zurück.
- **Aktualisieren aus der App:** Mit eingeschalteter Update-Prüfung (Einstellungen → Daten) zeigt ein so installierter Server bei
  einer neuen Version **Jetzt installieren**. Er lädt das Archiv von der Release-Seite, prüft die Signatur und führt dessen
  `install.sh` aus wie oben.
- **Entfernen:** `./install.sh --uninstall`. Die Datenbank bleibt.
- `Ops/deploy.sh` (3.2) nutzt dieselben Ordner und denselben Dienstnamen; ein Mac nutzt entweder den einen oder den anderen Weg. Auf einen Server, den `install.sh` eingerichtet hat, rollt `deploy.sh` nicht aus (sonst wäre **Jetzt installieren** weg). Umsteigen von `deploy.sh` auf das Archiv geht jederzeit: vorher sichern, dann `install.sh` des Archivs ausführen.

## 4. Web-App

- Im Heimnetz: `http://server.local:8585` (Name oder IP-Adresse des Servers); von außen: `https://reef.example.com`. Beide fragen
  nach der Anmeldung.
- iPhone/iPad: Adresse in Safari öffnen → Teilen → „Zum Home-Bildschirm“. Über die Heimnetz-Adresse ohne HTTPS gibt es keinen
  Offline-Betrieb.
- Sprache (Deutsch, Italienisch, Englisch), Ansichten und gewähltes Becken merkt sich jedes Gerät selbst.

## 5. Mac-App

### 5.1 Fertige App aus einem Release

Jedes Release hat `ReefVista-<version>-macos.zip` (Apple-Chips und Intel, ab macOS 26) auf der
[Release-Seite](https://github.com/reefvista/reefvista/releases), daneben eine `.sha256`-Datei zum Prüfen des Downloads.

1. ZIP entpacken und `ReefVista.app` in den Ordner „Programme“ ziehen.
2. Die App ist nicht von Apple beglaubigt (ReefVista hat kein bezahltes Entwicklerkonto), deshalb verweigert macOS den ersten Start:
   Systemeinstellungen → Datenschutz & Sicherheit öffnen, bis „ReefVista wurde blockiert …“ scrollen, „Dennoch öffnen“ wählen und
   bestätigen. macOS fragt nach jedem Update erneut.
3. Zugriff aufs lokale Netzwerk erlauben und die Verbindung einrichten wie in Schritt 3 von 5.3.

### 5.2 Updates

Ist der Server neuer als die App, zeigt die Statuszeile in der Seitenleiste „Neue Mac-App verfügbar“, und Einstellungen → Daten
nennt beide Versionen mit einem Link zur Release-Seite. App beenden, `ReefVista.app` im Ordner „Programme“ durch die neue ersetzen
und starten (noch einmal „Dennoch öffnen“, siehe 5.1; eventuell fragt macOS auch wieder nach dem lokalen Netzwerk). Einstellungen, Zwischenspeicher und Anmeldung bleiben. Selbst aktualisieren
kann sich die App nicht: Das erlaubt macOS nur signierten und beglaubigten Apps.

### 5.3 Selbst bauen

1. Persönliche Einstellungen anlegen (die Datei ist von Git ausgeschlossen):

   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   | Schlüssel | Bedeutung | Beispiel |
   |---|---|---|
   | `PRODUCT_BUNDLE_IDENTIFIER` | Bundle-ID | `com.example.ReefVista` |
   | `DEVELOPMENT_TEAM` | Apple-Team zum Signieren (auch ein kostenloses Personal Team) | `ABCDE12345` |
   | `REEFVISTA_HOME_SERVER` | Server im Heimnetz, **ohne** `http://` | `192.168.1.10:8585` |
   | `REEFVISTA_INTERNET_SERVER` | Internet-Adresse, **ohne** `https://`; leer = keine | `reef.example.com` |

   Ohne diese Datei baut Xcode eine neutrale App (`com.reefvista.app`) ohne Server-Adressen; sie fragt beim ersten Start danach.
   „//“ beginnt in xcconfig-Dateien einen Kommentar, deshalb stehen die Adressen ohne Schema.

2. Bauen und installieren (die App vorher beenden):

   ```bash
   xcodebuild -project ReefVista.xcodeproj -scheme ReefVista -configuration Release -derivedDataPath build/DerivedData.noindex build
   ```

   ```bash
   ditto build/DerivedData.noindex/Build/Products/Release/ReefVista.app /Applications/ReefVista.app
   ```

   Die Endung `.noindex` hält die Build-Kopien aus Spotlight heraus (sonst erscheint ReefVista mehrfach).

3. Beim ersten Start fragt macOS nach dem Zugriff aufs lokale Netzwerk: erlauben. Kennt die App noch keine Server-Adresse, zeigt
   sie die Ersteinrichtung: Adresse im Heimnetz eintragen und prüfen; die Internet-Adresse übernimmt sie vom Server (änderbar); bei
   einem neuen Server legt sie auch das Konto an (Benutzer und Passwort, siehe 3.3). Im Einstellungsfenster (⌘,) stehen die Verbindung
   („Automatisch“: Heimnetz, wenn erreichbar, sonst Internet-Adresse; beide mit Anmeldung), Sprache, Schriftgröße und Timer-Ton.

## 6. MCP-Server für KI-Agenten

### 6.1 Was er kann

Der Server spricht unter `/mcp` das Model Context Protocol (Transport „Streamable HTTP“, JSON-RPC 2.0, Protokollversionen
2025-06-18, 2025-03-26 und 2024-11-05). Alle Werkzeuge sind **nur lesend**; die Rechner rechnen, speichern aber nichts.

| Werkzeug | Liefert |
|---|---|
| `list_tanks` | Becken mit ID, Name, Volumen, Zahl der Messungen und ICP-Analysen |
| `get_overview` | letzter Wert je Parameter, letzte Messung, Zielbereiche, Becken-Einstellungen (Dosierung, Wasserwechsel, Salz) |
| `list_measurements` | Messungen, neueste zuerst; `since`/`until` (ISO-Datum oder Unix-Zeit), `limit` (Vorgabe 50, höchstens 1000) |
| `get_parameters` | alle Werte mit Name, Einheit, Zielbereich, Skala, ein/aus und passenden Testkits |
| `list_icp_analyses` | ICP-Analysen mit allen Elementen und Idealbereichen, `idealSource` `lab` oder `app` (Zielbereich aus den Einstellungen; bei der Einstellung „Mein Zielbereich“ dazu `labMin`/`labMax`) (`limit`, Vorgabe 20) |
| `list_salts` | Salzprofile mit Herstellerangaben und gemessenen Werten |
| `list_dosing_products` | Mittel des Dosierrechners in Gruppen; die ID ist das `agent` der Rechner |
| `calculate_dosing_correction` | Menge für Ist → Ziel, verteilt auf Tage innerhalb der Herstellergrenze |
| `calculate_dosing_consumption` | Erhaltungsdosis aus zwei Messungen und bisheriger Tagesmenge |
| `calculate_fresh_salt_water` | Gramm Salz für Frischwasser und die mitgebrachten Ca-, Mg- und KH-Werte |
| `calculate_salinity_correction` | Gramm Salz, um die Salinität im Becken anzuheben |
| `get_help` | Hilfe der Apps: Liste der Seiten oder eine Seite als Markdown (Sprache wählbar) |

Alle Werkzeuge nehmen optional `tank` (ID aus `list_tanks`); ohne Angabe gilt das erste Becken. Unix-Zeiten stehen zusätzlich als
ISO-Datum daneben (`timeISO`, `dateISO`). Einheiten: Ca, Mg, NO₃, PO₄, K in mg/l, KH in °dKH, Salinität in ‰, Temperatur in °C.

Adressen: im Heimnetz `http://server.local:8585/mcp`, von außen `https://reef.example.com/mcp`.

### 6.2 Zugang und Lese-Schlüssel

- **Jeder Agent** braucht einen Lese-Schlüssel in der Kopfzeile `Authorization: Bearer rv_…`, im Heimnetz wie über die
  Internet-Adresse (eine angemeldete Sitzung geht auch).
- **Schlüssel anlegen:** Web- oder Mac-App → Einstellungen → „KI-Agenten (MCP)“ → „Neuer Lese-Schlüssel …“, Namen vergeben (z. B.
  das Gerät oder den Agenten). Der Schlüssel wird **nur einmal** angezeigt, zusammen mit einem fertigen Befehl für Claude Code. Der
  Server speichert nur einen Hash.
- In der Liste stehen Name, Anlegedatum und letzte Benutzung; „Zurücknehmen“ sperrt den Schlüssel sofort.
- Ein Schlüssel öffnet nur `/mcp`, nie die übrige API (`/api/…`).
- Aufrufe aus fremden Webseiten (Kopfzeile `Origin` mit fremdem Host) lehnt der Server ab.

### 6.3 Claude Code

Im Heimnetz (Schlüssel aus 6.2):

```bash
claude mcp add --transport http reefvista http://server.local:8585/mcp --header "Authorization: Bearer rv_DEIN_SCHLÜSSEL"
```

Von unterwegs:

```bash
claude mcp add --transport http reefvista https://reef.example.com/mcp --header "Authorization: Bearer rv_DEIN_SCHLÜSSEL"
```

Prüfen mit `claude mcp list`; in einer Sitzung zeigt `/mcp` den Server und seine Werkzeuge. Mit `--scope user` gilt der Eintrag für
alle Projekte, sonst nur für das aktuelle.

### 6.4 Claude Desktop

Claude Desktop startet in seiner Konfiguration nur lokale Programme. Für einen MCP-Server im Netz dient das npm-Paket `mcp-remote`
als Brücke; `npx` lädt es beim ersten Start (Node.js nötig).

Datei: `~/Library/Application Support/Claude/claude_desktop_config.json` (in Claude Desktop: Einstellungen → Entwickler →
„Konfiguration bearbeiten“).

Im Heimnetz, mit Lese-Schlüssel:

```json
{
  "mcpServers": {
    "reefvista": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "http://server.local:8585/mcp", "--allow-http", "--header", "Authorization:${REEFVISTA_AUTH}"],
      "env": { "REEFVISTA_AUTH": "Bearer rv_DEIN_SCHLÜSSEL" }
    }
  }
}
```

`--allow-http` ist nötig, weil `mcp-remote` sonst nur HTTPS-Adressen annimmt.

Über die Internet-Adresse, mit Lese-Schlüssel:

```json
{
  "mcpServers": {
    "reefvista": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "https://reef.example.com/mcp", "--header", "Authorization:${REEFVISTA_AUTH}"],
      "env": { "REEFVISTA_AUTH": "Bearer rv_DEIN_SCHLÜSSEL" }
    }
  }
}
```

Der Schlüssel steht in einer Umgebungsvariable, weil Leerzeichen in den Argumenten auf manchen Systemen Probleme machen. Gibt es
schon einen Abschnitt `mcpServers`, nur den Block `"reefvista": { … }` ergänzen, mit einem Komma zum vorigen Eintrag. Danach Claude
Desktop mit ⌘Q beenden und neu öffnen; die Werkzeuge erscheinen im Eingabefeld unter dem Werkzeug-Symbol.

Hinweise:
- Der Schlüssel steht im Klartext in der Datei. Gerät verloren oder Datei weitergegeben: Schlüssel in ReefVista zurücknehmen.
- „Benutzerdefinierter Connector“ in den Claude-Einstellungen passt nicht. Diese Verbindungen laufen über die Server von Anthropic,
  erreichen also kein Heimnetz, und erwarten von außen OAuth statt eines Schlüssels.

### 6.5 Andere Clients und Test von Hand

Jeder MCP-Client mit „Streamable HTTP“ funktioniert mit der Adresse und der Kopfzeile `Authorization`. Test mit `curl`:

```bash
curl -s -H 'Content-Type: application/json' -H 'Authorization: Bearer rv_DEIN_SCHLÜSSEL' http://server.local:8585/mcp -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

```bash
curl -s -H 'Content-Type: application/json' -H 'Authorization: Bearer rv_DEIN_SCHLÜSSEL' http://server.local:8585/mcp -d '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_overview","arguments":{}}}'
```

Der Server antwortet immer mit JSON (kein Event-Stream); `GET /mcp` ergibt 405.

## 7. Testinstallation neben der echten

Ein zweiter Checkout des Repositorys lässt sich mit eigener Datenbank starten, ohne die echten Daten zu berühren:

```bash
cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/reefvista-test.sqlite --web Public --data Data
```

Web-App: `http://127.0.0.1:8586` (nur auf diesem Mac). Eine Debug-Version der Mac-App verbindet sich damit über den Startparameter
`-connection.home`:

```bash
open -n build/DerivedData.noindex/Build/Products/Debug/ReefVista.app --args -connection.home http://127.0.0.1:8586
```

## 8. Linux: Desktop-App und Server

### 8.1 Desktop-App

`Linux/client/reefvista.py` ist ein kleines GNOME-Programm (Python, GTK 4, libadwaita, WebKitGTK 6). Wie die Mac-App hat es keine
eigenen Daten: Es zeigt die Web-App deines Servers in einem eigenen Fenster. Den Server wählt es wie die Mac-App („Automatisch“:
die Heimadresse, wenn sie binnen 2 Sekunden antwortet, sonst die Internet-Adresse), du bleibst angemeldet, Exporte
sicherst du über einen Speichern-Dialog, Links zu anderen Seiten öffnen sich im Standardbrowser, Zoom (Strg + / Strg − / Strg 0)
und Fenstergröße bleiben erhalten. Einen Offline-Modus gibt es nicht.

1. Pakete (Ubuntu/Debian; Fedora: `python3-gobject gtk4 libadwaita webkitgtk6.0`):

   ```bash
   sudo apt install python3-gi gir1.2-gtk-4.0 gir1.2-adw-1 gir1.2-webkit-6.0
   ```

2. Für den eigenen Benutzer installieren (ohne root; Programm in `~/.local/opt/reefvista-client`, Starter `~/.local/bin/reefvista`,
   Eintrag im Anwendungsmenü):

   ```bash
   Linux/install-client.sh
   ```

3. Beim ersten Start fragt die App nach den Adressen (z. B. `http://server.local:8585` und `https://reef.example.com`) und kann sie
   prüfen; später über das Menü → „Verbindung …“. Einstellungen: `~/.config/reefvista/client.json`; Anmeldung und Web-Daten:
   `~/.local/share/reefvista-client`. Die Sprache folgt dem System (Deutsch, Italienisch, Englisch). Entfernen: `Linux/install-client.sh --uninstall`.

### 8.2 Server unter Linux

`reefserver` baut auch unter Linux (geprüft mit Ubuntu 26.04, ARM64). Statt der macOS-Module nimmt er das SQLite und zlib des
Systems und swift-crypto für die Hashes; alles andere ist gleich.

**Fertiges Archiv (ohne Swift).** `reefvista-server-<version>-linux-<arch>.tar.gz` enthält das gebaute Programm, die Web-App, die
Kataloge und `install.sh`. Das System braucht nur systemd und die Bibliotheken SQLite, zlib und libcurl, die die meisten
Systeme haben (`install.sh` nennt fehlende); keine Oberfläche, es läuft also auch auf einem reinen Server ohne grafische Oberfläche:

```bash
tar -xzf reefvista-server-<version>-linux-<arch>.tar.gz
cd reefvista-server-<version>-linux-<arch>
./install.sh --port 8585
```

**Signatur:** Jede Datei eines Releases hat außerdem eine Signatur `.sig`. Ist ReefVista schon installiert, prüfst du ein neues Archiv vor dem Entpacken; das installierte Programm kennt den Schlüssel des Projekts:

```bash
~/.local/opt/reefvista/reefserver verify reefvista-server-*-linux-*.tar.gz
```

Nur bei einem unveränderten ReefVista-Release meldet es „Signature valid“.

Es installiert wie Schritt 2 unten und setzt zusätzlich `loginctl enable-linger` (der Server läuft ab dem Start ohne Anmeldung;
abschalten mit `--no-linger`). Das `install.sh` eines neueren Archivs aktualisiert: Programm, Web-App und Kataloge werden ersetzt,
die Datenbank bleibt und wird vorher nach `~/.local/share/ReefVista/backups` kopiert; Port und Adresse bleiben wie installiert, und
startet die neue Version nicht, kommt die vorherige mit der Datenbank von vor dem Update zurück. **Jetzt installieren** unter
Einstellungen → Daten macht dasselbe aus der App (mit eingeschalteter Update-Prüfung): laden, Signatur prüfen, dann das
`install.sh` des Archivs. Gebaut wird das Archiv mit
`Linux/package-server.sh` auf der ältesten Distribution, auf der es laufen soll (es nutzt die Bibliotheken dieses Systems).

**Aus dem Quellcode:**

1. Swift 6.2 oder neuer von swift.org, z. B. mit [swiftly](https://www.swift.org/install/linux/) (installiert in deinen
   Benutzerordner); swiftly nennt die Systempakete, die es braucht. Dazu:

   ```bash
   sudo apt install libsqlite3-dev zlib1g-dev pkg-config
   ```

2. Bauen und als systemd-Benutzerdienst installieren (`~/.local/opt/reefvista`, Datenbank `~/.local/share/ReefVista/reefvista.sqlite`):

   ```bash
   Linux/install-server.sh --port 8585
   ```

   Das Skript baut mit statisch gelinkter Swift-Laufzeit und im C-Locale (SwiftPM kann die übersetzte Versionsausgabe von GNU ld nicht
   lesen). Status und Protokoll: `systemctl --user status reefvista-server`, `journalctl --user -u reefvista-server`. Damit der Dienst
   auch ohne angemeldeten Benutzer läuft: `loginctl enable-linger $USER`. Entfernen: `Linux/install-server.sh --uninstall`.

3. Erster Start: `http://<Linux-Rechner>:8585` öffnen und den Benutzer anlegen (siehe 3.3). Auf einem Server, den du nur über das
   Internet erreichst, legst du ihn dort an: `~/.local/opt/reefvista/reefserver user NAME`. Der Dienst sichert die Datenbank täglich nach
   `~/.local/share/ReefVista/backups` (siehe 3.5). Die Tests laufen auch unter Linux: `cd ReefCore && swift test`, `cd Server && swift test`.

## 9. Docker (NAS, Raspberry Pi, jeder Server; Windows und Mac mit Docker Desktop)

Der Server läuft auch als Container (`linux/amd64` und `linux/arm64`). Das Image enthält Programm, Web-App und Kataloge; Datenbank und
Sicherungen liegen im Volume `/data`. Das Image ist als `ghcr.io/reefvista/reefvista` veröffentlicht (`:latest`: das neueste
Release, `:2026.12`: das neueste dieses Monats, `:beta`: auch Vorabversionen). Du brauchst nur `compose.yaml` in einem leeren Ordner (Docker oder ein verträgliches Werkzeug,
z. B. Docker Desktop, OrbStack, Podman):

```bash
mkdir reefvista && cd reefvista
curl -O https://raw.githubusercontent.com/reefvista/reefvista/main/compose.yaml
docker compose up -d
```

Willst du das Image selbst bauen, nimm `build: .` in der `compose.yaml` eines Abzugs dieses Repositorys.

Danach `http://<dieser Rechner>:8585` öffnen und den Benutzer anlegen (siehe 3.3). Auf einem gemieteten Server im Internet legst du
ihn stattdessen im Container an: `docker compose exec reefvista /opt/reefvista/reefserver user NAME`. `compose.yaml` im Hauptordner legt Port, Zeitzone
(`TZ`, für die Datumsangaben und die tägliche Sicherung um 03:00) und Volume fest; nach einem Neustart des Rechners läuft der Container
wieder (`restart: unless-stopped`).

- **Daten:** Datenbank `/data/reefvista.sqlite`, tägliche Sicherungen in `/data/backups` (30 bleiben, `REEFVISTA_BACKUP_KEEP`), dazu eine
  Kopie vor jeder Umstellung der Datenbank. Sofort sichern: `docker compose exec reefvista /opt/reefvista/reefserver backup`. Ein eigener
  Ordner statt des Volumes muss dem Benutzer 1000 gehören (`sudo chown 1000:1000 <Ordner>`).
- **Adressen der Geräte:** Docker leitet Verbindungen über seine eigene, private Adresse weiter. Der Server sieht daher jeden Zugriff
  auf Port 8585 als Zugriff aus dem privaten Netz, auch einen aus dem Internet. Auf einem Rechner, der aus dem Internet erreichbar ist,
  Port 8585 deshalb nie veröffentlichen, bevor der Benutzer angelegt ist (oder ihn mit `reefserver user NAME` im Container anlegen).
- **Einstellungen:** die Umgebungsvariablen aus 3.5 (z. B. `REEFVISTA_BACKUP_KEEP`, `REEFVISTA_ALLOWED_HOSTS`). Den Port links bei
  `ports` ändern, nicht `REEFVISTA_PORT` (die Statusprüfung nutzt im Container 8585).
- **Aktualisieren:** vorher sichern (`docker compose exec reefvista /opt/reefvista/reefserver backup`, siehe oben), dann `docker compose pull && docker compose up -d` (selbst gebaut: `docker compose up -d --build` mit einem neueren Abzug).
- **Umstieg von der öffentlichen Beta:** In deiner `compose.yaml` steht noch das Image `…/reefvista:beta`. Es bekommt auch dieses Release und später jede Vorabversion. Willst du nur fertige Releases, ändere es in `…/reefvista:latest` und aktualisiere wie oben.
- **Aktualisieren ohne Compose** (mit `docker run` gestartet): sichern (`docker exec <Container> /opt/reefvista/reefserver backup`), `docker pull ghcr.io/reefvista/reefvista:latest`, `docker stop <Container> && docker rm <Container>`, dann derselbe `docker run`-Befehl wie bei der Installation, mit demselben Volume für `/data`. Auf einem NAS (Synology Container Manager, QNAP, Unraid): das neue Image holen, dann das Projekt bzw. den Container neu erstellen; die Daten bleiben im Volume. Bei Podman `podman` statt `docker` schreiben (`podman compose` für Compose).
- **Von außen mit HTTPS:** `docker/compose.caddy.yaml` ergänzt Caddy mit einem Zertifikat von Let's Encrypt (eine Domain, die auf diesen
  Rechner zeigt, Ports 80 und 443 weitergeleitet): `cd docker && REEFVISTA_DOMAIN=reef.example.com docker compose -f compose.caddy.yaml up -d`.
  Port 8585 ist dort nur auf diesem Rechner offen (`127.0.0.1:8585:8585`), denn Docker zeigt jeden Besucher als private Adresse und die
  Ersteinrichtung wäre sonst aus dem Internet möglich. Den Benutzer im Browser auf diesem Rechner (`http://localhost:8585`) oder mit
  `reefserver user NAME` (oben) anlegen. Zu Hause darfst du danach `8585:8585` schreiben, damit die Geräte im Heimnetz den Server
  direkt erreichen; auf einem gemieteten Server nie.
- **Windows:** Docker Desktop (WSL 2). Docker Desktop mit der Anmeldung starten lassen und den Port in der Windows-Firewall fürs Heimnetz
  freigeben, damit Handy und Tablet ihn erreichen. Der PC muss laufen, solange die App genutzt wird.
- **Synology, QNAP, Unraid:** ein Compose-Projekt (z. B. Container Manager → Projekt) mit derselben `compose.yaml`.

## 10. Home-Assistant-App

Unter Home Assistant OS (oder Supervised) läuft ReefVista als App und öffnet sich in der Seitenleiste von Home Assistant, ohne zweite
Anmeldung (Ingress). Installiert wird es aus dem App-Repository `https://github.com/reefvista/home-assistant-addon`: unter
**Einstellungen → Apps → App installieren → ⋮ → Repositorys** eintragen (oder [diesen Link](https://my.home-assistant.io/redirect/supervisor_app/?app=4d7c3219_reefvista&repository_url=https%3A%2F%2Fgithub.com%2Freefvista%2Fhome-assistant-addon) öffnen, der das in deinem Home
Assistant erledigt), dann **ReefVista** installieren. Die App-Dateien liegen hier in `homeassistant/` und werden mit jedem Release
dorthin kopiert (`reefvista/DOCS.md` ist die Doku, die Home Assistant anzeigt).

- **Anmeldung:** Anfragen vom Ingress-Proxy von Home Assistant (`REEFVISTA_INGRESS_PROXY`, immer `172.30.32.2`) brauchen keine
  ReefVista-Anmeldung; der Server vertraut der Adresse der Verbindung, nicht Kopfzeilen. Alles andere braucht die Anmeldung,
  wie bei jedem ReefVista-Server.
- **Außerhalb von Home Assistant:** Der Port `8585/tcp` der App ist anfangs aus. Freigegeben bedient er die Mac-App, den MCP-Server und
  Browser, immer mit der ReefVista-Anmeldung.
- **Unterwegs:** Über den Fernzugriff von Home Assistant selbst (Home Assistant Cloud oder dessen HTTPS-Adresse) öffnet sich ReefVista wie
  zu Hause in der Seitenleiste. Der Port spricht nur HTTP – nicht ins Internet weiterleiten; für Mac-App oder MCP unterwegs ein VPN (z. B.
  die Tailscale-App) oder einen Reverse Proxy mit HTTPS vor dem Port nutzen (Abschnitt 3.4). Beide brauchen den Port der App, nur im
  Heimnetz freigegeben:
  - **Tailscale-App:** installieren, in ihrer Weboberfläche bei Tailscale anmelden, Tailscale mit demselben Konto auf Mac oder
    iPhone installieren und `http://<tailscale-adresse>:8585` öffnen – die Adresse `100.x.y.z` oder der kurze Name ohne Punkte; ein voller
    Name `….ts.net` erst, wenn er unter **Einstellungen → Server-Adressen** eingetragen ist.
  - **App Nginx Proxy Manager** (braucht die MariaDB-App): ein Name für den Anschluss (eigene Domain oder die DuckDNS-App), Ports
    80 und 443 im Router auf Home Assistant weitergeleitet, ein Proxy Host `reef.example.com` → IP von Home Assistant, Port `8585`, mit
    Let's-Encrypt-Zertifikat und **Force SSL**. Ports 80/443 bedient nur eine App (nicht zusammen mit der App NGINX SSL Proxy).
    Die Adresse `https://reef.example.com` unter **Einstellungen → Server-Adressen** als Internet-Adresse eintragen, sonst lehnt der
    Server die Anfragen mit diesem Namen ab (siehe 3.4).
- **Daten:** `/data` der App, Teil jeder Home-Assistant-Sicherung (die App hält während der Sicherung an: `backup: cold`).
- **Image:** `docker build --target addon .` (läuft als root wie Apps üblich; `/data` des Supervisors gehört root).
