#!/bin/bash
# Writes Resources/Acknowledgements.txt with the license of every library shipped inside the app.
# Usage: scripts/make-acknowledgements.sh /path/to/FreeRDP-source
set -euo pipefail
cd "$(dirname "$0")/.."
FREERDP_SRC="${1:?path to the FreeRDP source used for vendor/freerdp}"
BREW="$(brew --prefix)"
OUT=Resources/Acknowledgements.txt
section() { printf '\n\n==================================================\n%s\n==================================================\n\n' "$1" >> "$OUT"; cat "$2" >> "$OUT"; }
echo "HostDeck includes the following open source software. Thank you to their authors." > "$OUT"
section "FreeRDP $(basename "$FREERDP_SRC" | sed 's/FreeRDP-//') (Apache License 2.0) - https://www.freerdp.com" "$FREERDP_SRC/LICENSE"
section "OpenSSL $(brew info --json=v2 openssl@4 | python3 -c 'import json,sys; print(json.load(sys.stdin)["formulae"][0]["versions"]["stable"])') (Apache License 2.0) - https://www.openssl.org" "$BREW/opt/openssl@4/LICENSE.txt"
section "Jansson (MIT License) - https://github.com/akheron/jansson" "$BREW/opt/jansson/LICENSE"
section "SwiftTerm (MIT License) - https://github.com/migueldeicaza/SwiftTerm" ".build/checkouts/SwiftTerm/LICENSE"
echo "Wrote $OUT"
