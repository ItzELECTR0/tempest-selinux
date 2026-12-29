#!/usr/bin/env bash
# Run as the unprivileged builder in a fresh checkout.
set -euo pipefail
export QT_QPA_PLATFORM=offscreen
ref=${1:?expected a GitHub ref}
mkdir out out/packages
for pkg in tempest-selinux{,-policy,-utils,-manager}; do
    (cd "$pkg" && makepkg --verifysource && makepkg --printsrcinfo | diff -u .SRCINFO -)
done
make test
bash release/test-signing.sh

# The public identity is applied only to the binary repository build. Generate
# Stable sources and AUR metadata before enabling it.
deployment() {
    if [[ -n ${TEMPEST_DEPLOYMENT:-} ]]; then
        [[ $TEMPEST_DEPLOYMENT =~ ^[0-9A-F]{40}:[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+:[0-9a-f]{40}$ ]]
        export TEMPEST_RELEASE_ID="$TEMPEST_DEPLOYMENT"
    fi
}

case "$ref" in
    refs/tags/v*)
        python3 release/sources.py "${ref#refs/tags/}" out
        deployment
        # Build the same standalone recipes that AUR users get.
        export SRCDEST="$PWD/out/sources" PKGDEST="$PWD/out/packages" BUILDDIR="$PWD/.package-build"
        for pkg in tempest-selinux-{policy,utils,manager} tempest-selinux; do
            (cd "out/aur/$pkg" && makepkg --clean --noconfirm)
        done
        ;;
    refs/heads/main|refs/pull/*/merge)
        revision=$(git rev-list --count HEAD)
        suffix=".r$revision.g$(git rev-parse --short=12 HEAD)"
        (
            recipes=(tempest-selinux{,-policy,-utils,-manager}/PKGBUILD)
            for f in "${recipes[@]}"; do [[ ! -e $f.orig && ! -L $f.orig ]]; done
            restore_recipes() {
                for f in "${recipes[@]}"; do
                    if [[ -f $f.orig ]]; then mv "$f.orig" "$f"; fi
                done
            }
            trap restore_recipes EXIT
            sed -i.orig "/^pkgver=/s/$/$suffix/" "${recipes[@]}"
            deployment
            ./build-all.sh
        )
        cp dist/*.pkg.tar.zst out/packages/
        ;;
    *) echo "Unsupported ref: $ref" >&2; exit 1 ;;
esac
for file in out/packages/*.pkg.tar.zst; do pacman -Qip "$file"; done
