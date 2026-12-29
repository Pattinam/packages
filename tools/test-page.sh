#!/bin/bash
# Reads the commands from the published page and runs them, exactly as they stand there, on clean systems.
#
#   tools/test-page.sh [ADDRESS]
#
# It needs podman and python3. Everything happens in containers that go away again.
set -euo pipefail
url=${1:-https://packages.arunc.dev}
page=$(curl -fsS "$url/")
# The commands under the heading that has the word $1.
commands() { python3 -c '
import html, re, sys
part = [p for p in sys.stdin.read().split("<h2>")[1:] if sys.argv[1] in p.split("</h2>")[0]][0]
print(html.unescape(re.search("<pre>(.*?)</pre>", part, re.S).group(1)))' "$1" <<< "$page"; }
debian=$(commands Debian) fedora=$(commands Fedora)
# What a container lacks beside a computer: sudo, curl, and someone who answers yes.
sudo='printf "#!/bin/sh\nexec \"\$@\"\n" > /usr/local/bin/sudo; chmod +x /usr/local/bin/sudo'
apt='export DEBIAN_FRONTEND=noninteractive; echo "APT::Get::Assume-Yes \"true\";" > /etc/apt/apt.conf.d/yes
    apt-get -qq update; apt-get -qq install curl ca-certificates'
dnf='echo assumeyes=True >> /etc/dnf/dnf.conf'
end='echo "$(berth --version), $(command -v berth)"'
try() { # what, image, before, commands
    if said=$(podman run --rm "$2" bash -euc "{ $sudo; $3; $4
        } > /tmp/said 2>&1 || { tail -n 15 /tmp/said; exit 1; }; $end" 2>&1); then echo "ok  $1: $(tail -n 1 <<< "$said")"
    else echo "WRONG  $1:"; echo "$said"; return 1; fi
}
try "Debian 12" docker.io/library/debian:12 "$apt" "$debian" &
try "Ubuntu 22.04" docker.io/library/ubuntu:22.04 "$apt" "$debian" &
try "Ubuntu 24.04" docker.io/library/ubuntu:24.04 "$apt" "$debian" &
try "Fedora 43" docker.io/library/fedora:43 "$dnf" "$fedora" &
wrong=0
for job in $(jobs -p); do wait "$job" || wrong=1; done
exit $wrong
