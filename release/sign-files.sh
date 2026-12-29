# Sourced only by the offline signer. Never run package hooks or packaged code.
# Use the shipped bytes, after makepkg has stripped and compressed the files.
seal_package() (
    local input=$1 output=$2 part=$3 root meta path
    root=$(mktemp -d)
    trap 'rm -rf -- "$root"' EXIT
    export LC_ALL=C
    # Only the regular files and directories produced by the TEMPEST recipes.
    bsdtar -tvf "$input" | awk 'substr($0,1,1) !~ /^[-d]$/ {exit 1}'
    bsdtar -tf "$input" | awk '
        !/^[a-zA-Z0-9._+\/-]+$/ || /^\// || /(^|\/)\.\.?($|\/)/ || seen[$0]++ {exit 1}
        !/^(etc|usr|var)\// && !/^\.(BUILDINFO|PKGINFO|MTREE|INSTALL)$/ {exit 1}
    '
    cd "$root"
    bsdtar -xpf "$input" --no-same-owner --no-acls --no-xattrs --no-fflags
    [[ -f .PKGINFO && -f .MTREE && ! -e usr/share/tempest/signatures ]]
    grep -Fxq "pkgname = tempest-selinux-$part" .PKGINFO
    case $part in
        utils) binaries=(usr/bin/setempest usr/lib/tempest/read-booleans) ;;
        manager) binaries=(usr/bin/setempest-manager) ;;
        policy) binaries=(); [[ -s usr/share/selinux/tempest/tempest.pp ]] ;;
        *) exit 2 ;;
    esac
    if (( ${#binaries[@]} )); then
        grep -aFq -- "$identity" "${binaries[0]}" || {
            echo "Missing or mismatched release identity in $part" >&2
            exit 1
        }
    fi

    # Create the inventory before adding verification material. Empty files count.
    dirs=(usr)
    if [[ -d etc ]]; then dirs+=(etc); fi
    if [[ -d var ]]; then dirs+=(var); fi
    printf 'TEMPEST-v1 %s %s\n' "$identity" "$part" > .inventory
    find "${dirs[@]}" -type f -print0 | sort -z | xargs -0r sha256sum >> .inventory
    meta=usr/share/tempest/signatures/$part
    umask 022
    mkdir -p "$meta"
    mv .inventory "$meta/files"
    gpg --batch --export "$fingerprint" > "$meta/key.gpg"
    [[ -s $meta/key.gpg ]]
    sign "$meta/files"
    for path in "${binaries[@]}"; do
        [[ -x $path && -s $path ]]
        sign "$path"
        mv "$path.sig" "$meta/${path##*/}.sig"
    done
    chmod 644 "$meta"/*

    # Keep pacman's file list, installed size and integrity metadata consistent.
    bytes=$(find "${dirs[@]}" -type f -printf '%s\n' | awk '{sum += $1} END {print sum}')
    sed -i "s/^size = .*/size = $bytes/" .PKGINFO
    touch -r .BUILDINFO .PKGINFO usr/share{,/tempest} "$meta" "$meta"/*
    list_files() { find . -mindepth 1 -printf '%P\0' | sort -z; }
    list_files | bsdtar -cnf - --format=mtree --uid 0 --gid 0 \
        --options='!all,use-set,type,uid,gid,mode,time,size,sha256,link' \
        --null --files-from - --exclude .MTREE | gzip -cn >.MTREE
    touch -r .BUILDINFO .MTREE
    list_files | bsdtar --no-fflags --no-read-sparse -cnf - --uid 0 --gid 0 --uname root --gname root \
        --null --files-from - | zstd -q -T2 > "$output"
)
