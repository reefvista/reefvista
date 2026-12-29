**English** · [Deutsch](installation.de.md) · [Italiano](installation.it.md)

# ReefVista – installing the server, the apps and the MCP server

Replace the example values (`my-server`, `server.local`, `reef.example.com`, `com.example.ReefVista` …) with your own.

## 1. Overview

| Part | What | Where |
|---|---|---|
| **Server** `reefserver` | Swift program (Hummingbird): SQLite database, JSON API, web app, MCP server | a Mac on the home network, port 8585 |
| **Web app** | HTML/CSS/JS, served by the server | any browser; on iPhone/iPad “Add to Home Screen” |
| **Mac app** `ReefVista.app` | SwiftUI client of the JSON API, keeps calculating offline | `/Applications` |
| **Linux app** | GNOME window around the web app (GTK 4, WebKitGTK), see 8 | Linux desktop |
| **Docker image** | the server as a container for NAS, Raspberry Pi or any server, see 9 | Docker, Docker Desktop |
| **MCP server** | read-only access for AI agents at `/mcp` | part of the server, no separate service |

Typical setup: the server runs permanently on a Mac on the home network (e.g. a Mac mini). It is built on a development Mac and
copied to the server over SSH. Optionally, a reverse proxy with HTTPS (e.g. Apache, nginx, Caddy) makes it reachable from outside.

## 2. Requirements

- macOS 26 on the development Mac and the server.
- Xcode 27 (with Swift) on the development Mac. The server needs no Xcode; the finished program is copied there.
- SSH access from the development Mac to the server with a key (no password prompt), plus `rsync` (part of macOS).
- Only for access from outside: a reverse proxy with an HTTPS certificate (your choice, see 3.4) and a DNS name.
- Server on a Mac without Xcode and SSH: ready-made archive, see 3.9.
- Linux instead of macOS: see 8.
- Only for Claude Desktop: Node.js (for `npx mcp-remote`, see 6.4).

## 3. Server

### 3.1 Try it locally

```bash
cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/test.sqlite --web Public --data Data
```

Then open `http://127.0.0.1:8586` in the browser. A new database starts with one tank (“My tank”, 100 l), a salt catalogue, a
catalogue of dosing systems (manufacturer statements) and step-by-step water test instructions – without measurements.

`reefserver` command line:

| Command | Purpose |
|---|---|
| `reefserver serve [--host 0.0.0.0] [--port 8585] [--db PATH] [--web FOLDER] [--data FOLDER] [--backup-dir FOLDER]` | Start the server. Defaults: database `~/Library/Application Support/ReefVista/reefvista.sqlite`, web app and catalogues from `Public/` and `Data/` next to the program. All options: 3.5. |
| `reefserver user NAME [--db PATH]` | Create a user or set a new password for signing in (ends all sessions of that user). The first account is normally created in the first-time setup (3.3); on a server on the internet, with this command. |
| `reefserver import [--output seed.json] [--copy FOLDER] [--tank NAME]` | Convert an AquaCalculator database (copy) into a seed file (older way, see 3.6). |
| `reefserver load seed.json [--db PATH]` | Load a seed file. |
| `reefserver backup [--db PATH] [--to FOLDER] [--keep 30]` | Back up the database now (3.5). |
| `reefserver verify FILE` | Check the signature of a downloaded release file (3.9). |
| `reefserver version` | Show the version of the server and its API version. |

### 3.2 Deploy to the server

1. In the project folder, create `Ops/local.env` from the template (the file is excluded from Git):

   ```bash
   cp Ops/local.env.example Ops/local.env
   ```

   | Key | Meaning | Example |
   |---|---|---|
   | `HOST` | SSH name of the server | `my-server` |
   | `LABEL` | Name of the LaunchAgent (backup by hand: `<LABEL>-backup-manual`); empty = `com.reefvista.server` | `com.reefvista.server` |
   | `BACKUP_DIR` | Backup folder on the server (`$HOME` is expanded there) | `'$HOME/Library/Application Support/ReefVista/backups'` |
   | `PROXY` | Access from outside: `none` (default, no proxy or your own, see 3.4) or `apache` (the script generates an Apache vhost) | `none` |
   | `DOMAIN` | HTTPS name from outside: with `PROXY=apache` the vhost's name; the server always accepts it as an allowed host name (for any proxy that passes the name on, see 3.4) | `reef.example.com` |
   | `APACHE_INCLUDES` | Only with `PROXY=apache`: include files for the vhost (proxy and SSL settings), separated by spaces | `/private/etc/apache2/other/ssl.inc` |

2. Deploy:

   ```bash
   Ops/deploy.sh
   ```

   The script builds `reefserver` in release mode and copies the program, `Public/` (web app) and `Data/` (catalogues) to
   `~/.local/opt/reefvista/` on the server. From the templates it creates the LaunchAgents
   (`~/Library/LaunchAgents/<LABEL>.plist` and `<LABEL>-backup-manual.plist`), with `PROXY=apache` also the Apache vhost, restarts the
   service and checks `http://127.0.0.1:8585/api/health`. It ends with `ok — reefserver running`. If `LABEL` has changed, the
   script removes the ReefVista service under the old name, so that two servers do not compete for port 8585.

