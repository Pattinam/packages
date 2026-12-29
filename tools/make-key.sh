#!/bin/bash
# Makes the keys that sign the packages. You run it once, in a terminal of your own:
#
#   tools/make-key.sh FOLDER             two files are written there, for you to keep
#   tools/make-key.sh --renew FOLDER     another signing key, when the old one is about to run out
#
# It needs gpg and gh. The keys are made in memory:
# - the main key goes into pattinam-main-key.asc. It is needed only to make a new signing key in some years, or to
#   declare one lost;
# - the signing key goes into pattinam-signing-key.asc, and to GitHub, as a secret that only the Action here can read;
# - key.asc, which everyone may have, goes into this folder, to be committed.
# Both files are locked with a passphrase that you choose. They are shown too, each short enough for a note in a
# password manager, and nothing goes to GitHub until you have stored them. Whoever has them and the passphrase can
# sign in your name: keep the two apart, and out of any repository.
set -euo pipefail
no() { echo "make-key.sh: $*" >&2; exit 2; }
renew=
[ "${1-}" != --renew ] || { renew=1; shift; }
case ${1-} in ""|-*) sed -n '2,/^set /{/^#/p}' "$0"; exit 2 ;; esac
folder=$(realpath -m "$1")
here=$(dirname "$(dirname "$(realpath "$0")")")
cd "$here"
repo=${REPO:-pattinam/packages}
main=$folder/pattinam-main-key.asc
signing=$folder/pattinam-signing-key.asc
[ -t 0 ] && [ -t 1 ] || no "run it in a terminal of your own: it shows you the keys"
for need in gpg gh; do command -v $need > /dev/null || no "$need is missing"; done
[ -d "$folder" ] && [ -w "$folder" ] || no "$folder is no folder that can be written"
case $folder/ in "$here"/*) no "$folder is in this repository, which is public" ;; esac
if [ -n "$renew" ]; then
    [ -s key.asc ] || no "there is no key.asc to renew"
    [ -s "$main" ] || no "there is no $main"
else
    [ ! -e key.asc ] || no "there is a key already. For a new signing key: --renew"
    [ ! -e "$main" ] && [ ! -e "$signing" ] || no "there are keys in $folder already"
fi
gh api "repos/$repo/environments/signing" > /dev/null || no "gh cannot reach $repo, or it has no environment named signing"

umask 077
GNUPGHOME=$(mktemp -d -p /dev/shm)
export GNUPGHOME
trap 'gpgconf --kill all; rm -rf "$GNUPGHOME"' EXIT
quiet=(gpg --batch --quiet --pinentry-mode loopback --passphrase "")
# With the passphrase, which goes by a pipe: arguments can be seen by every program.
with_pass() { gpg --batch --quiet --pinentry-mode loopback --no-symkey-cache --passphrase-fd 3 "$@" 3< <(printf '%s' "$pass"); }
# Locks the file $1 into $2, and sees that it opens again.
lock() {
    with_pass --armor --symmetric --cipher-algo AES256 --output "$GNUPGHOME/locked" "$1"
    with_pass --decrypt "$GNUPGHOME/locked" 2> /dev/null | cmp -s - "$1" || no "what was locked did not open again"
    cp "$GNUPGHOME/locked" "$2.new"
    sync "$2.new"
    cmp -s "$GNUPGHOME/locked" "$2.new" || no "$2.new was not written whole"
    mv "$2.new" "$2"
    rm "$GNUPGHOME/locked"
}

if [ -n "$renew" ]; then
    read -rsp "The passphrase of the keys: " pass; echo
    key=$(gpg --batch --with-colons --show-keys key.asc 2> /dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
    with_pass --decrypt "$main" 2> /dev/null > "$GNUPGHOME/main" || no "$main did not open"
    "${quiet[@]}" --import "$GNUPGHOME/main" 2> /dev/null || no "$main holds no key"
    gpg --batch --with-colons --list-secret-keys 2> /dev/null | grep -q "^fpr:*$key:" || no "$main holds another key than the one in key.asc"
    # The signing keys until now: packages signed with them are still about.
    "${quiet[@]}" --import key.asc 2> /dev/null
else
    read -rsp "Choose a passphrase for the keys: " pass; echo
    [ "${#pass}" -ge 12 ] || no "that is too short: at least 12 letters"
    read -rsp "Once more: " again; echo
    [ "$pass" = "$again" ] || no "the two were not the same"
    # RSA, for the older systems that still cannot read the newer kinds.
    "${quiet[@]}" --quick-gen-key "pattinam packages <carun@protonmail.com>" rsa4096 cert never 2> /dev/null
    key=$(gpg --batch --with-colons --list-secret-keys 2> /dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
    "${quiet[@]}" --armor --export-secret-keys "$key" > "$GNUPGHOME/main"
    lock "$GNUPGHOME/main" "$main"
fi
"${quiet[@]}" --quick-add-key "$key" rsa4096 sign 3y
new=$(gpg --batch --with-colons --list-secret-keys 2> /dev/null | awk -F: '$1 == "fpr" { last = $10 } END { print last }')
"${quiet[@]}" --armor --export-secret-subkeys "$new!" > "$GNUPGHOME/signing"
lock "$GNUPGHOME/signing" "$signing"

show() { printf '\n%s\n\n' "$1"; cat "$2"; }
[ -n "$renew" ] || show "THE MAIN KEY, also in $main" "$main"
show "THE SIGNING KEY, also in $signing" "$signing"
echo
echo "It is all locked with your passphrase. Store each text in a note of its own, with its BEGIN and END lines,"
echo "and the passphrase in another place."
read -rp "Then press Enter to send the signing key to GitHub, or Ctrl-C to stop here. " _

gh secret set SIGNING_SUBKEY --env signing -R "$repo" < "$GNUPGHOME/signing"
gpg --batch --armor --export "$key" > "$GNUPGHOME/public"
install -m 644 "$GNUPGHOME/public" key.asc
echo "The signing key is on GitHub. Now commit key.asc. Its fingerprint: $key"
