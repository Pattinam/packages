#!/bin/bash
# Makes the key that signs the packages. You run it once, by yourself, with a USB stick in the computer:
#
#   tools/make-key.sh /media/you/STICK
#
# It is made in memory, and nothing secret is printed or left on the disk:
# - the main key goes to the stick, locked with a passphrase that you are asked for. It is needed only to make a new
#   signing key in some years, or to declare one lost;
# - the signing key goes straight to GitHub, as a secret that only the Action here can read;
# - key.asc, which everyone may have, goes into this folder, to be committed.
#
#   tools/make-key.sh --renew /media/you/STICK     another signing key, when the old one is about to run out
set -euo pipefail
cd "$(dirname "$(dirname "$(realpath "$0")")")"
renew=
[ "${1-}" != --renew ] || { renew=1; shift; }
stick=${1:?the folder of the USB stick}
repo=${REPO:-carun/packages}
main=$stick/carun-packages-main-key.gpg
[ -d "$stick" ] && [ -w "$stick" ] || { echo "make-key.sh: $stick is no folder that can be written" >&2; exit 2; }
case $(findmnt -no FSTYPE -T "$stick") in tmpfs|ramfs) [ -n "${TRY-}" ] || { echo "make-key.sh: $stick is in memory, and would be gone" >&2; exit 2; } ;; esac
[ "$(stat -c %d "$stick")" != "$(stat -c %d "$HOME")" ] || { echo "make-key.sh: $stick is on the disk of your home folder, not on a stick" >&2; exit 2; }
gh api "repos/$repo/environments/signing" > /dev/null || { echo "make-key.sh: gh cannot reach $repo, or it has no environment named signing" >&2; exit 2; }
if [ -n "$renew" ]; then [ -s "$main" ] || { echo "make-key.sh: there is no $main" >&2; exit 2; }
else [ ! -e "$main" ] && [ ! -e key.asc ] || { echo "make-key.sh: there is a key already. For a new signing key: --renew" >&2; exit 2; }; fi

umask 077
GNUPGHOME=$(mktemp -d -p /dev/shm)
export GNUPGHOME
trap 'gpgconf --kill all; rm -rf "$GNUPGHOME"' EXIT
GPG_TTY=$(tty) || true
export GPG_TTY
quiet=(gpg --batch --quiet --pinentry-mode loopback --passphrase "")

if [ -n "$renew" ]; then
    gpg --quiet --decrypt "$main" | "${quiet[@]}" --import
else
    # RSA, for the older systems that still cannot read the newer kinds.
    "${quiet[@]}" --quick-gen-key "carun packages <carun@protonmail.com>" rsa4096 cert never
fi
key=$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')
"${quiet[@]}" --quick-add-key "$key" rsa4096 sign 3y
new=$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { last = $10 } END { print last }')

echo "Choose a passphrase for the main key on the stick, and keep it somewhere else than the stick."
"${quiet[@]}" --armor --export-secret-keys "$key" > "$GNUPGHOME/main"
rm -f "$main.new"
gpg --quiet --no-symkey-cache --symmetric --cipher-algo AES256 --output "$main.new" "$GNUPGHOME/main"
sync "$main.new"
echo "Once more, to be sure that it opens again:"
gpgconf --kill gpg-agent
gpg --quiet --decrypt "$main.new" | cmp - "$GNUPGHOME/main"
mv "$main.new" "$main"
[ -n "$renew" ] || cp "$GNUPGHOME/openpgp-revocs.d/$key.rev" "$stick/carun-packages-revoke.asc"
sync "$stick"

"${quiet[@]}" --armor --export-secret-subkeys "$new!" | gh secret set SIGNING_SUBKEY --env signing -R "$repo"
gpg --batch --armor --export "$key" > key.asc
chmod 644 key.asc
echo
echo "Done. The main key is only on the stick: take it out and put it away."
echo "Now commit key.asc. Its fingerprint: $key"
