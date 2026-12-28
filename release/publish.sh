#!/usr/bin/env bash
set -euo pipefail
channel=${1:?expected stable or experimental}
: "${GH_REPO:?}" "${GITHUB_SHA:?}" "${GITHUB_REF_NAME:?}"
case "$channel" in
    stable)
        tag=$GITHUB_REF_NAME
        [[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
        newest=$(git tag -l | grep -Ex 'v[0-9]+\.[0-9]+\.[0-9]+' | sort -V | tail -1)
        [[ $tag == "$newest" ]] || { echo "Newer tag exists: $newest" >&2; exit 1; }
        git merge-base --is-ancestor "$GITHUB_SHA" origin/main
        if gh release view "$tag" >/dev/null 2>&1; then
            # A rerun must never change the files referenced by published AUR checksums.
            gh release download "$tag" -p '*.tar.xz' -D previous
            diff -qr previous out/sources
        else
            gh release create "$tag" --verify-tag --latest=false -t "TEMPEST $tag" \
                -n 'Source archives for the Stable AUR packages.' out/sources/*.tar.xz
        fi
        flags=(--latest)
        ;;
    experimental)
        [[ $GITHUB_REF_NAME == main ]]
        [[ $(gh api "repos/$GH_REPO/commits/main" --jq .sha) == "$GITHUB_SHA" ]] ||
            { echo 'A newer main commit is available.' >&2; exit 1; }
        flags=(--prerelease --latest=false)
        ;;
    *) exit 2 ;;
esac

cd out/signed
notes="Built from $GITHUB_SHA. See https://github.com/$GH_REPO/blob/$GITHUB_SHA/docs/REPOSITORY.md before installing."
if ! gh release view "$channel" >/dev/null 2>&1; then
    gh release create "$channel" --target "$GITHUB_SHA" -t "${channel^}" -n "$notes" "${flags[@]}" ./*
    exit
fi

# Make packages downloadable before replacing the indexes that reference them.
old=$(gh release view "$channel" --json assets --jq '.assets[].name')
gh release upload "$channel" --clobber tempest.asc ./*.pkg.tar.zst{,.sig}
gh release upload "$channel" --clobber ./*.files{,.sig}
gh release upload "$channel" --clobber ./*.db{,.sig}
gh api -X PATCH "repos/$GH_REPO/git/refs/tags/$channel" -f sha="$GITHUB_SHA" -F force=true >/dev/null
gh release edit "$channel" -t "${channel^}" -n "$notes" "${flags[@]}"
while IFS= read -r asset; do
    if [[ $asset =~ ^tempest-selinux(-policy|-utils|-manager)?-[0-9][0-9a-z.]*-[0-9.]+-(any|x86_64)\.pkg\.tar\.zst(\.sig)?$ && ! -e $asset ]]; then
        gh release delete-asset "$channel" "$asset" --yes
    fi
done <<<"$old"
