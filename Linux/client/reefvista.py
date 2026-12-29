#!/usr/bin/env python3
# ReefVista for Linux: desktop window around the ReefVista web app (GTK 4, libadwaita, WebKitGTK 6).
#
# The client holds no data of its own: like the Mac app it talks only to a reefserver. It shows the web app of that
# server in its own window and adds what a browser tab lacks: a fixed server choice (home address, otherwise the
# internet address, like the Mac app's "Automatic"), a login that persists (own cookie store), a starter with icon,
# file downloads with a save dialog, external links in the default browser and a zoom level that is remembered.
#
# Settings: $XDG_CONFIG_HOME/reefvista/client.json (default ~/.config/reefvista/client.json)
#   {"connection": "auto" | "home" | "internet", "home": "http://server.local:8585", "internet": "https://reef.example.com",
#    "zoom": 1.0, "width": 1200, "height": 820}
# Web data (cookies, localStorage): $XDG_DATA_HOME/reefvista-client, cache: $XDG_CACHE_HOME/reefvista-client.

import json
import locale
import os
import sys
import threading
import urllib.parse
import urllib.request

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("WebKit", "6.0")
from gi.repository import Adw, Gio, GLib, Gtk, WebKit  # noqa: E402

APP_ID = "com.reefvista.linux"
VERSION = "2026.12.0"  # same version as server, web app and Mac app (ReefCore/Sources/ReefCore/Version.swift)
STAGE = ""  # pre-release stage like AppVersion.stage (e.g. "Beta 2"); "" for a release

# MARK: - Texts (de/it/en, English when a language is missing; same rule as T() in the web app)

TEXTS = {
    "app.loading": ["Verbinde mit dem Server …", "Connessione al server …", "Connecting to the server …"],
    "app.reload": ["Neu laden", "Ricarica", "Reload"],
    "app.back": ["Zurück", "Indietro", "Back"],
    "app.menu": ["Menü", "Menu", "Menu"],
    "app.connection": ["Verbindung …", "Connessione …", "Connection …"],
    "app.zoomIn": ["Größer", "Più grande", "Larger"],
    "app.zoomOut": ["Kleiner", "Più piccolo", "Smaller"],
    "app.zoomReset": ["Originalgröße", "Dimensione originale", "Actual size"],
    "app.about": ["Über ReefVista", "Informazioni su ReefVista", "About ReefVista"],
    "app.quit": ["Beenden", "Esci", "Quit"],
    "app.offlineTitle": ["Server nicht erreichbar", "Server non raggiungibile", "Server not reachable"],
    "app.offlineText": [
        "Weder die Heimadresse noch die Internet-Adresse antwortet. Prüfe die Verbindung oder die Adressen.",
        "Né l'indirizzo di casa né quello Internet rispondono. Controlla la connessione o gli indirizzi.",
        "Neither the home address nor the internet address answers. Check the connection or the addresses.",
    ],
    "app.retry": ["Erneut versuchen", "Riprova", "Try again"],
    "app.description": [
        "Wasserwerte, Dosierung und Salz für dein Riffaquarium – Client für den ReefVista-Server.",
        "Valori dell'acqua, dosaggio e sale per il tuo acquario di barriera – client per il server ReefVista.",
        "Water values, dosing and salt for your reef aquarium – client for the ReefVista server.",
    ],
    "conn.title": ["Verbindung zum Server", "Connessione al server", "Connection to the server"],
    "conn.intro": [
        "ReefVista zeigt die Daten deines ReefVista-Servers. Trag seine Adressen ein.",
        "ReefVista mostra i dati del tuo server ReefVista. Inserisci i suoi indirizzi.",
        "ReefVista shows the data of your ReefVista server. Enter its addresses.",
    ],
    "conn.mode": ["Verbindung", "Connessione", "Connection"],
    "conn.auto": ["Automatisch", "Automatica", "Automatic"],
    "conn.autoHint": [
        "Heimadresse, wenn sie binnen 2 Sekunden antwortet, sonst die Internet-Adresse (mit Anmeldung).",
        "Indirizzo di casa se risponde entro 2 secondi, altrimenti l'indirizzo Internet (con accesso).",
        "Home address if it answers within 2 seconds, otherwise the internet address (with login).",
    ],
    "conn.home": ["Heimadresse", "Indirizzo di casa", "Home address"],
    "conn.internet": ["Internet-Adresse", "Indirizzo Internet", "Internet address"],
    "conn.homePlaceholder": ["z. B. http://server.local:8585", "es. http://server.local:8585", "e.g. http://server.local:8585"],
    "conn.internetPlaceholder": ["z. B. https://reef.example.com (leer = keine)", "es. https://reef.example.com (vuoto = nessuno)",
                                 "e.g. https://reef.example.com (empty = none)"],
    "conn.check": ["Prüfen", "Verifica", "Check"],
    "conn.checking": ["Prüfe …", "Verifica …", "Checking …"],
    "conn.ok": ["Erreichbar: ReefVista {version}", "Raggiungibile: ReefVista {version}", "Reachable: ReefVista {version}"],
    "conn.failed": ["Keine Antwort", "Nessuna risposta", "No answer"],
    "conn.save": ["Verbinden", "Connetti", "Connect"],
    "conn.cancel": ["Abbrechen", "Annulla", "Cancel"],
    "conn.needAddress": ["Mindestens eine Adresse eintragen.", "Inserisci almeno un indirizzo.", "Enter at least one address."],
    "download.title": ["Datei sichern", "Salva file", "Save file"],
    "download.done": ["Gesichert: {name}", "Salvato: {name}", "Saved: {name}"],
    "download.failed": ["Herunterladen fehlgeschlagen", "Download non riuscito", "Download failed"],
}


