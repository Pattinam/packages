#!/bin/bash
# Fetches the packages of the last releases of every app in apps.txt, and checks that each was made by that
# repository's own workflow for releases, not put there by someone's hand.
#
#   tools/fetch.sh FOLDER
#
# It needs gh. Drafts and pre-releases are left out.
set -euo pipefail
cd "$(dirname "$(dirname "$(realpath "$0")")")"
out=${1:?where to}
mkdir -p "$out"
while read -r repo keep; do
    case $repo in ""|"#"*) continue ;; esac
    # As GitHub writes it: attestations tell capitals from small letters.
    repo=$(gh api "repos/$repo" --jq .full_name < /dev/null)
    tags=$(gh release list -R "$repo" --exclude-drafts --exclude-pre-releases --limit "$keep" --json tagName --jq '.[].tagName')
    [ -n "$tags" ] || { echo "$repo has no release yet"; continue; }
    for tag in $tags; do
        t=$(mktemp -d)
        gh release download "$tag" -R "$repo" -D "$t" -p '*.deb' -p '*.rpm' < /dev/null
        for f in "$t"/*; do
            gh attestation verify "$f" --repo "$repo" --signer-workflow "$repo/.github/workflows/release.yml" \
                --source-ref "refs/tags/$tag" < /dev/null > /dev/null
            echo "$repo $tag: $(basename "$f") is from its workflow"
        done
        mv "$t"/* "$out/"
        rmdir "$t"
    done
done < apps.txt
