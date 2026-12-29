#!/bin/bash
# Tries the whole way with a key that is thrown away: signs packages, installs them on four systems the way the
# page says, and sees that a package which was changed afterwards is refused.
#
#   tools/test.sh FOLDER        with a .deb and a .rpm, as from tools/package.sh of berth or tools/fetch.sh
#
# It needs podman. Everything happens in containers that go away again.
set -euo pipefail
here=$(dirname "$(dirname "$(realpath "$0")")")
in=$(realpath "${1:?the packages}")
T=$(mktemp -d "${XDG_CACHE_HOME:-$HOME/.cache}/packages-test.XXXXXX")
trap 'podman unshare rm -rf "$T"' EXIT
in_a() { podman run --rm --security-opt label=disable "$@"; }

in_a -v "$here:/here:ro" -v "$in:/in:ro" -v "$T:/work" docker.io/library/ubuntu:24.04 bash -euc '
    apt-get -qq update
    DEBIAN_FRONTEND=noninteractive apt-get -qq install -y apt-utils createrepo-c rpm gnupg > /dev/null 2>&1
    quiet=(gpg --batch --quiet --pinentry-mode loopback --passphrase "")
    export GNUPGHOME=$(mktemp -d)
    "${quiet[@]}" --quick-gen-key "a test <test@example.org>" rsa4096 cert never 2> /dev/null
    key=$(gpg --batch --with-colons --list-secret-keys | awk -F: "\$1 == \"fpr\" { print \$10; exit }")
    "${quiet[@]}" --quick-add-key "$key" rsa4096 sign 3y
    gpg --batch --armor --export "$key" > /work/key.asc
    sub=$(gpg --batch --with-colons --list-secret-keys | awk -F: "\$1 == \"fpr\" { last = \$10 } END { print last }")
    "${quiet[@]}" --armor --export-secret-subkeys "$sub!" > /tmp/sub
    # As in the Action: a ring that has the signing key and not the main one.
    export GNUPGHOME=$(mktemp -d)
    gpg --batch --quiet --import /tmp/sub
    gpg --batch --list-secret-keys 2> /dev/null | grep -q "^sec#"
    mkdir /tmp/in; cp /in/*.deb /in/*.rpm /tmp/in
    PUBLIC=/work/key.asc URL=file:///site /here/tools/site.sh /tmp/in /work/site
    cp -r /work/site /work/spoiled
    for f in /work/spoiled/apt/pool/*.deb /work/spoiled/rpm/*.rpm; do printf x | dd of="$f" bs=1 seek=5000 conv=notrunc status=none; done
    chmod -R a+rX /work'

deb='set -e; export DEBIAN_FRONTEND=noninteractive
    install -d /etc/apt/keyrings; cp /site/key.asc /etc/apt/keyrings/pattinam.asc; cp /site/pattinam.sources /etc/apt/sources.list.d/
    apt-get -qq update; apt-get -qq install -y --no-install-recommends berth > /dev/null 2>&1; berth --version'
rpm='set -e; cp /site/pattinam.repo /etc/yum.repos.d/
    dnf -q -y install --setopt=install_weak_deps=False berth > /dev/null 2>&1; berth --version'
wrong=0
try() { # in the background, so what is wrong is told by how it ends: what, image, site, script, whether it should work
    if said=$(in_a -v "$T/$3:/site:ro" "$2" bash -c "$4" 2>&1); then is=yes; else is=no; fi
    [ "$is" = "$5" ] && mark=ok || { mark=WRONG; wrong=1; }
    echo "$mark  $1: $(tail -n 1 <<< "$said")"
    [ "$mark" = ok ]
}
try "Debian 12" docker.io/library/debian:12 site "$deb" yes &
try "Ubuntu 22.04" docker.io/library/ubuntu:22.04 site "$deb" yes &
try "Ubuntu 24.04" docker.io/library/ubuntu:24.04 site "$deb" yes &
try "Fedora 43" docker.io/library/fedora:43 site "$rpm" yes &
try "a changed .deb is refused" docker.io/library/debian:12 spoiled "$deb" no &
try "a changed .rpm is refused" docker.io/library/fedora:43 spoiled "$rpm" no &
for job in $(jobs -p); do wait "$job" || wrong=1; done
exit $wrong