3. **Make a backup before every new deployment.** The database stays in place, but a schema change at start-up cannot be undone:

   ```bash
   ssh my-server 'launchctl kickstart gui/$(id -u)/com.reefvista.server-backup-manual'
   ```

The service runs as a LaunchAgent of the signed-in user (`KeepAlive`, restarts after a crash or reboot):
`~/.local/opt/reefvista/reefserver serve --host 0.0.0.0 --port 8585`, logs in `~/Library/Logs/ReefVista/server.log` and
`server.err.log`. Restart:

```bash
ssh my-server 'launchctl kickstart -k gui/$(id -u)/com.reefvista.server'
```

### 3.3 First-time setup

A new server has no user and no addresses. The first time the web app is opened on the home network (e.g.
`http://server.local:8585`), it shows the first-time setup:

- **User and password** (at least 10 characters) – the account for signing in, on the home network as through the internet address.
- **Address on the home network** – prefilled with the address in use.
- **Internet address** (optional) – only if the server is reachable from outside through an HTTPS proxy (3.4).
- **Anonymous usage statistics** (optional, off unless ticked) – once a week a random ID, version, kind of installation, app
  language, processor and yes/no per area in use go to `stats.reefvista.com`, never values or names ([privacy policy](https://reefvista.com/privacy.html#usage-statistics)). Settings →
  “Anonymous usage statistics” shows the exact report and switches it off again; a server set up earlier asks once in the overview.

The setup is possible only once and only directly from a private network (e.g. `192.168.x.x`, `10.x.x.x`, `172.16–31.x.x`, the
server itself, a Tailscale address `100.x.y.z`, local IPv6 addresses), never through the proxy. Afterwards the browser is signed in
right away. Before signing in, only clients in a private network see the stored addresses. The Mac app offers the same setup on its
first start (see 5). The addresses can be changed later in the web app under Settings → “Server addresses”.

On a rented server on the internet (VPS) the setup is not possible: create the user on the server itself with `reefserver user NAME`
(Linux 8, Docker 9), sign in and enter the addresses under Settings → “Server addresses”.

### 3.4 Access from outside (optional) and sign-in

Without further steps the server is only reachable on the home network. For access from the internet, put a reverse proxy with
HTTPS in front of the server. Which one is up to you (Apache, nginx, Caddy, a tunnel service …). It must:

- offer HTTPS with a valid certificate and forward every path to `http://127.0.0.1:8585`, including `/mcp`;
- set the header `X-Forwarded-For` – this is how `reefserver` recognises requests from outside (no first-time setup through the
  proxy) and tells clients apart for the sign-in lock;
- set `X-Forwarded-Proto: https` (otherwise the session cookie is not marked "secure") and pass on the original host (`Host` or
  `X-Forwarded-Host`; the MCP server uses it to check where browser requests come from).
- If the proxy passes the public name on as `Host` (Caddy, nginx with `proxy_set_header Host $host`, Nginx Proxy Manager, tunnel
  services), the server must know it: enter the internet address under Settings → "Server addresses" or set `--allowed-hosts`.
  Otherwise it refuses the requests (protection against foreign pages that pose as your server); the log then names the host.
  A proxy that sends its own host (Apache without `ProxyPreserveHost`) does not need this.

> **Important:** never forward port 8585 directly in the router, and do not use a path that does not set `X-Forwarded-For`. Port
> 8585 speaks plain HTTP: passwords and session cookies would cross the internet unencrypted.

**Apache (supported by the deploy script):** in `Ops/local.env` set `PROXY=apache`, `DOMAIN` and `APACHE_INCLUDES` and run
`Ops/deploy.sh`. Then once, and after changes to the vhost (needs `sudo` on the server, so run it yourself):

```bash
ssh -t my-server 'bash ~/.local/opt/reefvista/setup-apache.sh'
```

It copies `<DOMAIN>.conf` to `/etc/apache2/other/`, checks the configuration and reloads Apache. Apache sets `X-Forwarded-For`
by itself; `X-Forwarded-Proto` and the host come from the include files, e.g.:

```apache
ProxyPreserveHost On
RequestHeader set X-Forwarded-Proto "https"
```

If you later switch to `PROXY=none`, remove `<DOMAIN>.conf` from `/etc/apache2/other/` by hand.

**nginx** (excerpt of a `server` block with HTTPS, set up by hand):

```nginx
location / {
    proxy_pass http://127.0.0.1:8585;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

**Caddy** (`Caddyfile`; Caddy obtains the certificate and sets the headers by itself):

```
reef.example.com {
    reverse_proxy 127.0.0.1:8585
}
```

With a tunnel service, check that it sets `X-Forwarded-For`.

The account for signing in (required for every request to the data) is created in the first-time setup (3.3). To reset a forgotten password or add another user:

```bash
ssh -t my-server '~/.local/opt/reefvista/reefserver user NAME'
```

Rules:
- Every request to the data needs a sign-in, on the home network as through the internet address: the API needs a session (sign-in
  in the app, cookie `reefvista_session`, 400 days), the MCP server a read key (see 6.2) or a session. Open without sign-in: the
  pages of the web app, `/api/health`, `/api/version`, the first-time setup and the sign-in itself.
- Other programs that read the JSON API (e.g. a wiki, `curl`) need a session cookie too; better use the MCP server with a read key.
- After 5 failed attempts, signing in is locked for 15 minutes.
- The password can also be changed in the app under Settings → Sign-in.

### 3.5 Backup

The server backs up the database itself daily at 03:00 into `BACKUP_DIR` (`--backup-dir`), even while it is writing, checks the copy
and keeps the last 30 snapshots (`reefvista-YYYY-MM-DD_HHMM.sqlite`). Backups by hand (LaunchAgent `<LABEL>-backup-manual`, started with
`launchctl kickstart`, see above; it runs `reefserver backup`) are named `reefvista-manual-YYYY-MM-DD_HHMM.sqlite` and kept separately
(the last 20), so they never push out daily ones. Until December 2026 a LaunchAgent `<LABEL>-backup` with a script made the backups;
`deploy.sh` removes both. To restore: stop the service, copy a snapshot back as `reefvista.sqlite`, start the service.

**Backups by the server itself** (all systems, also Docker and Linux): `reefserver serve --backup-dir <folder>` makes a backup every
day at 03:00 local time (`--backup-at HH:MM`, time zone from `TZ`) and keeps the last 30 (`--backup-keep N`; a number set in the app under Settings → Backup, at least 7, takes its place). `reefserver backup
[--to <folder>] [--keep 30] [--prefix reefvista-]` makes one right away, also while the server runs (e.g. before an update or from a
cron job); without `--to` it writes into `backups` next to the database. Before a database of an older version is migrated, the server
copies it to `reefvista-before-v<version>-….sqlite` in that folder (the last 10 are kept); the migration runs in one transaction, so a
failure leaves the database as it was. Every copy is a single, checked SQLite file. The Linux service (8.2) backs up daily into
`~/.local/share/ReefVista/backups`.

The server writes backups and the database readable for its own user only (files `600`, new folders `700`). In the app,
**Settings → Backup** lists the backups in the folder of `--backup-dir` (without the option, the folder `backups` next to the database),
makes one right away with “Back up now” (`reefvista-manual-…`, the last 20 are kept) and downloads a copy **without login data**
(no users, sessions or MCP keys; a server started with it asks for a user and password like a new installation).
Deleting and restoring are done on the server only.

**Settings as environment variables** (e.g. for containers): every option of `reefserver serve` can also be given as
`REEFVISTA_<NAME>`, the command line goes first:

| Variable | Option | Default |
|---|---|---|
| `REEFVISTA_HOST`, `REEFVISTA_PORT` | `--host`, `--port` | `0.0.0.0`, `8585` |
| `REEFVISTA_DB` | `--db` | macOS `~/Library/Application Support/ReefVista/reefvista.sqlite`, Linux `$XDG_DATA_HOME/ReefVista/reefvista.sqlite` |
| `REEFVISTA_WEB`, `REEFVISTA_DATA` | `--web`, `--data` | `Public` and `Data` next to the program |
| `REEFVISTA_BACKUP_DIR`, `REEFVISTA_BACKUP_AT`, `REEFVISTA_BACKUP_KEEP` | `--backup-dir`, `--backup-at`, `--backup-keep` | none (no daily backup), `03:00`, `30` |
| `REEFVISTA_ALLOWED_HOSTS` | `--allowed-hosts` | further host names, separated by commas |
| `REEFVISTA_INGRESS_PROXY` | `--ingress-proxy` | address of the Home Assistant ingress proxy; its requests need no login (section 10) |


### 3.6 Take over data from AquaCalculator

In the web or Mac app under Settings → “Export and import” → “Import from AquaCalculator”. AquaCalculator itself is never changed; the app only reads a
copy of `aCalc.sqlite`, `aCalc.sqlite-wal` and `aCalc.sqlite-shm`. On the Mac they are in
`~/Library/Containers/com.thallos.de.aCalcAbo/Data/Library/Application Support/AquaCalculator`.
In the Finder the folder `com.thallos.de.aCalcAbo` shows up as just “AquaCalculator”; with ⌘⇧G and this path you get there directly.

In the dialog you choose:
- each tank, as a new tank or into an existing one;
- measurements and ICP analyses;
- converting calcium and magnesium from ppm to mg/l (× 1.023, only for Salifert tests);
- salts and dosing profiles.

Existing measurements stay; nothing is deleted.

### 3.7 Export and import (Excel, CSV, XML, JSON)

In the web or Mac app under Settings → “Export and import”. Importing is also available directly in the measurements
(“Import from file …”) and in the “Import ICP analysis” dialog (“Choose CSV file …” instead of the analysis ID).

- **Export:** measurements, ICP analyses or both (not with CSV, which holds one table), of the shown tank or of all tanks, as Excel
  (`.xlsx`, one sheet each, dates as real Excel dates), CSV (German and Italian: semicolon and decimal comma; English: comma and
  point), XML or JSON. Column headers are in the app language with unit, e.g. “Calcium (mg/l)”; ICP analyses have one row per
  analysis and one column per element. XML and JSON keep everything (also the labs' ideal ranges).
- **Import:** the same formats, also files of other apps and spreadsheets. Columns are recognised by name in German, Italian and
  English (also short forms such as Ca, NO3, KH, dKH) with the unit in the header (KH in meq/l or ppm, °F, µg/l are converted).
  Dates such as `2025-03-12 19:30`, `12.03.2025` or with a separate time column. Before anything is taken over, a preview shows the
  counts, the recognised columns, notes on unreadable rows and the tank for each tank name in the file (an existing one or a new
  one).
- **ICP or measurements:** the headers decide, per table (Excel sheet, CSV file). A table with a “Lab” column or with at least four
  elements only a lab measures (e.g. sodium, lithium, barium, molybdenum) counts as ICP analyses; otherwise as measurements. If ICP
  analyses have no sampling date, the analysis date is used. ReefVista recognises the CSV export of the Tropic Marin and
  Fauna Marin labs (`icp-analysis-<number>-de.csv`, both in the same format) with lab, analysis number, sample ID and link, and the CSV export of the ATI lab (`analysis-<number>.csv`, one row per element; ATI's PO₄ counts as total phosphate); a 0 in ICP values counts as “not detectable”.
- Measurements that already exist (same tank, at most 60 s apart) and ICP analyses that already exist are skipped; nothing is
  overwritten or deleted. Old `.xls` and Numbers files are not read: save them as `.xlsx` or CSV first.
- API: `GET /api/export?format=xlsx|csv|xml|json&content=measurements|icp|all&scope=tank|all`,
  `POST /api/import/file/preview?name=FILE` and `POST /api/import/file?name=FILE&options=JSON` with the file as body.

### 3.8 Update

Get the new version (`git pull`), make a backup, run `Ops/deploy.sh`. The web app is up to date right away because the server sends
`Cache-Control: no-cache`; reload the page once. The Mac app is updated separately (see 5).


The version is the same for server, web app and Mac app (`ReefCore/Sources/ReefCore/Version.swift` and `MARKETING_VERSION` in `Config/ReefVista.xcconfig`, a test keeps them equal). The settings of both apps show it; `GET /api/version` returns it together with the API version. The Mac app warns (“Server out of date”) when its server is older than it needs.

### 3.9 Ready-made server archive for the Mac (no Xcode)

For a Mac that should only run the server, without Xcode and without a development Mac. Every release has
`reefvista-server-<version>-macos.tar.gz` (Apple chips and Intel, macOS 26 or later) with a `.sha256` file next to it.

```bash
tar -xzf reefvista-server-*-macos.tar.gz
```
```bash
cd reefvista-server-*-macos && ./install.sh
```

**Signature:** every file of a release also has a `.sig` signature. With ReefVista already installed, check a new archive before unpacking it; the installed program knows the project's key:

```bash
~/.local/opt/reefvista/reefserver verify reefvista-server-*-macos.tar.gz
```

It says “Signature valid” only for an unchanged ReefVista release.

`install.sh` needs no administrator rights. It installs the program, web app and catalogues into `~/.local/opt/reefvista/`, sets up
the LaunchAgent `com.reefvista.server` (port 8585, change it with `--port` and `--host`) and starts it. The database is in
`~/Library/Application Support/ReefVista/`, the daily backup (03:00, 30 kept) in `backups/` next to it, the logs in
`~/Library/Logs/ReefVista/`. Then open the address the script prints and create the user (3.3).

- **Not notarized:** ReefVista has no paid Apple developer account. So `install.sh` removes the download's quarantine mark from the
  files of this archive, otherwise macOS does not start the program.
- **Incoming connections:** if macOS asks whether `reefserver` may accept incoming connections, allow it, otherwise other devices cannot
  reach the server.
- **Runs while you are logged in:** a LaunchAgent starts with the login. For a Mac that serves without anyone at it, turn on
  automatic login.
- **Update:** unpack the archive of the new version and run `./install.sh` again. The script backs up the database first
  (`reefvista-before-update-…`), the data stays. Port and address stay as installed unless you give `--port`/`--host` again. If the
  new version does not start, the previous one comes back with the database from before the update.
- **Update from the app:** with the update check on (Settings → Data), a server installed this way shows **Install now** for a new
  version. It downloads the archive from the release page, checks its signature, and runs its `install.sh` as above.
- **Remove:** `./install.sh --uninstall`. The database stays.
- `Ops/deploy.sh` (3.2) uses the same folders and service name; a Mac uses one way or the other. `deploy.sh` does not deploy to a server set up by `install.sh` (that would remove **Install now**). Switching from `deploy.sh` to the archive works at any time: make a backup, then run `install.sh` of the archive.

## 4. Web app

- On the home network: `http://server.local:8585` (name or IP address of the server); from outside: `https://reef.example.com`.
  Both ask for the sign-in.
- iPhone/iPad: open the address in Safari → Share → “Add to Home Screen”. Through the home-network address without HTTPS there is
  no offline mode.
- Each device remembers its own language (German, Italian, English), views and selected tank.

## 5. Mac app

### 5.1 Ready-made app from a release

Every release has `ReefVista-<version>-macos.zip` (Apple chips and Intel, macOS 26 or newer) on the
[releases page](https://github.com/reefvista/reefvista/releases), next to a `.sha256` file to check the download.

1. Unpack the ZIP and move `ReefVista.app` to the Applications folder.
2. The app is not notarized by Apple (ReefVista has no paid developer account), so macOS refuses the first start: open
   System Settings → Privacy & Security, scroll to “ReefVista was blocked …” and choose “Open Anyway”, then confirm.
   macOS asks again after every update.
3. Allow access to the local network and set up the connection as described in step 3 of 5.3.

### 5.2 Updates

When the server is newer than the app, the status line in the sidebar shows “New Mac app available”, and Settings → Data names
both versions with a link to the releases page. Quit the app, replace `ReefVista.app` in the Applications folder with the new one
and start it (“Open Anyway” once more, see 5.1; macOS may also ask again for the local network). Settings, cache and sign-in stay. The app cannot update itself: macOS only
allows that to signed and notarized apps.

### 5.3 Build it yourself

1. Create your personal settings (the file is excluded from Git):

   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   | Key | Meaning | Example |
   |---|---|---|
   | `PRODUCT_BUNDLE_IDENTIFIER` | Bundle ID | `com.example.ReefVista` |
   | `DEVELOPMENT_TEAM` | Apple team for signing (a free Personal Team works) | `ABCDE12345` |
   | `REEFVISTA_HOME_SERVER` | Server on the home network, **without** `http://` | `192.168.1.10:8585` |
   | `REEFVISTA_INTERNET_SERVER` | Internet address, **without** `https://`; empty = none | `reef.example.com` |

   Without this file, Xcode builds a neutral app (`com.reefvista.app`) without server addresses; it asks for them on the first start.
   “//” starts a comment in xcconfig files, which is why the addresses have no scheme.

2. Build and install (quit the app first):

   ```bash
   xcodebuild -project ReefVista.xcodeproj -scheme ReefVista -configuration Release -derivedDataPath build/DerivedData.noindex build
   ```

   ```bash
   ditto build/DerivedData.noindex/Build/Products/Release/ReefVista.app /Applications/ReefVista.app
   ```

   The `.noindex` suffix keeps the build copies out of Spotlight (otherwise ReefVista shows up several times).

3. On the first start, macOS asks for access to the local network: allow it. If the app knows no server address yet, it shows
   the first-time setup: enter the address on the home network and check it; the app takes the internet address from the server
   (editable); on a new server it also creates the account (user and password, see 3.3). The settings window (⌘,) holds the connection
   (“Automatic”: home network when reachable, otherwise the internet address; both with sign-in), language, font size and timer sound.

## 6. MCP server for AI agents

### 6.1 What it offers

At `/mcp` the server speaks the Model Context Protocol (transport “Streamable HTTP”, JSON-RPC 2.0, protocol versions 2025-06-18,
2025-03-26 and 2024-11-05). All tools are **read-only**; the calculators calculate but store nothing.

| Tool | Returns |
|---|---|
| `list_tanks` | tanks with ID, name, volume, number of measurements and ICP analyses |
| `get_overview` | latest value per parameter, latest measurement, target ranges, tank settings (dosing, water change, salt) |
| `list_measurements` | measurements, newest first; `since`/`until` (ISO date or Unix seconds), `limit` (default 50, at most 1000) |
| `get_parameters` | all parameters with name, unit, target range, scale, on/off and suitable test kits |
| `list_icp_analyses` | ICP analyses with all elements and ideal ranges, `idealSource` `lab` or `app` (target range from the settings; with the setting “My target range” also `labMin`/`labMax`) (`limit`, default 20) |
| `list_salts` | salt profiles with manufacturer statements and measured values |
| `list_dosing_products` | products of the dosing calculator in groups; the ID is the `agent` of the calculators |
| `calculate_dosing_correction` | amount to go from the measured value to the target, spread over days within the manufacturer's limit |
| `calculate_dosing_consumption` | maintenance dose from two measurements and the daily amount dosed so far |
| `calculate_fresh_salt_water` | grams of salt for fresh salt water and the Ca, Mg and KH it brings |
| `calculate_salinity_correction` | grams of salt to raise the salinity of the tank |
| `get_help` | help of the apps: list of pages or one page as Markdown (language selectable) |

All tools take an optional `tank` (ID from `list_tanks`); without it the first tank is used. Unix times also come as ISO dates
(`timeISO`, `dateISO`). Units: Ca, Mg, NO₃, PO₄, K in mg/l, KH in °dKH, salinity in ‰, temperature in °C.

Addresses: on the home network `http://server.local:8585/mcp`, from outside `https://reef.example.com/mcp`.

### 6.2 Access and read keys

- **Every agent** needs a read key in the header `Authorization: Bearer rv_…`, on the home network as through the internet address
  (a signed-in session works too).
- **Create a key:** web or Mac app → Settings → “AI agents (MCP)” → “New read key …”, give it a name (e.g. the device or agent).
  The key is shown **only once**, together with a ready-made command for Claude Code. The server stores only a hash.
- The list shows name, creation date and last use; “Revoke” disables a key immediately.
- A key opens only `/mcp`, never the rest of the API (`/api/…`).
- Calls from foreign web pages (header `Origin` with a different host) are refused.

### 6.3 Claude Code

On the home network (key from 6.2):

```bash
claude mcp add --transport http reefvista http://server.local:8585/mcp --header "Authorization: Bearer rv_YOUR_KEY"
```

On the go:

```bash
claude mcp add --transport http reefvista https://reef.example.com/mcp --header "Authorization: Bearer rv_YOUR_KEY"
```

Check with `claude mcp list`; inside a session, `/mcp` shows the server and its tools. With `--scope user` the entry applies to all
projects, otherwise only to the current one.

### 6.4 Claude Desktop

In its configuration, Claude Desktop only starts local programs. For an MCP server on the network, the npm package `mcp-remote`
serves as a bridge; `npx` downloads it on the first start (Node.js required).

File: `~/Library/Application Support/Claude/claude_desktop_config.json` (in Claude Desktop: Settings → Developer → “Edit Config”).

On the home network, with a read key:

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

`--allow-http` is needed because `mcp-remote` otherwise only accepts HTTPS addresses.

Through the internet address, with a read key:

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

The key sits in an environment variable because spaces in the arguments cause problems on some systems. If there already is an
`mcpServers` section, add only the `"reefvista": { … }` block, with a comma after the previous entry. Then quit Claude Desktop with
⌘Q and open it again; the tools appear under the tools icon in the input field.

Notes:
- The key is stored in plain text in the file. If the device is lost or the file is shared, revoke the key in ReefVista.
- A “custom connector” in the Claude settings does not fit: these connections run through Anthropic's servers, so they cannot reach
  a home network, and from outside they expect OAuth instead of a key.

### 6.5 Other clients and manual test

Any MCP client with “Streamable HTTP” works with the address and the `Authorization` header. Test with `curl`:

```bash
curl -s -H 'Content-Type: application/json' -H 'Authorization: Bearer rv_YOUR_KEY' http://server.local:8585/mcp -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

```bash
curl -s -H 'Content-Type: application/json' -H 'Authorization: Bearer rv_YOUR_KEY' http://server.local:8585/mcp -d '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_overview","arguments":{}}}'
```

The server always answers with JSON (no event stream); `GET /mcp` returns 405.

## 7. Test installation next to the real one

A second checkout of the repository can run with its own database without touching the real data:

```bash
cd Server && swift run reefserver serve --host 127.0.0.1 --port 8586 --db /tmp/reefvista-test.sqlite --web Public --data Data
```

Web app: `http://127.0.0.1:8586` (only on this Mac). A debug build of the Mac app connects to it with the launch argument
`-connection.home`:

```bash
open -n build/DerivedData.noindex/Build/Products/Debug/ReefVista.app --args -connection.home http://127.0.0.1:8586
```

## 8. Linux: desktop app and server

### 8.1 Desktop app

`Linux/client/reefvista.py` is a small GNOME program (Python, GTK 4, libadwaita, WebKitGTK 6). Like the Mac app it holds no data
of its own: it shows the web app of your server in its own window. It chooses the server like the Mac app (“Automatic”: the home
address when it answers within 2 seconds, otherwise the internet address), keeps you signed in, saves exports with a
save dialog, opens links to other sites in the default browser and remembers zoom (Ctrl + / Ctrl − / Ctrl 0) and window size.
There is no offline mode.

1. Packages (Ubuntu/Debian; Fedora: `python3-gobject gtk4 libadwaita webkitgtk6.0`):

   ```bash
   sudo apt install python3-gi gir1.2-gtk-4.0 gir1.2-adw-1 gir1.2-webkit-6.0
   ```

2. Install for the current user (no root; program in `~/.local/opt/reefvista-client`, starter `~/.local/bin/reefvista`, entry in
   the applications menu):

   ```bash
   Linux/install-client.sh
   ```

3. On the first start the app asks for the addresses (e.g. `http://server.local:8585` and `https://reef.example.com`) and can check
   them; later via the menu → “Connection …”. Settings: `~/.config/reefvista/client.json`; sign-in and web data:
   `~/.local/share/reefvista-client`. The language follows the system (German, Italian, English). Remove: `Linux/install-client.sh --uninstall`.

### 8.2 Server on Linux

`reefserver` also builds on Linux (tested on Ubuntu 26.04, ARM64). Instead of the macOS modules it uses the system SQLite and zlib
and swift-crypto for hashing; everything else is the same.

**Ready-made archive (no Swift needed).** `reefvista-server-<version>-linux-<arch>.tar.gz` contains the built program, the web app,
the catalogues and `install.sh`. The system needs only systemd and the libraries SQLite, zlib and libcurl, which most
systems have (`install.sh` names missing ones); no desktop, so it also runs on a plain server without a graphical interface:

```bash
tar -xzf reefvista-server-<version>-linux-<arch>.tar.gz
cd reefvista-server-<version>-linux-<arch>
./install.sh --port 8585
```

**Signature:** every file of a release also has a `.sig` signature. With ReefVista already installed, check a new archive before unpacking it; the installed program knows the project's key:

```bash
~/.local/opt/reefvista/reefserver verify reefvista-server-*-linux-*.tar.gz
```

It says “Signature valid” only for an unchanged ReefVista release.

It installs like step 2 below and also sets `loginctl enable-linger` (server runs from boot without a login; skip with
`--no-linger`). Running a newer archive's `install.sh` updates: program, web app and catalogues are replaced, the database stays
and is copied to `~/.local/share/ReefVista/backups` first; port and address stay as installed, and if the new version does not start,
the previous one comes back with the database from before the update. **Install now** under Settings → Data does the same from
the app (with the update check on): download, signature check, then the archive's `install.sh`. The archive is built with `Linux/package-server.sh`
on the oldest distribution it should run on (it links against that system's libraries).

**From source:**

1. Swift 6.2 or later from swift.org, e.g. with [swiftly](https://www.swift.org/install/linux/) (installs into your home folder);
   swiftly lists the system packages it needs. In addition:

   ```bash
   sudo apt install libsqlite3-dev zlib1g-dev pkg-config
   ```

2. Build and install as a systemd user service (`~/.local/opt/reefvista`, database `~/.local/share/ReefVista/reefvista.sqlite`):

   ```bash
   Linux/install-server.sh --port 8585
   ```

   The script builds with the Swift runtime linked statically and in the C locale (SwiftPM cannot read the translated version output
   of GNU ld). Status and log: `systemctl --user status reefvista-server`, `journalctl --user -u reefvista-server`. So that the
   service also runs without a login session: `loginctl enable-linger $USER`. Remove: `Linux/install-server.sh --uninstall`.

3. First start: open `http://<linux-machine>:8585` and create the user (see 3.3). On a server you reach only through the internet,
   create it there instead: `~/.local/opt/reefvista/reefserver user NAME`. The service backs up the database daily into `~/.local/share/ReefVista/backups`
   (see 3.5). Tests run on Linux too: `cd ReefCore && swift test`, `cd Server && swift test`.

## 9. Docker (NAS, Raspberry Pi, any server; Windows and Mac with Docker Desktop)

The server also runs as a container (`linux/amd64` and `linux/arm64`). The image holds the program, the web app and the catalogs; the
database and its backups live in the volume `/data`. The image is published as `ghcr.io/reefvista/reefvista` (`:latest`: the newest
release, `:2026.12`: the newest of that month, `:beta`: pre-releases too). All you need is `compose.yaml` in an empty folder (Docker or any compatible tool, e.g.
Docker Desktop, OrbStack, Podman):

```bash
mkdir reefvista && cd reefvista
curl -O https://raw.githubusercontent.com/reefvista/reefvista/main/compose.yaml
docker compose up -d
```

To build the image yourself instead, use `build: .` in `compose.yaml` of a checkout of this repository.

Then open `http://<this machine>:8585` and create the user (see 3.3). On a rented server on the internet, create it in the
container instead: `docker compose exec reefvista /opt/reefvista/reefserver user NAME`. `compose.yaml` in the repository root sets the port, the time
zone (`TZ`, for dates and the daily backup at 03:00) and the volume; restart after a reboot is on (`restart: unless-stopped`).

- **Data:** database `/data/reefvista.sqlite`, daily backups in `/data/backups` (30 kept, `REEFVISTA_BACKUP_KEEP`), a copy before every
  database migration. A backup right away: `docker compose exec reefvista /opt/reefvista/reefserver backup`. A folder of your own
  instead of the volume must belong to user 1000 (`sudo chown 1000:1000 <folder>`).
- **Device addresses:** Docker forwards connections through its own private address. The server therefore sees every access to
  port 8585 as coming from the private network, also one from the internet. On a machine reachable from the internet, never publish
  port 8585 before the user exists (or create it in the container with `reefserver user NAME`).
- **Settings:** the environment variables of 3.5 (e.g. `REEFVISTA_BACKUP_KEEP`, `REEFVISTA_ALLOWED_HOSTS`). Change the port on the
  left side of `ports`, not `REEFVISTA_PORT` (the health check uses 8585 inside the container).
- **Update:** back up first (`docker compose exec reefvista /opt/reefvista/reefserver backup`, see above), then `docker compose pull && docker compose up -d` (with a build of your own: `docker compose up -d --build` with a newer checkout).
- **Coming from the public beta:** your `compose.yaml` still names the image `…/reefvista:beta`. It gets this release too, and later every pre-release. For releases only, change it to `…/reefvista:latest`, then update as above.
- **Update without Compose** (started with `docker run`): back up (`docker exec <container> /opt/reefvista/reefserver backup`), `docker pull ghcr.io/reefvista/reefvista:latest`, `docker stop <container> && docker rm <container>`, then the same `docker run` command as at the installation, with the same volume for `/data`. On a NAS (Synology Container Manager, QNAP, Unraid): get the new image, then recreate the project or container; the data stays in the volume. With Podman, write `podman` instead of `docker` (`podman compose` for Compose).
- **From outside with HTTPS:** `docker/compose.caddy.yaml` adds Caddy with a certificate from Let's Encrypt (a domain pointing to this
  machine, ports 80 and 443 forwarded): `cd docker && REEFVISTA_DOMAIN=reef.example.com docker compose -f compose.caddy.yaml up -d`.
  Port 8585 is open only on this machine there (`127.0.0.1:8585:8585`): Docker shows every visitor as a private address, and the
  first-time setup would otherwise be possible from the internet. Create the user in a browser on this machine
  (`http://localhost:8585`) or with `reefserver user NAME` (above). At home you may write `8585:8585` afterwards, so the devices in
  the home network reach the server directly; on a rented server never.
- **Windows:** Docker Desktop (WSL 2). Start Docker Desktop with the sign-in and allow the port in the Windows firewall for the home
  network, so that phones and tablets reach it. The PC must be running for the app to work.
- **Synology, QNAP, Unraid:** a compose project (e.g. Container Manager → Project) with the same `compose.yaml`.

## 10. Home Assistant app

On Home Assistant OS (or Supervised) ReefVista runs as an app and opens in the Home Assistant sidebar, without a second login
(ingress). Install it from the app repository `https://github.com/reefvista/home-assistant-addon`: add it under **Settings →
Apps → Install app → ⋮ → Repositories** (or open [this link](https://my.home-assistant.io/redirect/supervisor_app/?app=4d7c3219_reefvista&repository_url=https%3A%2F%2Fgithub.com%2Freefvista%2Fhome-assistant-addon), which does it in your Home Assistant), then install
**ReefVista**. The app files are kept in `homeassistant/` here and copied there with each release (`reefvista/DOCS.md` is the
documentation shown in Home Assistant).

- **Sign-in:** requests from Home Assistant's ingress proxy (`REEFVISTA_INGRESS_PROXY`, always `172.30.32.2`) need no ReefVista login;
  the server trusts the address of the connection, not headers. Everything else needs the sign-in, as on every ReefVista
  server.
- **Outside Home Assistant:** the app port `8585/tcp` is off by default. Opened, it serves the Mac app, the MCP server and browsers,
  always with the ReefVista sign-in.
- **On the go:** through Home Assistant's own remote access (Home Assistant Cloud or its HTTPS address) ReefVista opens in the
  sidebar as at home. The port speaks plain HTTP – do not forward it to the internet; for the Mac app or MCP on the go use a VPN (e.g. the
  Tailscale app) or a reverse proxy with HTTPS in front of the port (section 3.4). Both need the app port, opened only in the home
  network:
  - **Tailscale app:** install it, sign in to Tailscale in its web UI, install Tailscale with the same account on the Mac or
    iPhone and open `http://<tailscale-address>:8585` – the `100.x.y.z` address or the short name without dots; a full `….ts.net` name
    only after entering it under **Settings → Server addresses**.
  - **Nginx Proxy Manager app** (needs the MariaDB app): a name for your connection (own domain or the DuckDNS app), ports 80 and
    443 forwarded to Home Assistant, a proxy host `reef.example.com` → IP of Home Assistant, port `8585`, with a Let's Encrypt certificate
    and **Force SSL**. Ports 80/443 serve only one app (not together with the NGINX SSL proxy app).
    Enter `https://reef.example.com` under **Settings → Server addresses** as the internet address, otherwise the server refuses the
    requests with this name (see 3.4).
- **Data:** `/data` of the app, part of every Home Assistant backup (the app stops during the backup: `backup: cold`).
- **Image:** `docker build --target addon .` (runs as root, as apps do; the Supervisor's `/data` belongs to root).
