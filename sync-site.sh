#!/usr/bin/env bash
# Copies the latest WebGL2 export (dist/web/) into the website's
# games/flip-and-burn/play/ folder.
# Usage:
#   ./sync-site.sh                       # updates ../p2ds-slopporium
#   ./sync-site.sh /path/to/site-repo    # updates a custom checkout path
#
# REQUIRED after every sync (human or agent): in the site repo, edit
# games/flip-and-burn/index.html and add an entry for this build at the
# top of the changelog, between <!-- CHANGELOG:START --> and
# <!-- CHANGELOG:END --> (format in that comment). If the description or
# supported platforms changed, update the About window's text and the
# .platforms chips there AND on the site's home page cover (index.html).
set -euo pipefail
cd "$(dirname "$0")"
target="${1:-../p2ds-slopporium}"
if [[ ! -f dist/web/index.html ]]; then
	echo "dist/web/ not found — running ./tools/build_release.sh web first..."
	./tools/build_release.sh web
fi
dest="$target/games/flip-and-burn/play"
mkdir -p "$dest"
rm -rf "${dest:?}"/*
cp -a dist/web/. "$dest/"
echo "Synced dist/web/ -> $dest ($(du -sh "$dest" | cut -f1))"
cat >&2 <<EOF

REQUIRED: add a changelog entry for this build at the top of the
CHANGELOG:START block in $target/games/flip-and-burn/index.html.
If the description or platforms changed, update the About window and the
.platforms chips there and in $target/index.html.
EOF
