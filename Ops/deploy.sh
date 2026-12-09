#!/bin/bash
# Builds reefserver (release) on this Mac and deploys it with the web app to the server from Ops/local.env.
# Usage from the project folder: Ops/deploy.sh   (personal settings: Ops/local.env, template Ops/local.env.example)
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f Ops/local.env ] || { echo "Ops/local.env missing – copy Ops/local.env.example and fill it in."; exit 1; }
set -a; source Ops/local.env; set +a   # exported for the template step
: "${HOST:?}" "${BACKUP_DIR:?}"
[[ "$HOST" =~ ^[A-Za-z0-9._@-]+$ ]] || { echo "Ops/local.env: HOST may only contain letters, digits and . _ @ -"; exit 1; }
export LABEL="${LABEL:-com.reefvista.server}"   # LaunchAgent label; neutral default
# A server installed with install.sh from a release archive updates itself (Install now in the app); deploying over it would
# replace its LaunchAgent and remove the update button. A Mac uses one way or the other (docs/installation.md).
if ssh "$HOST" "grep -q REEFVISTA_INSTALLED_BY \"\$HOME/Library/LaunchAgents/$LABEL.plist\" 2>/dev/null"; then
  echo "$HOST runs a server installed with install.sh from a release archive: update it with Install now in the app"
  echo "(Settings → Data) or with install.sh of the newer archive, not with deploy.sh."
  exit 1
fi
export PROXY="${PROXY:-none}"                   # access from the internet: none (default) or apache
case "$PROXY" in
  none) ;;
  apache) : "${DOMAIN:?PROXY=apache needs DOMAIN in Ops/local.env}" ;;
  *) echo "PROXY=$PROXY is not supported (none or apache). Other reverse proxies are set up by hand, see docs/installation.md."; exit 1 ;;
esac

# LaunchAgents (and for PROXY=apache the vhost) from the templates, with the values from Ops/local.env
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
python3 - "$OUT" <<'PY'
import os, re, sys
from xml.sax.saxutils import escape
out = sys.argv[1]
env = {k: os.environ.get(k, "") for k in ("LABEL", "BACKUP_DIR", "DOMAIN", "APACHE_INCLUDES")}
# Values from Ops/local.env end up in plists (XML) and in shell commands inside them: checked here instead of being pasted in
# unprotected (code review 55)
checks = {"LABEL": r"[A-Za-z0-9._-]+", "DOMAIN": r"[A-Za-z0-9.-]*", "BACKUP_DIR": r"(\$HOME/)?[^\"$`\\\n]+", "APACHE_INCLUDES": r"[^\"$`\\\n<>&]*"}
for k, pattern in checks.items():
    if not re.fullmatch(pattern, env[k]):
        sys.exit(f"Ops/local.env: {k} contains characters that are not allowed: {env[k]!r}")
def render(src, dst, **extra):
    text = open("Ops/" + src).read()
    for k, v in {**env, **extra}.items():
        text = text.replace(f"__{k}__", escape(v) if src.endswith(".plist.template") else v)
    open(os.path.join(out, dst), "w").write(text)
render("reefvista.plist.template", env["LABEL"] + ".plist")
render("reefvista-backup-manual.plist.template", env["LABEL"] + "-backup-manual.plist")
if os.environ["PROXY"] == "apache":
    includes = "".join(f"   Include {p}\n" for p in env["APACHE_INCLUDES"].split())
    render("apache-vhost.conf.template", env["DOMAIN"] + ".conf", INCLUDES=includes)
    open(os.path.join(out, "apache.env"), "w").write(f"DOMAIN={env['DOMAIN']}\n")
PY

(cd Server && swift build -c release)
ssh "$HOST" 'mkdir -p ~/.local/opt/reefvista ~/.local/bin ~/Library/LaunchAgents'
rsync -a Server/.build/release/reefserver "$HOST":.local/opt/reefvista/reefserver
rsync -a --delete Server/Public/ "$HOST":.local/opt/reefvista/Public/
rsync -a --delete Server/Data/ "$HOST":.local/opt/reefvista/Data/
if [ "$PROXY" = apache ]; then
  rsync -a Ops/setup-apache.sh "$OUT/apache.env" "$OUT/$DOMAIN.conf" "$HOST":.local/opt/reefvista/
fi
rsync -a "$OUT/$LABEL.plist" "$OUT/$LABEL-backup-manual.plist" "$HOST":Library/LaunchAgents/

ssh "$HOST" "LABEL='$LABEL' PROXY='$PROXY' bash -s" <<'REMOTE'
set -e
uid=$(id -u)
# bootout is asynchronous: wait until the service is really unloaded
stop() { launchctl bootout "gui/$uid/$1" 2>/dev/null || true
         for _ in $(seq 1 20); do launchctl print "gui/$uid/$1" >/dev/null 2>&1 || break; sleep 0.5; done; }

# ReefVista services under another label (LABEL changed in Ops/local.env): stop and remove them, otherwise two servers
# would compete for port 8585. Only LaunchAgents that run this installation's programs are touched. This also removes the daily
# backup job <LABEL>-backup of earlier versions: since 2026-12-04 the server backs up itself (--backup-dir).
for plist in "$HOME"/Library/LaunchAgents/*.plist; do
  [ -f "$plist" ] || continue
  case "$(basename "$plist")" in "$LABEL.plist"|"$LABEL-backup-manual.plist") continue ;; esac
  grep -q -e '.local/opt/reefvista/reefserver' -e '.local/bin/reefvista-backup.sh' "$plist" || continue
  old=$(/usr/libexec/PlistBuddy -c 'Print :Label' "$plist" 2>/dev/null || basename "$plist" .plist)
  stop "$old"; rm -f "$plist"
  echo "Removed old LaunchAgent $old"
done

# Files of earlier versions and of a proxy that is no longer configured (the vhost in Apache itself stays, removing it needs sudo)
rm -f ~/.local/opt/reefvista/setup-reverse-proxy.sh ~/.local/opt/reefvista/proxy.env ~/.local/bin/reefvista-backup.sh
[ "$PROXY" = apache ] || rm -f ~/.local/opt/reefvista/setup-apache.sh ~/.local/opt/reefvista/apache.env ~/.local/opt/reefvista/*.conf

# <LABEL>-backup-manual has no schedule: loading it does not run it, only launchctl kickstart does
# bootstrap can fail right after bootout (launchd still busy): try again a few times instead of leaving the server stopped
for service in "$LABEL" "$LABEL-backup-manual"; do
  stop "$service"
  for attempt in 1 2 3 4 5; do
    launchctl bootstrap "gui/$uid" "$HOME/Library/LaunchAgents/$service.plist" 2>/dev/null && break
    [ "$attempt" = 5 ] && { echo "Could not start $service"; exit 1; }
    sleep 1
  done
done
# wait for the server (a migration may take a moment) instead of a fixed pause
for _ in $(seq 1 30); do curl -fsS http://127.0.0.1:8585/api/health >/dev/null 2>&1 && break; sleep 1; done
curl -fsS http://127.0.0.1:8585/api/health && echo " — reefserver running"
REMOTE
