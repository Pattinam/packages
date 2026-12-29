#!/bin/bash
# Makes the repositories for apt and dnf from a folder of packages, and signs them.
#
#   GNUPGHOME=... tools/site.sh PACKAGES SITE
#
# The key ring has to hold the secret half of a signing key that belongs to key.asc. It needs apt-ftparchive
# (apt-utils), createrepo_c, rpmsign and rpmkeys (rpm), and gpg.
set -euo pipefail
here=$(dirname "$(dirname "$(realpath "$0")")")
in=$(realpath "${1:?the packages}")
[ ! -e "${2:?the site}" ] || { echo "site.sh: $2 is there already" >&2; exit 2; }
mkdir -p "$2"
site=$(realpath "$2")
url=${URL:-https://software.arunc.dev}
public=${PUBLIC:-$here/key.asc}

# The newest signing key in key.asc that has not run out: the ring has to have exactly this one.
key=$(gpg --batch --with-colons --show-keys "$public" |
    awk -F: -v now="$(date +%s)" '$1 == "sub" && $12 ~ /s/ && $2 !~ /[re]/ && ($7 == "" || $7 > now) { want = 1; next }
        $1 == "fpr" && want { last = $10; want = 0 } END { print last }')
[ -n "$key" ] || { echo "site.sh: key.asc has no signing key that is valid now" >&2; exit 1; }
gpg --batch --quiet --import "$public"
sign() { gpg --batch --yes --quiet --local-user "$key!" --digest-algo SHA256 "$@"; }

cp "$public" "$site/key.asc"

# apt
mkdir -p "$site/apt/pool"
cp "$in"/*.deb "$site/apt/pool/"
cd "$site/apt"
d=dists/stable/main/binary-amd64
mkdir -p "$d"
apt-ftparchive --arch amd64 packages pool > "$d/Packages"
gzip -9nk "$d/Packages"
apt-ftparchive -o APT::FTPArchive::Release::Origin=pattinam -o APT::FTPArchive::Release::Label=pattinam \
    -o APT::FTPArchive::Release::Suite=stable -o APT::FTPArchive::Release::Codename=stable \
    -o APT::FTPArchive::Release::Architectures=amd64 -o APT::FTPArchive::Release::Components=main \
    release dists/stable > "$site/Release"
mv "$site/Release" dists/stable/Release
sign --clearsign -o dists/stable/InRelease dists/stable/Release
sign --armor --detach-sign -o dists/stable/Release.gpg dists/stable/Release

# dnf
mkdir -p "$site/rpm"
cp "$in"/*.rpm "$site/rpm/"
cd "$site/rpm"
# Ubuntu's rpm looks for gpg by a name that is not there.
rpmsign --define "__gpg $(command -v gpg)" --define "_gpg_name $key!" --define "_gpg_digest_algo sha256" --addsign ./*.rpm > /dev/null
db=$(mktemp -d)
rpmkeys --dbpath "$db" --import "$public"
for f in *.rpm; do rpmkeys --dbpath "$db" --checksig "$f" | grep -q "signatures OK" || { echo "site.sh: $f is not signed well" >&2; exit 1; }; done
rm -rf "$db"
createrepo_c --quiet .
sign --armor --detach-sign -o repodata/repomd.xml.asc repodata/repomd.xml

cat > "$site/pattinam.sources" <<S
Types: deb
URIs: $url/apt
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/pattinam.asc
S
cat > "$site/pattinam.repo" <<S
[pattinam]
name=Packages by pattinam
baseurl=$url/rpm
gpgkey=$url/key.asc
gpgcheck=1
repo_gpgcheck=1
enabled=1
S
version=$(awk '$1 == "Package:" { p = $2 } $1 == "Version:" && p == "berth" { print $2 }' "$site/apt/$d/Packages" | sort -V | tail -n 1)
PUBLIC=$public "$here/tools/page.sh" "$site" "$url" "$version"
echo "site.sh: $(ls "$site/apt/pool" | wc -l) for apt, $(ls "$site"/rpm/*.rpm | wc -l) for dnf, signed by $key"
