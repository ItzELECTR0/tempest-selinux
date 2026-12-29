#!/usr/bin/env bash
# Local-only signing rehearsal with disposable keys and an isolated install tree.
set -euo pipefail
export LC_ALL=C
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
export GNUPGHOME=$tmp/keys
mkdir -m700 "$GNUPGHOME"
trap 'gpgconf --kill gpg-agent || true; rm -rf -- "$tmp"' EXIT
cd "$tmp"
keygen=(gpg --batch --pinentry-mode loopback --passphrase fixture)
"${keygen[@]}" --quick-generate-key "TEMPEST test <fixture@example.invalid>" ed25519 cert 1d
pin=$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1=="fpr" && !n++ {print $10}')
"${keygen[@]}" --quick-add-key "$pin" ed25519 sign 1d
commit=1234567890abcdef1234567890abcdef12345678
identity="$pin:example/fork:$commit"

cp -r "$repo/tempest-selinux-utils"/{build.zig,cli} .
sed -i "s|const root = \"\";|const root = \"$tmp/tree\";|" cli/verify.zig
grep -Fq "const root = \"$tmp/tree\";" cli/verify.zig
echo "$identity" >cli/release.txt
zig build -j4
mkdir packages tree
for pkg in tempest-selinux-{utils,manager,policy} tempest-selinux; do
    mkdir "$pkg"
    (
        cd "$pkg"
        touch .MTREE .BUILDINFO
        printf 'pkgname = %s\npkgbase = %s\npkgver = 1-1\narch = any\nsize = 1\n' "$pkg" "$pkg" >.PKGINFO
        case $pkg in
            *-utils)
                install -Dm755 ../zig-out/bin/setempest usr/bin/setempest
                install -Dm755 ../zig-out/bin/read-booleans usr/lib/tempest/read-booleans ;;
            *-manager)
                mkdir -p usr/bin
                echo "$identity" >usr/bin/setempest-manager
                chmod +x usr/bin/setempest-manager ;;
            *-policy)
                mkdir -p usr/share/selinux/tempest etc/selinux
                echo policy >usr/share/selinux/tempest/tempest.pp
                touch etc/selinux/config.tempest ;;
        esac
        shopt -s dotglob
        bsdtar -cf - * | zstd -q > "../packages/$pkg-1-1-any.pkg.tar.zst"
    )
done

{ echo fixture; "${keygen[@]}" --armor --export-secret-subkeys "$pin"; } |
    bash "$repo/release/sign.sh" experimental "$pin" example/fork "$commit"
for file in signed/*.pkg.tar.zst signed/tempest-experimental.{db,files}; do
    gpg --batch --assert-signer "$pin" --verify "$file.sig" "$file"
done
cli=tree/usr/bin/setempest
bsdtar -xf signed/tempest-selinux-utils-*.pkg.tar.zst -C tree
"$cli" verify --json | python3 -c 'import json,sys; v=json.load(sys.stdin); assert v["state"]=="verified" and v["count"]==2 and v["manager"] is None'
for part in manager policy; do
    bsdtar -xf signed/tempest-selinux-"$part"-*.pkg.tar.zst -C tree
done
"$cli" verify --json | python3 -c 'import json,sys; v=json.load(sys.stdin); assert v["state"]=="verified" and v["policy"] and v["count"]==5 and len(v["manager"])==64'
reject() {
    if "$cli" verify --json >reply; then echo "Unexpected verification success for $1" >&2; exit 1; fi
    grep -Fq "\"failure\":\"$1\"" reply
}
meta=tree/usr/share/tempest/signatures
for item in tree/etc/selinux/config.tempest tree/usr/bin/setempest-manager "$meta/utils/files" "$meta/manager/setempest-manager.sig"; do
    cp "$item" original
    echo change >>"$item"
    if [[ $item == "$meta/"* ]]; then
        echo invalid >"$item"
        reject SignatureFailed
    else
        reject FileChanged
    fi
    mv original "$item"
done
mv "$meta/utils/files" files
reject InventoryUnavailable
mv files "$meta/utils/files"
mv "$meta/utils/setempest.sig" saved.sig
reject SignatureFailed
mv saved.sig "$meta/utils/setempest.sig"
cp "$meta/utils/files" original
sed -i '1s|example/fork|example/other|' "$meta/utils/files"
"${keygen[@]}" --yes -u "$pin" --detach-sign "$meta/utils/files"
reject DifferentRelease
mv original "$meta/utils/files"
"${keygen[@]}" --quick-generate-key "Wrong repository <wrong@example.invalid>" ed25519 sign 1d
gpg --batch --export wrong@example.invalid >"$meta/utils/key.gpg"
"${keygen[@]}" --yes -u wrong@example.invalid --detach-sign "$meta/utils/files"
reject UnexpectedSigner
echo "Offline signing and installed file checks passed."
