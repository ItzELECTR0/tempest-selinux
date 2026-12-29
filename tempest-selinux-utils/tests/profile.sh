#!/usr/bin/bash
set -euo pipefail
export TEST_LOGIN=$(id -un)
(( UID >= 1000 && UID != 65534 )) || { echo 'Run as a regular user.' >&2; exit 1; }
tmp=$(mktemp -d)
trap 'find "$tmp" -depth -delete' EXIT
cp cli/* "$tmp/"
cd "$tmp"
sed -i -E 's|/usr/bin/([a-z]+)|./mock-\1|g; s|/dev/nvidia|./missing-nvidia|g' *.zig
sed -i 's|/usr/lib/tempest/policy-sync|./helper|g' *.zig
sed -i 's/^int active_boolean(/int unused_boolean(/' linux.c
cat >>linux.c <<'MOCK'
int active_boolean(const char *key) {
    if (!strcmp(key, "tempest_user_tmpfs_execute")) return -2;
    if (!strcmp(key, "tempest_wine_loaders")) return -1;
    if (!strcmp(key, "tempest_user_admin")) return !access("live", F_OK);
    return !strcmp(key, "tempest_mkinitcpio");
}
MOCK
sed -i 's|/var/lib/tempest|./state|; s/^int profile_ready(/int unused_ready(/; s/^int profile_effective(/int unused_effective(/' profile.c
if grep -E '/usr/bin/|/dev/nvidia|/usr/lib/tempest/' *.zig || grep -F /var/lib/tempest profile.c; then exit 1; fi
cat >>profile.c <<'MOCK'
int profile_ready(const char *l, const char *u, const char *r, const char *d, const char *m, int repair) {
    return access("not-ready", F_OK) && (access("bad-label", F_OK) || repair);
}
int profile_effective(const char *l, const char *u, const char *r) {
    return access("bad-effective", F_OK) != 0;
}
MOCK
cat >mock-semanage <<'MOCK'
#!/usr/bin/bash
set -eu
[[ "$1 $2 $3" == "login -S tempest" ]]
echo "$*" >>mock.calls
if [[ $4 == -n && $5 == -l ]]; then [[ ! -e unreadable ]]; cat db; exit; fi
[[ $4 == -N ]]
if [[ -e direct ]]; then
    [[ ! -e state/pending && ! -e armed ]]
else
    [[ -s state/pending && -e armed ]]
fi
set -- "$1" "$2" "$3" "${@:5}"
[[ ! -e fail-write ]]
head -1 db >new
if [[ $4 == -d ]]; then
    [[ $5 == "$TEST_LOGIN" ]]
else
    [[ "$5 $7 $9" == "-s -r $TEST_LOGIN" ]]
    [[ $4 == -m && $(wc -l <db) == 2 || $4 == -a && $(wc -l <db) == 1 ]]
    printf '%s %s %s *\n' "$9" "$6" "$8" >>new
fi
mv new db
MOCK
cat >mock-systemctl <<'MOCK'
#!/usr/bin/bash
set -eu
if [[ $1 == --user && $* == *tempest-watch.service* ]]; then
    echo "$*" >>watch.calls
    [[ ! -e offline ]]
    read -r active startup <watch.state
    if [[ $2 == show ]]; then
        [[ $* == '--user show tempest-watch.service --property=LoadState,ActiveState,UnitFileState' ]]
        if [[ -e huge ]]; then head -c 1024 /dev/zero; exit; fi
        echo "ActiveState=$active"
        echo "LoadState=loaded"
        echo "UnitFileState=$startup"
        exit
    fi
    [[ $2 == --no-ask-password && ${!#} == tempest-watch.service ]]
    [[ $# == 4 || ( $# == 5 && $4 == --now ) ]]
    [[ ! -e ignore ]] || exit 0
    case $3 in
        start) active=active ;;
        stop) active=inactive ;;
        enable) startup=enabled; if [[ $4 == --now ]]; then active=active; fi ;;
        disable) startup=disabled; if [[ $4 == --now ]]; then active=inactive; fi ;;
        *) exit 1 ;;
    esac
    if [[ -e broken ]]; then echo "failed $startup" >watch.state; exit 1; fi
    echo "$active $startup" >watch.state
    exit
fi
[[ ! -e direct ]]
case $1 in
    enable) [[ -s state/pending && ! -e fail-arm ]]; touch armed ;;
    disable) [[ ! -e state/pending ]]; rm -f armed ;;
    is-enabled) [[ -e armed ]]; echo enabled ;;
    show) if [[ $2 == tempest-profile-rollback.timer ]]; then echo waiting; else echo loaded; fi ;;
    list-timers) [[ -e armed ]] ;;
    --system) echo 123 ;;
    --user) if [[ $3 == pipewire.service ]]; then echo 0; else echo 123; fi ;;
    *) exit 1 ;;
esac
MOCK
cat >mock-loginctl <<'MOCK'
#!/usr/bin/bash
if [[ $4 == Sessions ]]; then [[ -e logged-out ]] || echo 4; exit 0; else echo yes; fi
MOCK
cat >mock-ps <<'MOCK'
#!/usr/bin/bash
cat manager
MOCK
cat >mock-id <<'MOCK'
#!/usr/bin/bash
echo user_u:user_r:user_t:s0
MOCK
cat >mock-busctl <<'MOCK'
#!/usr/bin/bash
if [[ $3 == status ]]; then echo "Label=$(cat manager)"; fi
MOCK
cat >mock-sestatus <<'MOCK'
#!/usr/bin/bash
echo 'SELinux status: enabled'
MOCK
cat >mock-bash <<'MOCK'
#!/usr/bin/bash
[[ $1 == ./helper && $# == 2 ]] || exit 1
echo "$2" >>sync.calls
MOCK
sed -i "s|/usr/lib/tempest/read-booleans|./mock-reader|g" settings.c
cat >mock-reader <<'MOCK'
#!/usr/bin/bash
if [[ -f malformed ]]; then echo '{"tempest_user_admin":"on"}'; exit; fi
if [[ -f saved ]]; then echo '{"tempest_user_admin":1}'; else echo '{"tempest_user_admin":0}'; fi
MOCK
cat >mock-setsebool <<'MOCK'
#!/usr/bin/bash
set -eu
echo "$*" >>writes
if [[ $1 == -P ]]; then
    shift
    if [[ $2 == on ]]; then touch saved; else rm -f saved; fi
fi
[[ $1 == tempest_user_admin ]]
[[ ! -e stale ]] || exit 0
if [[ $2 == on ]]; then touch live; else rm -f live; fi
MOCK
cat >mock-doas <<'MOCK'
#!/usr/bin/bash
echo "$0 $*" >>elevated
exit 9
MOCK
cp mock-doas mock-sudo
chmod +x mock-*
zig build-exe main.zig linux.c profile.c settings.c -lc -lselinux -lsystemd -lsemanage -ljson-c -femit-bin=test-profile
profile() { fakeroot ./test-profile profile "$@"; }
reject() { if profile "$@"; then echo "Unexpected success: $*" >&2; exit 1; fi; }
clean() { [[ ! -e state/pending && ! -e armed ]]; }
echo '__default__ user_u s0 *' >db
./test-profile verify --json | python3 -c 'import json,sys; assert json.load(sys.stdin)==dict(schema=1,state="local")'
if ./test-profile verify --json --json || ./test-profile verify --unexpected; then exit 1; fi
watch_reject() { if ./test-profile watch "$@"; then echo "Unexpected success: $*" >&2; exit 1; fi; }
watch_reject restart
watch_reject status --dry-run
watch_reject start --now
watch_reject stop --expect active
watch_reject enable --now --now
watch_reject enable --dry-run --apply
watch_reject disable --runner /tmp
watch_reject --json
if fakeroot ./test-profile watch start; then exit 1; fi
[[ ! -e watch.calls ]]
echo "inactive disabled" >watch.state
./test-profile watch status --json | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["schema"]==1 and d["unit"]=="tempest-watch.service" and d["active"]=="inactive" and d["startup"]=="disabled"'
./test-profile watch enable --now --dry-run | grep -q 'Would run systemctl --user enable --now tempest-watch.service'
watch_reject start --expect active disabled --json | grep -q WatchStateChanged
! grep -q -- --no-ask-password watch.calls
./test-profile watch start --expect inactive disabled
[[ $(cat watch.state) == "active disabled" ]]
./test-profile watch enable
[[ $(cat watch.state) == "active enabled" ]]
./test-profile watch stop --apply
[[ $(cat watch.state) == "inactive enabled" ]]
./test-profile watch disable
[[ $(cat watch.state) == "inactive disabled" ]]
touch broken
watch_reject enable --now --json | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["failure"]=="WatchCommandFailed" and d["active"]=="failed" and d["startup"]=="enabled"'
rm broken
./test-profile watch enable --now
[[ $(cat watch.state) == "active enabled" ]]
touch ignore
watch_reject disable --now --json | grep -q WatchChangeUnconfirmed
rm ignore
./test-profile watch disable --now
[[ $(cat watch.state) == "inactive disabled" ]]
for fault in offline huge; do
    touch "$fault"
    watch_reject start --json | grep -q WatchManagerUnavailable
    rm "$fault"
done
[[ ! -e elevated ]]
./test-profile status >status.log 2>status.err
grep -q "setempest policy sync" status.err
grep -Eq 'missing +tempest_user_tmpfs_execute' status.log
grep -Eq 'unreadable +tempest_wine_loaders' status.log
grep -Eq 'off +tempest_user_admin' status.log
grep -Eq 'on +tempest_mkinitcpio' status.log
grep -Eq 'off +tempest_container_gpu$' status.log
./test-profile bool container_gpu on --runtime --dry-run >gpu.log 2>&1
grep -q 'tempest_container_gpu .*off -> on' gpu.log
[[ ! -e writes && ! -e elevated ]]
./test-profile status --json | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["schema"]==1 and d["booleans"][0]["active"]=="off"'
./test-profile bool user_admin
./test-profile bool user_admin on --runtime --dry-run
if ./test-profile bool user_admin on --runtime --runtime; then exit 1; fi
if ./test-profile bool ../bad on; then exit 1; fi
if ./test-profile profile set "$TEST_LOGIN" invalid; then exit 1; fi
for args in "set $TEST_LOGIN user --permanent --permanent" "confirm $TEST_LOGIN --permanent" "set $TEST_LOGIN user --permanent --unexpected"; do
    if ./test-profile profile $args; then exit 1; fi
done
if TEMPEST_SU=/bin/sh ./test-profile policy sync; then exit 1; fi
[[ ! -e elevated && ! -e writes ]]
unset TEMPEST_SU
if ./test-profile bool user_admin on; then exit 1; fi
grep -Fxq './mock-doas ./mock-setempest bool user_admin on' elevated
if TEMPEST_SU=sudo ./test-profile profile list; then exit 1; fi
grep -Fxq './mock-sudo ./mock-setempest profile list' elevated
chmod -x mock-doas
if ./test-profile labels nvidia; then exit 1; fi
grep -Fxq './mock-sudo ./mock-setempest labels nvidia' elevated
[[ $(wc -l <elevated) == 3 && ! -e writes ]]
touch malformed
if fakeroot ./test-profile bool user_admin on; then exit 1; fi
rm malformed
fakeroot ./test-profile bool user_admin on --dry-run
[[ ! -e writes ]]
fakeroot ./test-profile bool user_admin on --expect off --expect-saved off
grep -Fxq -- '-P tempest_user_admin on' writes
fakeroot ./test-profile bool tempest_user_admin off --runtime
[[ ! -e live && -e saved ]]
fakeroot ./test-profile status --saved --json | python3 -c 'import json,sys; b=json.load(sys.stdin)["booleans"][0]; assert b["active"]=="off" and b["saved"]=="on"'
if fakeroot ./test-profile bool user_admin on --expect on; then exit 1; fi
if fakeroot ./test-profile bool user_admin on --expect-saved off; then exit 1; fi
[[ $(wc -l <writes) == 2 ]]
touch stale
if fakeroot ./test-profile bool user_admin on; then exit 1; fi
rm stale
touch unreadable
reject list >error.log 2>&1
grep -q 'PolicyStoreUnavailable' error.log
rm unreadable
if ./test-profile policy sync --apply; then exit 1; fi
if fakeroot ./test-profile policy sync; then exit 1; fi
touch helper
fakeroot ./test-profile policy sync --dry-run
grep -Fxq -- --preview sync.calls
profile set "$TEST_LOGIN" user --dry-run
profile set "$TEST_LOGIN" unconfined --permanent --dry-run
profile inspect "$TEST_LOGIN" --json >state.json
expect=$(python3 -c 'import json; d=json.load(open("state.json")); assert d["mapping"] is None and d["pending"]=="none"; print(d["expect"])')
[[ ! -e state ]]
touch direct
for fail in not-ready bad-effective fail-write; do
    touch "$fail"
    reject set "$TEST_LOGIN" unconfined --permanent
    rm "$fail"
    clean
    [[ $(wc -l <db) == 1 ]]
done
rm direct
reject set root user --apply
reject set __default__ user --apply
reject set "$TEST_LOGIN" user --repair --repair
for fail in not-ready bad-label fail-arm fail-write bad-effective; do
    touch "$fail"
    reject set "$TEST_LOGIN" user --apply
    rm "$fail"
    clean
    [[ $(wc -l <db) == 1 ]]
done
touch bad-label
profile set "$TEST_LOGIN" user --repair --expect "$expect" --json >state.json
python3 -c 'import json; d=json.load(open("state.json")); assert d["mapping"]==dict(user="user_u",range="s0") and d["pending"]=="user" and d["previous"] is None'
reject confirm "$TEST_LOGIN" --expect "$expect" --json >stale.json
python3 -c 'import json; assert json.load(open("stale.json"))["failure"]=="ProfileChanged"'
rm bad-label
profile status
if fakeroot ./test-profile policy sync --apply; then exit 1; fi
[[ $(wc -l <sync.calls) == 1 ]]
reject set "$TEST_LOGIN" unconfined --apply
reject confirm other
echo 'unconfined_u:unconfined_r:unconfined_t:s0-s0:c0.c1023' >manager
reject confirm "$TEST_LOGIN" --json >stale.json
python3 -c 'import json; assert json.load(open("stale.json"))["failure"]=="WrongManagerContext"'
if ./test-profile session check --auto --json >session.json; then exit 1; fi
python3 -c 'import json; d=json.load(open("session.json")); assert d["manager"]=="WrongManagerContext" and d["bus"]=="StaleSessionUser" and d["audio"]=="InactiveUnit"'
profile rollback "$TEST_LOGIN" --dry-run
[[ $(wc -l <db) == 2 ]]
profile recover --apply
clean
[[ $(wc -l <db) == 1 ]]
echo "$TEST_LOGIN unconfined_u s0-s0:c0.c1023 *" >>db
cp db initial
profile set "$TEST_LOGIN" user
cp db trial
sed -i '2s/user_u/staff_u/' db
reject recover --apply
grep -q staff_u db
[[ -e armed ]]
cp trial db
profile rollback "$TEST_LOGIN"
cmp db initial
clean
profile set "$TEST_LOGIN" user --apply
echo 'user_u:user_r:user_systemd_t:s0' >manager
./test-profile session check --auto --json | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["profile"]=="user" and d["manager"]==d["bus"]=="ok" and d["graphics"]=="skip"'
./test-profile labels nvidia --dry-run --json | python3 -c 'import json,sys; assert json.load(sys.stdin)["checked"]==0'
profile confirm "$TEST_LOGIN" --dry-run
[[ -e armed ]]
profile confirm "$TEST_LOGIN"
clean
profile set "$TEST_LOGIN" user --apply
clean
profile set "$TEST_LOGIN" unconfined --apply
reject set "$TEST_LOGIN" user --permanent
touch logged-out
reject confirm "$TEST_LOGIN"
rm logged-out
reject confirm "$TEST_LOGIN" >confirm.log 2>&1
grep -q 'NOT confirmed' confirm.log
grep -q "profile set $TEST_LOGIN unconfined --permanent" confirm.log
profile set "$TEST_LOGIN" unconfined --permanent --dry-run
[[ -s state/pending && -e armed ]]
touch bad-effective
reject set "$TEST_LOGIN" unconfined --permanent
rm bad-effective
[[ -e armed ]]
expect=$(profile inspect "$TEST_LOGIN" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["previous"]["user"]=="user_u"; print(d["expect"])')
profile set "$TEST_LOGIN" unconfined --permanent --expect "$expect" --json | python3 -c 'import json,sys; assert json.load(sys.stdin)["pending"]=="none"'
reject set "$TEST_LOGIN" unconfined --permanent --expect "$expect"
clean
profile recover --apply
cmp db initial
touch direct
profile set "$TEST_LOGIN" user --permanent
cmp db trial
touch bad-effective
reject set "$TEST_LOGIN" unconfined --permanent
cmp db trial
rm bad-effective
profile set "$TEST_LOGIN" unconfined --permanent
profile set "$TEST_LOGIN" unconfined --permanent
clean
rm direct
profile recover --apply
cmp db initial
touch direct
profile set "$TEST_LOGIN" user --permanent
rm direct
profile set "$TEST_LOGIN" unconfined --apply
cmp db initial
profile recover --apply
cmp db trial
clean
fakeroot ./test-profile policy sync
grep -Fxq -- --apply sync.calls
echo 'Login recovery and policy sync tests passed.'
