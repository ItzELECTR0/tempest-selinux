#!/usr/bin/env bash
# Only run in an ephemeral Arch container on the hosted runner.
set -euo pipefail
[[ -f /.dockerenv && $PWD == /work && $EUID == 0 ]] || exit 1
pacman -Syu --needed --noconfirm base-devel git python zig cmake ninja qt6-base \
    qt6-declarative qt6-svg polkit desktop-file-utils procps-ng systemd json-c \
    python-audit python-networkx python-setuptools audit pcre2 pam
mkdir /tmp/selinux
(
    cd /tmp/selinux
    while read -r hash file; do
        curl -fLsS --retry 3 -O "https://github.com/archlinuxhardened/selinux/releases/download/ArchLinux-SELinux/$file"
    done < /work/release/selinux.sha256
    sha256sum --strict -c /work/release/selinux.sha256
    pacman -U --noconfirm ./*.pkg.tar.zst
)
useradd -m builder
chown -R builder:builder /work
runuser -u builder -- bash release/build.sh "$1"
