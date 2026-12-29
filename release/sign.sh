#!/usr/bin/env bash
# Read one passphrase line followed by the armored signing subkey on stdin.
set -euo pipefail
umask 077
channel=${1:?expected stable or experimental}
fingerprint=${2:?expected primary fingerprint}
[[ $fingerprint =~ ^[0-9A-F]{40}$ ]]
repository=${3:?expected owner/repo}
commit=${4:?expected commit}
[[ $repository =~ ^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$ && $commit =~ ^[a-f0-9]{40}$ ]]
identity="$fingerprint:$repository:$commit"
source "$(dirname "$0")/sign-files.sh"
case $channel in
    stable) db=tempest ;;
    experimental) db=tempest-experimental ;;
    *) exit 2 ;;
esac
export GNUPGHOME
GNUPGHOME=$(mktemp -d)
trap 'gpgconf --kill gpg-agent || true; rm -rf -- "$GNUPGHOME"' EXIT
IFS= read -r passphrase
[[ -n $passphrase ]]
gpg --batch --import
gpg --batch --with-colons --list-secret-keys "$fingerprint" |
    awk -F: '$1=="sec" && $15=="#" {stub++} $1=="ssb" && $12~/s/ && $15=="+" {subkey++}
             END {exit !(stub==1 && subkey==1)}'

sign() {
    gpg --batch --pinentry-mode loopback --passphrase-fd 3 --local-user "$fingerprint" \
        --detach-sign "$1" 3<<<"$passphrase"
    gpg --batch --assert-signer "$fingerprint" --verify "$1.sig" "$1"
}

mkdir signed
cd signed
gpg --armor --export "$fingerprint" > tempest.asc
for pkg in tempest-selinux-{policy,utils,manager} tempest-selinux; do
    files=(../packages/"$pkg"-[0-9]*.pkg.tar.zst)
    [[ ${#files[@]} == 1 && -f ${files[0]} && ! -L ${files[0]} ]]
    file=${files[0]##*/}
    [[ $file =~ ^$pkg-[0-9][0-9a-z.]*-[0-9.]+-(any|x86_64)\.pkg\.tar\.zst$ ]]
    if [[ $pkg == tempest-selinux ]]; then
        cp -- "${files[0]}" "$file"
    else
        seal_package "$PWD/${files[0]}" "$PWD/$file" "${pkg#tempest-selinux-}"
    fi
    sign "$file"
done
repo-add --include-sigs "$db.db.tar.gz" ./*.pkg.tar.zst
for index in "$db.db" "$db.files"; do
    # GitHub release assets need regular files instead of repo-add's aliases.
    mv -fT "$index.tar.gz" "$index"
    sign "$index"
done
chmod 755 .
chmod 644 ./*
