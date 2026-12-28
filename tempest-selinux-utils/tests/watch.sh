#!/usr/bin/bash
# Non-root integration test on a machine with the Wine loader policy already active.
set -euo pipefail
bin=$(realpath "${1:-zig-out/bin/setempest}")
work=$(mktemp -d)
watch=
cleanup() {
    if [[ -n $watch ]]; then kill "$watch" 2>/dev/null || true; wait "$watch" || true; fi
    find "$work" -depth -delete
}
trap cleanup EXIT
export HOME=$work
runner="$work/Proton Test"
mkdir -p "$runner/files/bin"
printf 'test' > "$runner/files/bin/wine"
chmod +x "$runner/files/bin/wine"
touch "$work/outside" "$runner/files/bin/winecfg"
ln -s "$work/outside" "$runner/files/bin/wine64"
ln "$work/outside" "$runner/files/bin/wineserver"
initial=$(stat -c %C "$runner/files/bin/wine")
"$bin" labels wine --dry-run --runner "$runner"
[[ $(stat -c %C "$runner/files/bin/wine") == "$initial" ]]
"$bin" watch --runner "$runner" &
watch=$!
verify() {
    for attempt in {1..100}; do
        kill -0 "$watch"
        if [[ $(stat -c %C "$runner/files/bin/wine") == *:tempest_wine_loader_t:* ]]; then return; fi
        sleep .05
    done
    echo 'Update was not labeled' >&2
    exit 1
}
verify
[[ $(stat -c %C "$work/outside") == "$initial" && $(stat -c %C "$runner/files/bin/winecfg") == "$initial" ]]
mkdir -p "$work/staging/files/bin"
cp /usr/bin/true "$work/staging/files/bin/wine"
mv "$runner" "$work/old"
mv "$work/staging" "$runner"
verify
cp /usr/bin/true "$work/update"
mv -T "$work/update" "$runner/files/bin/wine"
verify
"$bin" labels wine --dry-run --runner "$runner" 2>&1 | grep 'would repair 0, errors 0'
