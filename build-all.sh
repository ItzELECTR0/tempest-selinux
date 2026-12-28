#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

installer=()
if (( $# )); then
    if [[ $# != 1 || ( $1 != -i && $1 != --install ) ]]; then
        echo 'Usage: ./build-all.sh [-i|--install]' >&2
        exit 2
    fi

    if command -v paru >/dev/null; then
        installer=(paru)
    elif command -v yay >/dev/null; then
        installer=(yay)
    elif ! command -v pacman >/dev/null; then
        echo 'Installing requires paru, yay or pacman.' >&2
        exit 1
    elif command -v doas >/dev/null; then
        installer=(doas pacman)
    elif command -v sudo >/dev/null; then
        installer=(sudo pacman)
    else
        echo 'Installing with pacman requires `sudo` or `doas`.' >&2
        exit 1
    fi
fi

packages=(tempest-selinux-{policy,utils,manager} tempest-selinux)
for dir in dist "${packages[@]}"; do
    if [[ -L $dir ]]; then
        echo "Refusing to clean a symlinked directory: $dir" >&2
        exit 1
    fi
done

mkdir -p dist
exec 9<dist
flock -n 9 || { echo 'Another TEMPEST build is running.' >&2; exit 1; }

tmp=$(realpath -- "${TMPDIR:-/tmp}")
work=$(mktemp -d "$tmp/tempest.XXXXXXXX")
stage=
cleanup() {
    rm -rf -- "$work"
    if [[ -n $stage ]]; then rm -rf -- "$stage"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
stage=$(mktemp -d "$PWD/dist/.build.XXXXXXXX")

(
    export BUILDDIR="$work/build" XDG_CACHE_HOME="$work/cache"
    export ZIG_GLOBAL_CACHE_DIR="$work/zig" CCACHE_DIR="$work/ccache"
    export TMPDIR="$work"
    cpus=$(python3 -c 'import os; print(",".join(map(str, sorted(os.sched_getaffinity(0))[:8])))')
    nice -n 19 ionice -c 3 taskset -c "$cpus" make -j1 PKGDEST="$stage" all
)

stale=()
targets=()
for pkg in "${packages[@]}"; do
    archives=("$stage/$pkg"-[0-9]*.pkg.tar{,.*})
    if [[ ! -s ${archives[0]:-} || ${archives[0]:-} == *.sig ]]; then
        echo "Missing package: $pkg" >&2
        exit 1
    fi
    targets+=("dist/${archives[0]##*/}")

    for old in {dist,"$pkg"}/"$pkg"-*.pkg.tar{,.*}; do
        name=${old##*/}
        [[ $name =~ ^$pkg(-debug)?-[^-]+-[^-]+-[^.-]+\.pkg\.tar(\.[^.]+)?(\.sig)?$ ]] || continue
        if [[ $old != dist/* || ! -e $stage/$name ]]; then stale+=("$old"); fi
    done
done

built=("$stage"/*)
mv -ft dist -- "${built[@]}"
rm -f -- "${stale[@]}"

# Clear outputs left by direct makepkg, Zig and CMake builds.
for pkg in "${packages[@]}"; do
    rm -rf -- "$pkg"/{src,pkg,.zig-cache,zig-out}
done
rm -rf -- tempest-selinux-manager/build
printf 'Built dist/%s\n' "${built[@]##*/}"

if (( ${#installer[@]} )); then
    "${installer[@]}" -U "${targets[@]}"
fi
