#!/bin/sh
# Start of the Home Assistant add-on (Dockerfile target "addon"): runs the ReefVista server and announces it to Home Assistant through
# the Supervisor's discovery, so the ReefVista integration (https://github.com/reefvista/home-assistant-integration) shows up as
# "Discovered" with the add-on's internal address. The add-on port is closed by default, so that address is otherwise hard to find.
# The announcement carries only host name and port – no key; the integration still asks for a read key of ReefVista.
# Without the Supervisor (SUPERVISOR_TOKEN unset) it only starts the server.

announce() {
    # wait until the server answers
    i=0
    until curl -fsS -o /dev/null http://127.0.0.1:8585/api/health; do
        i=$((i + 1))
        [ "$i" -ge 60 ] && { echo "Discovery: the server did not start, nothing announced" >&2; return 1; }
        sleep 2
    done
    # the add-on's name in the Supervisor's network, e.g. a0d7b954-reefvista (letters, digits and hyphens only)
    host=$(curl -fsS -H "Authorization: Bearer $SUPERVISOR_TOKEN" http://supervisor/addons/self/info \
        | grep -o '"hostname": *"[^"]*"' | head -n 1 | sed 's/.*"\([^"]*\)"$/\1/')
    case "$host" in
        "" | *[!a-z0-9-]*) host=$(hostname) ;;
    esac
    case "$host" in
        "" | *[!a-z0-9-]*) echo "Discovery: no valid host name, nothing announced" >&2; return 1 ;;
    esac
    if curl -fsS -o /dev/null -X POST -H "Authorization: Bearer $SUPERVISOR_TOKEN" -H "Content-Type: application/json" \
        -d "{\"service\":\"reefvista\",\"config\":{\"host\":\"$host\",\"port\":8585}}" http://supervisor/discovery; then
        echo "Discovery: announced to Home Assistant as http://$host:8585"
    else
        echo "Discovery: the Supervisor refused the announcement" >&2
    fi
}

[ -n "${SUPERVISOR_TOKEN:-}" ] && announce &
exec /opt/reefvista/reefserver "$@"
