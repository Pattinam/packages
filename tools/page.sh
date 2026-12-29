#!/bin/bash
# Puts the page in a folder, with its address, the version of berth and the key's fingerprint filled in.
#
#   tools/page.sh FOLDER [ADDRESS] [VERSION]
#
# To look at it while changing it: tools/page.sh /tmp/page && python3 -m http.server -d /tmp/page
set -euo pipefail
here=$(dirname "$(dirname "$(realpath "$0")")")
to=${1:?the folder} url=${2:-https://software.arunc.dev} version=${3:-0.0.0}
mkdir -p "$to"
cp -r "$here"/page/. "$to/"
print=$(gpg --batch --with-colons --show-keys "${PUBLIC:-$here/key.asc}" | awk -F: '$1 == "fpr" { print $10; exit }' | sed -E 's/(.{4})/\1 /g; s/ $//')
sed -i "s|@URL@|$url|g; s|@VERSION@|$version|g; s|@KEY@|$print|g" "$to/index.html"
