#!/usr/bin/env bash
# Serves dist/web/ locally for testing the browser build.
# Usage: ./serve-web.sh [port]   (default: 8080)
set -euo pipefail
cd "$(dirname "$0")"
port="${1:-8080}"
if [[ ! -f dist/web/index.html ]]; then
	echo "dist/web/index.html not found — run ./tools/build_release.sh web first." >&2
	exit 1
fi
echo "Serving Flip & Burn Web build at http://127.0.0.1:${port}/"
echo "(Tip: run 'node tools/relay.mjs' for browser-hosted rooms, or pass ?connect=ws://127.0.0.1:24566)"
exec python3 -m http.server "$port" --directory dist/web --bind 127.0.0.1
