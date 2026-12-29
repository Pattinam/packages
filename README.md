# Packages by pattinam

Repositories for apt and dnf with [berth](https://github.com/pattinam/berth), a desktop app for Podman containers. How to
use them is on [their page](https://packages.arunc.dev/).

## How it works
- A release of an app holds its `.deb` and `.rpm`, made by the app's own Action. This repository builds nothing.
- Once a day, or with `gh workflow run publish -R pattinam/packages`, the Action here takes the last releases of every app
  in `apps.txt`. `tools/fetch.sh` checks by GitHub's attestations that each file was made by that app's workflow for
  releases, at that tag, and stops if one was not.
- `tools/site.sh` signs the packages and the lists, and the result goes to GitHub Pages. It is not kept in git.
- The app needs no key and no leave to write here: it is this repository that comes and asks.

GitHub stops the daily run after 60 days without a commit here. Then start it by hand, and enable it again.

## The key
- The main key is made by `tools/make-key.sh`, which locks it with a passphrase. The owner keeps it, and it is not on
  GitHub. It signs no packages.
- The key that signs packages belongs to it. The owner has a copy, locked in the same way, and it is a secret of this
  repository's environment `signing`, which only the branch `main` may use.
- `key.asc` is for everyone. The signing key lasts three years; `tools/make-key.sh --renew` makes the next one. Then
  everybody has to fetch `key.asc` again: say so in good time.

## Trying it
`tools/test.sh FOLDER` does the whole way with a key that is thrown away: it installs the packages on Debian, Ubuntu
and Fedora in containers, and sees that a package which was changed afterwards is refused.

`tools/test-page.sh` reads the commands from the published page and runs them on the same systems, as they stand there.

Everything here is free software under the GNU GPL, version 3 or later.
