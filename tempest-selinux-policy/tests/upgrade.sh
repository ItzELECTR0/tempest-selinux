#!/usr/bin/bash
# Keep the real entry points but redirect every SELinux operation to the fixture.
set -euo pipefail
export fixture
fixture=$(mktemp -d)
trap 'find "$fixture" -depth -delete' EXIT
mkdir -p "$fixture"/{etc/selinux/tempest,usr/share/selinux/tempest,sys/fs/selinux/booleans,var/lib/selinux/tempest/active,bin}
echo test >"$fixture/usr/share/selinux/tempest/tempest.pp"
echo base >"$fixture/usr/share/selinux/tempest/base.pp"
cp config "$fixture/etc/selinux/config.tempest"
cat >"$fixture/bin/mock" <<'MOCK'
#!/usr/bin/bash
set -eu
name=${0##*/}
if [[ $name == selinuxenabled ]]; then [[ -e "$fixture/enabled" ]]; exit; fi
echo "$name $*" >>"$fixture/calls"
case "$name $1" in
    "restorecon -nRIvx") exit 0 ;;
    "restorecon -RIx")
        [[ ! -e "$fixture/repair-fail" ]]
        rm -f "$fixture/unlabeled" ;;
    "restorecon -Ix")
        [[ -e "$fixture/sys/fs/selinux/booleans/tempest_user_admin" && ! -e "$fixture/label-fail" ]] ;;
    "semodule -s")
        [[ ! -e "$fixture/unlabeled" ]]
        if [[ $3 == -R ]]; then
            [[ ! -e "$fixture/reload-fail" ]]
            if [[ ! -e "$fixture/shadowed" ]]; then
                touch "$fixture/sys/fs/selinux/booleans/tempest_user_wayland"
                touch "$fixture/sys/fs/selinux/booleans/tempest_user_admin"
            fi
        else
            [[ "$*" == "-s tempest -n -X 100 -i $fixture/usr/share/selinux/tempest/base.pp $fixture/usr/share/selinux/tempest/tempest.pp" ]]
            [[ ! -e "$fixture/fail" ]]
        fi ;;
    *) exit 2 ;;
esac
MOCK
chmod +x "$fixture/bin/mock"
for cmd in selinuxenabled restorecon semodule; do ln -s mock "$fixture/bin/$cmd"; done
sed -E "s@/(usr/bin/doas|usr/bin/sudo|usr/lib/tempest/read-booleans|run/doas|var/lib/tempest)@$fixture/\\1@g;s@/(etc/selinux|usr/share/selinux|var/lib/selinux|sys/fs/selinux)/@$fixture/\\1/@g;s@/usr/bin/(semodule|selinuxenabled|restorecon)@$fixture/bin/\\1@g" \
    policy-sync >"$fixture/sync"
sed "s@/usr/lib/tempest/policy-sync@$fixture/sync@g" tempest-selinux-policy.install >"$fixture/test"
if grep -E '/usr/bin/(restorecon|semodule|selinuxenabled)|/usr/lib/tempest/policy-sync' "$fixture"/{test,sync}; then exit 1; fi
source "$fixture/test"
calls="$fixture/calls"
post_install
cmp config "$fixture/etc/selinux/config"
[[ $(wc -l <"$calls") == 1 ]]
touch "$fixture/enabled"
post_upgrade
[[ $(wc -l <"$calls") == 2 ]]
touch "$fixture/sys/fs/selinux/booleans/tempest_mkinitcpio" "$fixture/unlabeled"
bash "$fixture/sync" --preview
[[ -e "$fixture/unlabeled" && $(wc -l <"$calls") == 3 ]]
post_upgrade
[[ $(wc -l <"$calls") == 6 && $(tail -1 "$calls") == 'semodule -s tempest -R' ]]
grep -Fxq "restorecon -RIx $fixture/etc/selinux/tempest $fixture/var/lib/selinux/tempest" "$calls"
echo SELINUXTYPE=other >"$fixture/etc/selinux/config"
post_upgrade
if bash "$fixture/sync" --apply; then exit 1; fi
[[ $(wc -l <"$calls") == 7 && $(cat "$fixture/etc/selinux/config") == SELINUXTYPE=other ]]
cp config "$fixture/etc/selinux/config"
rm "$fixture/sys/fs/selinux/booleans/tempest_user_admin"
for failure in repair-fail fail reload-fail shadowed; do
    >"$calls"
    touch "$fixture/$failure"
    if post_upgrade; then exit 1; fi
    case $failure in
        repair-fail) [[ $(wc -l <"$calls") == 1 ]] ;;
        fail) [[ $(wc -l <"$calls") == 2 ]] ;;
        *) [[ $(wc -l <"$calls") == 3 ]] ;;
    esac
    rm "$fixture/$failure"
done
mkdir -p "$fixture"/{usr/bin,usr/lib/tempest,run/doas,var/lib/tempest}
touch "$fixture"/{usr/bin/doas,usr/bin/sudo,usr/lib/tempest/read-booleans,var/lib/tempest/pending,label-fail}
if bash "$fixture/sync" --apply; then exit 1; fi
rm "$fixture/label-fail"
>"$calls"
bash "$fixture/sync" --apply
[[ $(sed -n '3p' "$calls") == 'semodule -s tempest -R' ]]
for path in usr/bin/doas usr/bin/sudo usr/lib/tempest/read-booleans run/doas var/lib/tempest var/lib/tempest/pending; do
    grep -Fxq "restorecon -Ix $fixture/$path" "$calls"
done
echo 'Upgrade guard tests passed.'
