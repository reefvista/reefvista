#!/bin/zsh
# Shows the counts of the usage statistics; asks for the summary key and does not print it.
read -s "TOKEN?Summary token (bleibt unsichtbar): "; echo
curl -s -H "Authorization: Bearer $TOKEN" https://stats.reefvista.com/v1/summary | python3 -m json.tool