def _language():
    """App language from the environment (LANGUAGE, LC_ALL, LC_MESSAGES, LANG); de, it or en."""
    for var in ("LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"):
        value = os.environ.get(var, "")
        for part in value.split(":"):
            code = part[:2].lower()
            if code in ("de", "it", "en"):
                return code
    code = (locale.getlocale()[0] or "en")[:2].lower()
    return code if code in ("de", "it", "en") else "en"


LANGUAGE = _language()
LANGUAGE_INDEX = {"de": 0, "it": 1, "en": 2}[LANGUAGE]


def T(text_id, **values):
    entry = TEXTS.get(text_id)
    if not entry:
        return text_id
    text = entry[LANGUAGE_INDEX] or entry[2]
    for key, value in values.items():
        text = text.replace("{" + key + "}", str(value))
    return text


# MARK: - Settings and server choice


def _xdg(var, fallback):
    return os.environ.get(var) or os.path.join(os.path.expanduser("~"), fallback)


CONFIG_DIR = os.path.join(_xdg("XDG_CONFIG_HOME", ".config"), "reefvista")
CONFIG_FILE = os.path.join(CONFIG_DIR, "client.json")
DATA_DIR = os.path.join(_xdg("XDG_DATA_HOME", ".local/share"), "reefvista-client")
CACHE_DIR = os.path.join(_xdg("XDG_CACHE_HOME", ".cache"), "reefvista-client")


