#!/usr/bin/env bash
set -euo pipefail
umask 077
export -n AUR_SSH_KEY AUR_SSH_PASSPHRASE
unset SSH_AGENT_PID SSH_AUTH_SOCK
tag=${1:?expected vX.Y.Z}
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ $# == 1 || ( $# == 2 && $2 == --check ) ]] || exit 2
work=$(mktemp -d)
cleanup() {
    if (( $? != 0 )) && [[ -f $work/ssh.log ]]; then
        awk '!/^debug[0-9]:/ || /^debug1: (Offering public key:|Server accepts key:)/' "$work/ssh.log" >&2 || true
    fi
    if [[ -n ${SSH_AGENT_PID:-} ]]; then ssh-agent -k >/dev/null || true; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
: "${AUR_SSH_KEY:?}"
printf '%s\n' "${AUR_KNOWN_HOSTS:?}" > "$work/known_hosts"
if [[ $(ssh-keygen -lf "$work/known_hosts" | awk '{print $2}') != SHA256:RFzBCUItH9LZS0cKB5UE6ceAYhBD5C8GeOBip8Z11+4 ]]; then
    echo 'AUR_KNOWN_HOSTS does not match the pinned AUR host key.' >&2
    exit 1
fi

agent=$(ssh-agent -s -a "$work/agent")
eval "$agent" >/dev/null
cat > "$work/askpass" <<'EOF'
#!/bin/sh
# Answer once so an incorrect passphrase cannot cause a prompt loop.
mkdir "$0.used" 2>/dev/null || exit 1
printf '%s\n' "$AUR_SSH_PASSPHRASE"
EOF
chmod 700 "$work/askpass"
if ! SSH_ASKPASS_REQUIRE=force SSH_ASKPASS="$work/askpass" AUR_SSH_PASSPHRASE="${AUR_SSH_PASSPHRASE:-}" \
    ssh-add -q - <<< "${AUR_SSH_KEY//$'\r'/}"; then
    echo 'Could not unlock AUR_SSH_KEY. Check the private key and AUR_SSH_PASSPHRASE.' >&2
    exit 1
fi
unset AUR_SSH_KEY AUR_SSH_PASSPHRASE
ssh-add -L > "$work/key.pub"
ssh-keygen -lf "$work/key.pub" | awk '{print "AUR deploy key fingerprint:", $2}'
ssh_cmd=(ssh -F /dev/null -i "$work/key.pub" -v -E "$work/ssh.log"
    -o BatchMode=yes -o IdentitiesOnly=yes -o HostKeyAlgorithms=ssh-ed25519
    -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$work/known_hosts")
if [[ ${2:-} == --check ]]; then
    "${ssh_cmd[@]}" -T aur@aur.archlinux.org help
    exit
fi
printf -v GIT_SSH_COMMAND '%q ' "${ssh_cmd[@]}"
export GIT_SSH_COMMAND
for pkg in tempest-selinux-{policy,utils,manager} tempest-selinux; do
    src="$PWD/out/aur/$pkg"
    repo="$work/$pkg"
    files=(PKGBUILD .SRCINFO LICENSE)
    if [[ $pkg == tempest-selinux-policy ]]; then files+=("$pkg.install"); fi
    grep -Fxq "pkgbase = $pkg" "$src/.SRCINFO"
    grep -Fxq "pkgver=${tag#v}" "$src/PKGBUILD"
    git -c init.defaultBranch=master clone "ssh://aur@aur.archlinux.org/$pkg.git" "$repo"
    (
        cd "$repo"
        if [[ -f .SRCINFO ]]; then
            prev=$(awk '$1=="pkgver" {print $3; exit}' .SRCINFO)
            [[ $(printf '%s\n' "$prev" "${tag#v}" | sort -V | tail -1) == "${tag#v}" ]]
        fi
        for file in "${files[@]}"; do
            [[ -f $src/$file && ! -L $src/$file && ! -L $file ]]
            install -m644 "$src/$file" "$file"
        done
        git add -f -- "${files[@]}"
        if git diff --cached --quiet; then exit; fi
        git -c user.name=ELECTRO -c user.email=ItzELECTR0@users.noreply.github.com commit -m "Update $pkg to $tag"
        git push origin HEAD:master
    )
done
