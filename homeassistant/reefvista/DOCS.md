# ReefVista

ReefVista records the water values of a marine reef aquarium and calculates dosing and salt. This add-on runs the ReefVista server
with its web app inside Home Assistant. Interface in English, German and Italian.

## Installation

1. Add the repository `https://github.com/reefvista/home-assistant-addon` in Home Assistant: **Settings → Add-ons → Add-on store →
   ⋮ → Repositories** – or open [this link](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Freefvista%2Fhome-assistant-addon), which does it in your Home Assistant.
2. Install **ReefVista**, start it and turn on **Show in sidebar**.
3. Open ReefVista from the sidebar. On the first start it asks for a user name and password: they are only needed when you open
   ReefVista outside Home Assistant (see below). The home address can stay empty.

## Use inside Home Assistant

Inside Home Assistant (sidebar or **Open web UI**) you are signed in through Home Assistant; ReefVista asks for no password. Every
Home Assistant administrator can open it.

On an iPhone or iPad, use the Home Assistant app or its web page. ReefVista's own “Add to Home Screen” needs the port below.

## Water values as sensors (optional)

The [ReefVista integration](https://github.com/reefvista/home-assistant-integration) shows the latest water values as sensors in
Home Assistant. Install it through HACS; the add-on then appears under **Settings → Devices & services** as **Discovered**, with its
address already filled in (no port needed). Create a read key in ReefVista under **Settings → AI agents (MCP)** and enter it there.

## Use outside Home Assistant (optional)

The Mac app, the MCP server for AI agents and a browser without Home Assistant reach ReefVista through the add-on's port:

1. **Configuration → Network:** enter a host port for `8585/tcp` (e.g. 8585) and save; the add-on restarts.
2. Open `http://<home-assistant>:8585` and sign in with the ReefVista user from the first start. Through this port the sign-in is
   always required.
3. MCP: create a read key in ReefVista under **Settings → AI agents (MCP)** and use `http://<home-assistant>:8585/mcp`.

## On the go

- **Through Home Assistant (recommended):** if you reach Home Assistant from outside – Home Assistant Cloud (Nabu Casa) or your own
  HTTPS address – you reach ReefVista too: open Home Assistant in the browser or the Home Assistant app and choose **ReefVista** in the
  sidebar. Nothing else to set up; the add-on opens no port of its own.
- **Mac app, MCP or a browser without Home Assistant:** they need the port `8585/tcp`. It speaks plain HTTP: **do not forward it to the
  internet** (in the router), passwords would travel unencrypted. Use one of these instead:
  - a VPN into your home network, e.g. the Tailscale or WireGuard add-on; on the go you then use `http://<home-assistant>:8585` as at home;
  - a reverse proxy with HTTPS in front of port 8585, e.g. the Nginx Proxy Manager add-on, giving an address like
    `https://reef.example.com`. Sign in with the ReefVista user; in the Mac app enter it as the internet address.

Both ways need the port `8585/tcp` of this add-on (see “Use outside Home Assistant” above), but only inside your home network.

### VPN with the Tailscale add-on (simpler)

No ports in the router, no certificate, no public address.

1. Install the **Tailscale** add-on (Home Assistant Community Add-ons, already listed in the add-on store), start it and sign in to
   Tailscale through its web UI.
2. Install the Tailscale app on your Mac, iPhone or iPad and sign in with the same account.
3. On the go, open `http://<tailscale-address>:8585`: the `100.x.y.z` address Tailscale shows for Home Assistant, or its short name
   without dots (e.g. `homeassistant`). A full name such as `homeassistant.tail1234.ts.net` is refused unless you enter it in ReefVista
   under **Settings → Server addresses**.

Every device needs the Tailscale app; in exchange ReefVista is not reachable from the internet at all.

### HTTPS address with the Nginx Proxy Manager add-on

ReefVista gets its own address such as `https://reef.example.com`, reachable from anywhere.

1. Install the **Nginx Proxy Manager** add-on (Home Assistant Community Add-ons). It also needs the official **MariaDB** add-on; back up
   both.
2. Get a name that points to your internet connection: your own domain, or a free one with the **DuckDNS** add-on.
3. In your router, forward the ports **80 and 443** to Home Assistant (needed for HTTPS and the certificate).
4. In the Nginx Proxy Manager web UI (port 81) add a **proxy host**: domain `reef.example.com`, scheme `http`, forward to the IP address
   of Home Assistant and port `8585`. On the **SSL** tab request a Let's Encrypt certificate and turn on **Force SSL**.
5. In ReefVista (in the sidebar) enter `https://reef.example.com` under **Settings → Server addresses** as the internet address;
   otherwise the server refuses requests that arrive with this name.
6. Open `https://reef.example.com` and sign in with the ReefVista user. In the Mac app enter this address as the internet address.

Good to know:

- Only one add-on can use the ports 80 and 443. If you already use the **NGINX Home Assistant SSL proxy** add-on, choose one; Nginx Proxy
  Manager can serve Home Assistant as well.
- Your home connection is then reachable from the internet. ReefVista always asks for its sign-in there and locks out after repeated
  wrong passwords; choose a strong password.
- If you reach Home Assistant through Home Assistant Cloud (Nabu Casa) and have no open ports so far, you need this only for the Mac app or
  MCP on the go – otherwise the Tailscale way is enough.

## Data and backups

- The database is in the add-on's storage (`/data/reefvista.sqlite`) and is part of every Home Assistant backup. The add-on stops
  for a moment during the backup, so the copy is consistent.
- ReefVista also keeps its own daily backups (03:00, 30 kept) in `/data/backups`, and a copy before every database update.
- Export and import (Excel, CSV, XML, JSON) are under **Settings → Export and import**.

## Known limitations

- Experimental: the add-on is new; report problems in the ReefVista repository.
- No add-on options yet; the settings are inside ReefVista.

## License

ReefVista is free software under the GNU General Public License, version 3 or later.