def load_config():
    try:
        with open(CONFIG_FILE, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return {}
    if not isinstance(data, dict):
        return {}
    # a hand-edited file with wrong types must not stop the start: keep only fields of the right kind (code review 55)
    clean = {}
    if data.get("connection") in ("auto", "home", "internet"):
        clean["connection"] = data["connection"]
    for k in ("home", "internet"):
        if isinstance(data.get(k), str):
            clean[k] = data[k]
    for k, lo, hi in (("zoom", 0.3, 5.0), ("width", 300, 10000), ("height", 200, 10000)):
        v = data.get(k)
        if isinstance(v, (int, float)) and not isinstance(v, bool) and lo <= v <= hi:
            clean[k] = v
    return clean


def save_config(config):
    os.makedirs(CONFIG_DIR, mode=0o700, exist_ok=True)
    tmp = CONFIG_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(config, f, indent=2)
    os.replace(tmp, CONFIG_FILE)


def normalize(address, secure):
    """Address with scheme and without trailing slash; http:// for the home address, https:// for the internet address
    (same rule as the server's setup, Setup.swift)."""
    address = (address or "").strip().rstrip("/")
    if not address:
        return ""
    if "://" not in address:
        address = ("https://" if secure else "http://") + address
    return address


def server_version(address, timeout):
    """`/api/version` of the server ({version, apiVersion}, no login needed), or None."""
    try:
        with urllib.request.urlopen(address + "/api/version", timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8"))
    except Exception:  # noqa: BLE001 – any failure means "not reachable"
        return None


def choose_server(config):
    """Server address for the window, like the Mac app (Connection.swift): "auto" = home address if it answers
    within 2 s, otherwise the internet address."""
    mode = config.get("connection", "auto")
    home, internet = config.get("home", ""), config.get("internet", "")
    if mode == "home":
        return home or None
    if mode == "internet":
        return internet or None
    if home and server_version(home, 2) is not None:
        return home
    if internet and server_version(internet, 8) is not None:
        return internet
    return None


def same_origin(a, b):
    pa, pb = urllib.parse.urlsplit(a), urllib.parse.urlsplit(b)
    return (pa.scheme, pa.netloc) == (pb.scheme, pb.netloc)


# MARK: - Connection dialog


class ConnectionDialog(Adw.Window):
    """Server addresses and connection mode (first start and menu "Connection …")."""

    def __init__(self, parent, config, on_save, first_start):
        super().__init__(transient_for=parent, modal=True, title=T("conn.title"), default_width=520)
        self.config, self.on_save = config, on_save

        header = Adw.HeaderBar()
        if not first_start:
            cancel = Gtk.Button(label=T("conn.cancel"))
            cancel.connect("clicked", lambda *_: self.close())
            header.pack_start(cancel)
        else:
            header.set_show_end_title_buttons(False)
            # closed without saving (e.g. Alt+F4): quit instead of leaving an empty window behind (code review 55)
            self.saved = False
            self.connect("close-request", lambda *_: (None if self.saved else parent.get_application().quit()) and False)
        self.save_button = Gtk.Button(label=T("conn.save"), css_classes=["suggested-action"])
        self.save_button.connect("clicked", self.save)
        header.pack_end(self.save_button)

        page = Adw.PreferencesPage()
        group = Adw.PreferencesGroup(description=T("conn.intro"))
        page.add(group)

        self.mode = Adw.ComboRow(title=T("conn.mode"), subtitle=T("conn.autoHint"))
        self.mode.set_model(Gtk.StringList.new([T("conn.auto"), T("conn.home"), T("conn.internet")]))
        self.mode.set_selected({"auto": 0, "home": 1, "internet": 2}.get(config.get("connection", "auto"), 0))
        group.add(self.mode)

        self.home = Adw.EntryRow(title=T("conn.home"), text=config.get("home", ""))
        self.home.set_tooltip_text(T("conn.homePlaceholder"))
        self.internet = Adw.EntryRow(title=T("conn.internet"), text=config.get("internet", ""))
        self.internet.set_tooltip_text(T("conn.internetPlaceholder"))
        group.add(self.home)
        group.add(self.internet)

        check_group = Adw.PreferencesGroup()
        page.add(check_group)
        self.check_row = Adw.ActionRow(title=T("conn.check"))
        check = Gtk.Button(label=T("conn.check"), valign=Gtk.Align.CENTER)
        check.connect("clicked", self.check)
        self.check_row.add_suffix(check)
        check_group.add(self.check_row)

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.append(header)
        box.append(page)
        self.set_content(box)

    def addresses(self):
        return normalize(self.home.get_text(), False), normalize(self.internet.get_text(), True)

    def check(self, *_):
        home, internet = self.addresses()
        self.check_row.set_subtitle(T("conn.checking"))

        def worker():
            parts = []
            for label, address in ((T("conn.home"), home), (T("conn.internet"), internet)):
                if not address:
                    continue
                v = server_version(address, 4)
                parts.append(f"{label}: " + (T("conn.ok", version=v.get("version", "?")) if v else T("conn.failed")))
            GLib.idle_add(self.check_row.set_subtitle, " · ".join(parts) or T("conn.needAddress"))



        threading.Thread(target=worker, daemon=True).start()

    def save(self, *_):
        home, internet = self.addresses()
        if not home and not internet:
            self.check_row.set_subtitle(T("conn.needAddress"))
            return
        self.config.update({"connection": ["auto", "home", "internet"][self.mode.get_selected()],
                            "home": home, "internet": internet})
        save_config(self.config)
        self.saved = True
        self.close()
        self.on_save()


# MARK: - Main window


class MainWindow(Adw.ApplicationWindow):
    def __init__(self, app):
        self.config = load_config()
        super().__init__(application=app, title="ReefVista",
                         default_width=int(self.config.get("width", 1200)),
                         default_height=int(self.config.get("height", 820)))
        self.server = None

        # Only for this user: the folder holds the login cookie (also for folders an older version created with 0755).
        for d in (DATA_DIR, CACHE_DIR):
            os.makedirs(d, mode=0o700, exist_ok=True)
            os.chmod(d, 0o700)
        cookies = os.path.join(DATA_DIR, "cookies.sqlite")
        if os.path.exists(cookies):
            os.chmod(cookies, 0o600)
        # Own network session: cookies (login cookie reefvista_session, 400 days) and localStorage survive restarts.
        self.session = WebKit.NetworkSession.new(DATA_DIR, CACHE_DIR)
        self.session.get_cookie_manager().set_persistent_storage(
            os.path.join(DATA_DIR, "cookies.sqlite"), WebKit.CookiePersistentStorage.SQLITE)
        self.session.connect("download-started", self.on_download)

        self.web = WebKit.WebView(network_session=self.session, vexpand=True, hexpand=True)
        settings = self.web.get_settings()
        settings.set_enable_developer_extras("REEFVISTA_DEVTOOLS" in os.environ)
        settings.set_media_playback_requires_user_gesture(False)  # timer alarm of the water tests (Web Audio)
        self.web.set_zoom_level(float(self.config.get("zoom", 1.0)))
        self.web.connect("decide-policy", self.on_policy)
        self.web.connect("load-failed", self.on_load_failed)
        self.web.connect("notify::title", lambda *_: self.set_title(self.web.get_title() or "ReefVista"))
        self.web.connect("permission-request", self.on_permission)

        # Header bar: only symbols, each with a tooltip (rule: icon-only buttons always with tooltip).
        header = Adw.HeaderBar()
        back = Gtk.Button(icon_name="go-previous-symbolic", tooltip_text=T("app.back"))
        back.update_property([Gtk.AccessibleProperty.LABEL], [T("app.back")])
        back.connect("clicked", lambda *_: self.web.go_back())
        reload = Gtk.Button(icon_name="view-refresh-symbolic", tooltip_text=T("app.reload"))
        reload.update_property([Gtk.AccessibleProperty.LABEL], [T("app.reload")])
        reload.connect("clicked", lambda *_: self.reload())
        header.pack_start(back)
        header.pack_start(reload)

        menu = Gio.Menu()
        zoom = Gio.Menu()
        zoom.append(T("app.zoomIn"), "win.zoom-in")
        zoom.append(T("app.zoomOut"), "win.zoom-out")
        zoom.append(T("app.zoomReset"), "win.zoom-reset")
        menu.append_section(None, zoom)
        other = Gio.Menu()
        other.append(T("app.connection"), "win.connection")
        other.append(T("app.about"), "win.about")
        other.append(T("app.quit"), "app.quit")
        menu.append_section(None, other)
        menu_button = Gtk.MenuButton(icon_name="open-menu-symbolic", menu_model=menu, tooltip_text=T("app.menu"))
        menu_button.update_property([Gtk.AccessibleProperty.LABEL], [T("app.menu")])
        header.pack_end(menu_button)

        for name, handler in (("zoom-in", lambda: self.zoom(1.1)), ("zoom-out", lambda: self.zoom(1 / 1.1)),
                              ("zoom-reset", lambda: self.zoom(None)), ("connection", lambda: self.connection(False)),
                              ("about", self.about), ("reload", self.reload), ("back", self.web.go_back)):
            action = Gio.SimpleAction.new(name, None)
            action.connect("activate", lambda _a, _p, h=handler: h())
            self.add_action(action)

        # Page shown while connecting and when no server answers.
        self.status = Adw.StatusPage(icon_name="network-server-symbolic", title=T("app.loading"))
        self.retry = Gtk.Button(label=T("app.retry"), halign=Gtk.Align.CENTER, css_classes=["pill", "suggested-action"])
        self.retry.connect("clicked", lambda *_: self.start())
        self.retry.set_visible(False)
        self.status.set_child(self.retry)

        self.stack = Gtk.Stack()
        self.stack.add_named(self.status, "status")
        self.stack.add_named(self.web, "web")

        self.toasts = Adw.ToastOverlay(child=self.stack)
        view = Adw.ToolbarView(content=self.toasts)
        view.add_top_bar(header)
        self.set_content(view)
        self.connect("close-request", self.on_close)

        if self.config.get("home") or self.config.get("internet"):
            self.start()
        else:
            GLib.idle_add(lambda: self.connection(True))

    # Connection

    def start(self):
        self.stack.set_visible_child_name("status")
        self.status.set_title(T("app.loading"))
        self.status.set_description(None)
        self.retry.set_visible(False)
        config = dict(self.config)

        def worker():
            server = choose_server(config)
            GLib.idle_add(self.open_server, server)



        threading.Thread(target=worker, daemon=True).start()

    def open_server(self, server):
        if not server:
            self.status.set_title(T("app.offlineTitle"))
            self.status.set_description(T("app.offlineText"))
            self.retry.set_visible(True)
            return False
        self.server = server
        self.stack.set_visible_child_name("web")
        self.web.load_uri(server + "/")
        return False

    def reload(self):
        if self.server and self.stack.get_visible_child_name() == "web":
            self.web.reload()
        else:
            self.start()

    def connection(self, first_start):
        ConnectionDialog(self, self.config, self.start, first_start).present()
        return False

    # Web view

    def on_policy(self, _web, decision, kind):
        """Links to other sites (sources, lab pages) open in the default browser, not in the app window."""
        if kind not in (WebKit.PolicyDecisionType.NAVIGATION_ACTION, WebKit.PolicyDecisionType.NEW_WINDOW_ACTION):
            return False
        uri = decision.get_navigation_action().get_request().get_uri()
        internal = self.server and same_origin(uri, self.server)
        if uri.startswith(("about:", "data:", "blob:")) or (internal and kind == WebKit.PolicyDecisionType.NAVIGATION_ACTION):
            return False
        decision.ignore()
        if internal:
            self.web.load_uri(uri)
        elif uri.startswith(("http://", "https://", "mailto:")):
            Gtk.UriLauncher.new(uri).launch(self, None, None, None)
        return True

    def on_load_failed(self, _web, _event, uri, error):
        if error.matches(WebKit.NetworkError.quark(), WebKit.NetworkError.CANCELLED) or \
                error.matches(WebKit.PolicyError.quark(), WebKit.PolicyError.FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE):
            return False
        if self.server and same_origin(uri, self.server):
            self.server = None
            self.open_server(None)
            return True
        return False

    def on_permission(self, _web, request):
        # The web app needs no permission (camera, location, notifications …): deny every request.
        request.deny()
        return True

    def on_download(self, _session, download):
        """Exports (CSV, Excel, XML, JSON): ask where to save, default ~/Downloads."""
        download.connect("decide-destination", self.on_destination)
        # "finished" also comes after "failed": only a download without an error reports "saved" (code review 55)
        failed = []

        def on_failed(_d, err):
            failed.append(err)
            if not err.matches(WebKit.DownloadError.quark(), WebKit.DownloadError.CANCELLED_BY_USER):
                self.toasts.add_toast(Adw.Toast(title=T("download.failed")))

        def on_finished(d):
            if not failed and d.get_destination():
                self.toasts.add_toast(Adw.Toast(title=T("download.done", name=os.path.basename(d.get_destination()))))

        download.connect("failed", on_failed)
        download.connect("finished", on_finished)

    def on_destination(self, download, suggested):
        dialog = Gtk.FileDialog(title=T("download.title"), initial_name=suggested or "reefvista")
        downloads = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_DOWNLOAD)
        if downloads:
            dialog.set_initial_folder(Gio.File.new_for_path(downloads))

        def done(d, result):
            try:
                file = d.save_finish(result)
            except GLib.Error:
                download.cancel()
                return
            download.set_allow_overwrite(True)
            download.set_destination(file.get_path())

        dialog.save(self, None, done)
        return True

    # Zoom, window, about

    def zoom(self, factor):
        level = 1.0 if factor is None else max(0.5, min(3.0, self.web.get_zoom_level() * factor))
        self.web.set_zoom_level(level)
        self.config["zoom"] = round(level, 3)
        save_config(self.config)

    def on_close(self, *_):
        width, height = self.get_default_size()
        if not self.is_maximized() and width > 0 and height > 0:
            self.config.update({"width": width, "height": height})
            save_config(self.config)
        return False

    def about(self):
        about = Adw.AboutDialog(application_name="ReefVista", application_icon=APP_ID, version=f"{VERSION} {STAGE}".strip(),
                                comments=T("app.description"), license_type=Gtk.License.GPL_3_0)
        if self.server:
            about.set_debug_info(f"Server: {self.server}")
        about.present(self)


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.DEFAULT_FLAGS)
        GLib.set_application_name("ReefVista")
        quit_action = Gio.SimpleAction.new("quit", None)
        quit_action.connect("activate", lambda *_: self.quit())
        self.add_action(quit_action)
        self.set_accels_for_action("app.quit", ["<Control>q"])
        self.set_accels_for_action("win.reload", ["<Control>r", "F5"])
        self.set_accels_for_action("win.back", ["<Alt>Left"])
        self.set_accels_for_action("win.zoom-in", ["<Control>plus", "<Control>equal"])
        self.set_accels_for_action("win.zoom-out", ["<Control>minus"])
        self.set_accels_for_action("win.zoom-reset", ["<Control>0"])

    def do_activate(self):
        window = self.get_active_window() or MainWindow(self)
        window.present()


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
