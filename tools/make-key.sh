#!/bin/bash
# Makes the key that signs the packages. You run it once, in a terminal of your own:
#
#   tools/make-key.sh FILE             the main key is written there, for you to keep
#   tools/make-key.sh --renew FILE     another signing key, when the old one is about to run out
#
# It needs gpg and gh. The key is made in memory, and nothing secret is printed:
# - the main key goes into FILE, locked with a passphrase that gpg asks you for. It is plain text, so a password
#   manager can hold it too. It is needed only to make a new signing key in some years, or to declare one lost.
#   Whoever has the file and the passphrase can sign in your name: keep the two apart, and FILE out of any repository;
# - the signing key goes straight to GitHub, as a secret that only the Action here can read;
# - key.asc, which everyone may have, goes into this folder, to be committed.
set -euo pipefail
no() { echo "make-key.sh: $*" >&2; exit 2; }
renew=
[ "${1-}" != --renew ] || { renew=1; shift; }
case ${1-} in ""|-*) sed -n '2,/^set /{/^#/p}' "$0"; exit 2 ;; esac
file=$(realpath -m "$1")
here=$(dirname "$(dirname "$(realpath "$0")")")
cd "$here"
repo=${REPO:-pattinam/packages}
for need in gpg gh; do command -v $need > /dev/null || no "$need is missing"; done
case $file in "$here"/*) no "$file is in this repository, which is public" ;; esac
if [ -n "$renew" ]; then
    [ -s key.asc ] || no "there is no key.asc to renew"
    [ -s "$file" ] || no "there is no $file"
else
    [ ! -e key.asc ] || no "there is a key already. For a new signing key: --renew"
    [ ! -e "$file" ] || no "$file is there already"
    [ -d "$(dirname "$file")" ] && [ -w "$(dirname "$file")" ] || no "nothing can be written to $(dirname "$file")"
fi
gh api "repos/$repo/environments/signing" > /dev/null || no "gh cannot reach $repo, or it has no environment named signing"

umask 077
GNUPGHOME=$(mktemp -d -p /dev/shm)
export GNUPGHOME
trap 'gpgconf --kill all; rm -rf "$GNUPGHOME"' EXIT
GPG_TTY=$(tty) || true
export GPG_TTY
quiet=(gpg --batch --quiet --pinentry-mode loopback --passphrase "")

if [ -n "$renew" ]; then
    key=$(gpg --batch --with-colons --show-keys key.asc 2> /dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
    gpg --quiet --decrypt "$file" > "$GNUPGHOME/main" || no "$file did not open"
    "${quiet[@]}" --import "$GNUPGHOME/main" 2> /dev/null || no "$file holds no key"
    gpg --batch --with-colons --list-secret-keys 2> /dev/null | grep -q "^fpr:*$key:" || no "$file holds another key than the one in key.asc"
    # The signing keys until now: packages signed with them are still about.
    "${quiet[@]}" --import key.asc 2> /dev/null
else
    # RSA, for the older systems that still cannot read the newer kinds.
    "${quiet[@]}" --quick-gen-key "pattinam packages <carun@protonmail.com>" rsa4096 cert never 2> /dev/null
    key=$(gpg --batch --with-colons --list-secret-keys 2> /dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
    "${quiet[@]}" --armor --export-secret-keys "$key" > "$GNUPGHOME/main"
    echo "Choose a passphrase for the main key."
    gpg --quiet --no-symkey-cache --armor --symmetric --cipher-algo AES256 --output "$GNUPGHOME/locked" "$GNUPGHOME/main"
    echo "Once more, to be sure that it opens again."
    gpgconf --kill gpg-agent
    gpg --quiet --decrypt "$GNUPGHOME/locked" | cmp -s - "$GNUPGHOME/main" || no "it did not open. Nothing was kept; try again"
    cp "$GNUPGHOME/locked" "$file"
    sync "$file"
    cmp -s "$GNUPGHOME/locked" "$file" || no "$file was not written whole"
    echo "The main key is in $file."
fi

"${quiet[@]}" --quick-add-key "$key" rsa4096 sign 3y
new=$(gpg --batch --with-colons --list-secret-keys 2> /dev/null | awk -F: '$1 == "fpr" { last = $10 } END { print last }')
"${quiet[@]}" --armor --export-secret-subkeys "$new!" | gh secret set SIGNING_SUBKEY --env signing -R "$repo"
gpg --batch --armor --export "$key" > "$GNUPGHOME/public"
install -m 644 "$GNUPGHOME/public" key.asc
echo "The signing key is on GitHub. Now commit key.asc. Its fingerprint: $key"
