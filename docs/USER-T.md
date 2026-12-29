# A staged move to user_t

The first target is a working Hyprland session with a confined login. A process in
`user_t` can still access many of your personal files. Later, separate domains for
browsers, builds, games and credentials can limit what a compromised application reaches.

## Know which identity changes

| Login profile | SELinux user | Role         | Typical shell | User manager   | MCS range      |
| ------------- | ------------ | ------------ | ------------- | -------------- | -------------- |
| Compatibility | unconfined_u | unconfined_r | unconfined_t  | unconfined_t   | s0-s0:c0.c1023 |
| Confined      | user_u       | user_r       | user_t        | user_systemd_t | s0             |

TEMPEST uses `semanage login` to map a Linux login to an SELinux **user**. PAM selects the role
and domain on a fresh login. The compiled TEMPEST policy limits `user_u` to `user_r` at
`s0`. Do not copy the full category range to that identity. Leave `__default__` alone.

## Guarded profile changes

Run the rebuilt CLI and policy together. Check `setempest --help` for the confirmation
command and look for `tempest_user_tmpfs_execute` in `setempest status`. Older builds
can write the mapping immediately without arming recovery.

If the boolean is missing or `profile list` cannot read the store, follow
[policy upgrade recovery](USAGE.md#recover-a-failed-policy-upgrade) before
starting a trial. Profile `--repair` handles session labels. It cannot supply
missing policy rules or fix a failed module transaction.

Use a separate local administrator who can log in and manage SELinux even if the
target user's shell, desktop, network and sudo all fail. Keep boot recovery media.
The timer needs a running system manager, the installed utilities, writable stores
and a functioning policy. Leave the machine running if you need recovery. Rebooting
repeatedly restarts the countdown.

1. Preview with `setempest profile set LOGIN user --dry-run`. Substitute a real regular
   login and choose `user`, `podman` or `unconfined`. The checks cover login and
   user manager contexts, the resolved shell, home directory, installed SDDM
   scripts, Hyprland, NVIDIA labels and selected runtime requirements. Check
   the actual applications too. A policy query cannot exercise PAM or a desktop.
2. Resolve blockers and repeat the preview. For reviewed type mismatches on
   supported system files or NVIDIA nodes, `--repair` can repair them
   and continue the switch in the same command. Repairs persist even if a later
   check fails or the mapping rolls back. The CLI leaves home contents, custom
   shell labels, enforcement and policy-wide switches alone.
3. Remove `--dry-run` to start a trial. TEMPEST saves the previous mapping, enables
   its temporary systemd timer and checks it is waiting before writing. It verifies
   the explicit and effective login mapping. Only one trial can be pending.
   An unchanged mapping starts no timer.
4. Sign in with a fresh user manager. Check a TTY, SDDM, a terminal, the user
   bus, audio and the [matching session check](USAGE.md#login-profiles).
   Lingering keeps old services alive across logout. Save your work and restart
   the machine if needed. TEMPEST never terminates those services for you.
5. From the separate administrator console, inspect `sudo setempest profile status`.
   If the new session works, use `sudo setempest profile confirm LOGIN` while it is
   open. Confirmation checks the mapping, session presence and manager context.
   It relies on you to verify the shell and desktop.

**A failed context check leaves the trial pending.** Check the timer with
`setempest profile status`. A manager still using the previous identity cannot
confirm the trial. Retry after a fresh login and manager, or use the
[permanent switch](USAGE.md#switch-permanently) to keep a known working
mapping without a session check. This gives up timed recovery. To undo a
permanent change, [restore the original mapping](#restore-the-original-login-mapping).

**If login fails**, use `setempest profile rollback LOGIN` for immediate recovery.
Append `--dry-run` to preview instead. Otherwise wait 15 minutes from timer
activation, including after a reboot. The previous explicit user and range
are restored, or the new override is removed to restore inheritance. Check
`sudo setempest profile list`. A fresh login and manager are still necessary.
A changed UID or an unrelated mapping edit stops automatic restoration. Check
`sudo journalctl -u tempest-profile-rollback.service -b` and
[manual recovery](#restore-the-original-login-mapping) if needed.
Avoid removing or upgrading the utilities during a trial.

If a TTY still shows `user_t` after recovery, type `exit` on a spare TTY and
sign in there again. Run `id -Z`. Existing shells keep their original context.
A confined `systemctl list-timers` can hide units you lack permission to inspect.
Use the separate administrator session to check the pending record.

### Hyprland and logind

`tempest_user_wayland` defaults to on. It lets processes in `user_t` read
logind seat and session records and use DRM devices allowed by the system's
device permissions. This includes other applications in the same domain.
Disabling it leaves any independent `xserver_allow_dri` grant in effect.

With Hyprland installed, the profile preview checks the session access used by
libseat and, when `/dev/dri` exists, the expected DRM permissions. Test SDDM
and a TTY separately. If startup aborts, keep the newest crash report from
`~/.cache/hyprland/`. Its Aquamarine log continues after stdout logging stops.

### Administration from user_t

`tempest_user_admin` defaults to **off**. With it off, sudo and doas can
change Linux UIDs while ordinary commands return to `user_t`. UID 0 in that
domain still cannot manage the SELinux store or change enforcement.

**This switch affects every session using the user role's sudo domain**,
including the Podman profile. Review sudoers and doas.conf before opting in.
The transition applies to matching executables launched from `user_sudo_t`,
including helpers and commands run as other UIDs. It cannot distinguish UID 0,
an account name or a particular command line. Review non-root run-as rules,
password caching and permission to launch shells, editors or interpreters.
Treat access to the administrative domain as powerful enough to change
system services, policy and enforcement. Keep a separate administrator login.

Install both packages first. From the independent administrator account, check
each installed tool with `matchpathcon -V /usr/bin/sudo` or
`matchpathcon -V /usr/bin/doas`. Both should have `sudo_exec_t`. Check the
[upgrade procedure](USAGE.md#recover-a-failed-policy-upgrade) on a mismatch.
For an initial test with an already confined disposable login, enable the
switch temporarily from the administrator console.

```powershell
sudo setsebool tempest_user_admin on
getsebool tempest_user_admin tempest_user_wayland
```

In a fresh confined session, test only commands the account is allowed to run.
If you also use `doas`, repeat the checks with `doas` in place of `sudo`.

```powershell
id -Z
sudo id -Z
sudo setempest profile list
sudo setempest profile status
id -Z
```

Both plain `id -Z` checks should show `user_t`. The elevated `id -Z` should
show `tempest_admin_t`. Ordinary system binaries, shells and journalctl use this
domain. SELinux management and relabeling tools use their own domains.
Other specially labeled commands need separate testing. The profile preview
checks installed tool labels when enabled. It cannot verify authentication
or the commands your local rules permit.

A reboot or policy reload can discard a temporary setting. If you accept this
scope for a reboot trial, persist it **before** switching accounts.

```powershell
sudo setsebool -P tempest_user_admin on
getsebool tempest_user_admin
```

To disable it, use `sudo setsebool -P tempest_user_admin off` from the
independent administrator login and close existing elevated shells. Changing
the switch controls new transitions. A trial rollback leaves the switch alone.

### PowerShell login

CoreCLR uses a memory-backed file for generated code. The policy switch
`tempest_user_tmpfs_execute` allows `user_t` to map `user_tmpfs_t` files as
executable. This applies to every process in that domain, including the Podman
profile. It grants no general `execmem`, `execmod` or direct execution of these
files as programs. Check the loaded setting before testing a PowerShell account.

## What needs relabeling

**Changing the login mapping within TEMPEST does not require a filesystem relabel.**
The mapping takes effect for new sessions. It does not rewrite files or change the
identity of running processes. TEMPEST builds with `UBAC=n`. An ordinary home file
can keep `unconfined_u:object_r:user_home_t:s0` after you start using `user_t`.
Check its type and MCS level before drawing conclusions from the first field.
Use the [policy upgrade instructions](SETUP.md) separately for changed file contexts.

After a mapping change, boot permissively and check from the independent administrator
account before starting the user's workloads. Confirm that `sestatus` shows `tempest`.
Use absolute paths so the checks cannot accidentally target the administrator's home.
Replace `/home/LOGIN` with the target account's actual home directory throughout.
These PowerShell commands preview the directory entries and key executables only.

```powershell
sestatus
sudo semanage login -S tempest -l
sudo restorecon -nvi /home /home/LOGIN /home/LOGIN/.config /home/LOGIN/.cache /home/LOGIN/.local /home/LOGIN/.local/share /home/LOGIN/.ssh /home/LOGIN/.config/systemd/user
sudo restorecon -nv /usr/lib/powershell/pwsh /usr/bin/Hyprland /usr/bin/podman /usr/bin/conmon /usr/bin/runc
```

Inspect unexpected paths with `/usr/bin/ls -ldZ` and `matchpathcon`. For example,
if the home directory itself has the wrong type and the preview proposes
`user_home_dir_t`, repair **just that directory** and verify it.

```powershell
sudo restorecon -v /home/LOGIN
sudo restorecon -nv /home/LOGIN
```

For already labeled files, ordinary [restorecon](https://man7.org/linux/man-pages/man8/restorecon.8.html)
normally repairs the type. Leave `-U` and `-F` out of this migration. In particular,
`-F` can reset categories. A quiet preview means no ordinary correction was proposed.
It does not prove a workload's private MCS pair is right. Keep Podman storage, private
bind mounts, sVirt images and other mounted data out of recursive relabels.
Check the [NVIDIA devices](#check-nvidia-devices-before-enforcing) separately on each boot.

### Check symlinked configuration directories

If you use symlinks, check the real paths. Relabeling a link alone leaves the
target untouched. A generic home type on a Hyprland config file is not by itself
evidence of a problem. In these examples, replace `REAL_CONFIG_DIR` with the
absolute path that `realpath` reports for the containers directory.

```powershell
sudo realpath -e /home/LOGIN/.config/hypr /home/LOGIN/.config/containers
sudo /usr/bin/ls -ldZ REAL_CONFIG_DIR REAL_CONFIG_DIR/containers.conf
sudo semanage fcontext -S tempest -l -C
```

For the Podman profile, the engine can read `container_conf_home_t` but lacks general
read access to `user_home_t` files. Set a persistent
[path equivalence](https://man7.org/linux/man-pages/man8/semanage-fcontext.8.html)
only if the containers directory is a symlink, its target contains only
container configuration and no equivalent or conflicting local rule exists.
This makes the physical directory use the normal config rules, including the
more specific Quadlet label. Do this once with the workloads stopped.

```powershell
sudo semanage fcontext -S tempest -a -e /home/LOGIN/.config/containers REAL_CONFIG_DIR
sudo restorecon -nRvx REAL_CONFIG_DIR
```

Review the entire preview. Expect `container_conf_home_t` for `containers.conf` and
`systemd_conf_home_t` under `systemd` if present. Stop if the tree includes mounted
data, volume content or unexpected changes. Then apply and repeat the preview.

```powershell
sudo restorecon -Rvx REAL_CONFIG_DIR
sudo restorecon -nRvx REAL_CONFIG_DIR
```

To undo only this newly added equivalence, remove it with
`sudo semanage fcontext -S tempest -d -e /home/LOGIN/.config/containers REAL_CONFIG_DIR`.
Preview and apply the same scoped restorecon steps again. A login rollback alone
does not remove local file context rules.

## Try a separate login first

Leave your main account on its working profile. Verify that a separate local
administrator can log in, change enforcement and run semanage. Keep that console
open. Do not rely on sudo or doas from the test session for recovery. See
[confined administration](#administration-from-user_t) for the separate opt-in.

Use the same installed shell as the real login. This example tests PowerShell.
Run the following from the administrator's Bash shell on a permissive TEMPEST boot.
Check that the test name is unused with `getent passwd tempest-test` first. Use a new
name if there is a match. Keep the test home free of real tokens, SSH keys and browser
profiles. No wheel, input or disk group is needed to start.

```bash
sudo useradd -m -s /usr/bin/pwsh tempest-test
sudo passwd tempest-test
sudo restorecon -Rv /home/tempest-test
sudo setempest profile set tempest-test user --dry-run
sudo setempest profile set tempest-test user
```

Test a console login and a fresh SDDM login with minimal Hyprland configuration.
A shell launched via su inside the old session can inherit the old bus.
Run these commands in Bash in the new session. Once satisfied, follow the
[confirmation step](#guarded-profile-changes) before the timer expires.

```bash
id -Z
setempest session check --confined
ps -u "$USER" -o label,pid,comm
loginctl show-user "$USER" -p Linger
busctl --user list
systemctl --user --failed
```

Expect `user_u:user_r:user_t:s0` in the shell. D-Bus, the compositor, audio and other
services may have dedicated domains. Check their SELinux user and range. If a manager
started before you changed its mapping, save work and reboot permissively. Lingering
keeps it alive after logout. No need to disable lingering or delete sockets.

## Check NVIDIA devices before enforcing

During the first trial Hyprland aborted while allocating a framebuffer. The kernel
also recorded denials for Hyprland and Xwayland on `/dev/nvidiactl` labeled `device_t`.
This does not prove what caused the crash. The policy expects `xserver_misc_device_t`
on these character devices and gives both `user_t` and `user_wm_t` access to that type.
The driver's userspace helper can recreate nodes after a reboot or module reload.

The policy now labels named devices when created and uses tmpfiles for existing
nodes at boot. Run `setempest labels nvidia --dry-run` to verify. If there are mismatches,
run `sudo setempest labels nvidia` from the administrator console.

In Bash, inspect the existing device nodes and preview their labels. Adjust the device
numbers for your hardware. If the preview shows only the intended GPU corrections,
run the final two commands from the administrator account.

```bash
gpu=(/dev/nvidiactl /dev/nvidia0 /dev/nvidia-modeset /dev/nvidia-uvm /dev/nvidia-uvm-tools)
ls -lZ "${gpu[@]}"
sudo restorecon -nv "${gpu[@]}"
```

```bash
sudo restorecon -v "${gpu[@]}"
matchpathcon -V "${gpu[@]}"
```

Recheck after reboot. Avoid granting the desktop access to generic `device_t`. The
session check reports these mismatches and fails in confined mode until they are fixed.

## Add one workload at a time

Start with the compositor, a terminal, D-Bus, PipeWire, clipboard, lock and unlock.
Next test autostart entries individually, then browser, editors, compilers, package
builds, Unity, Steam/Proton, VMs and finally containers. Check each program's actual
domain. Repeat important tests during short enforcing trials from the separate
administrator console. `setenforce 1` affects the whole system. Keep a working
`setenforce 0` recovery path and a permissive next boot.

From the administrator console after each test, review recent denials and check labels.

```bash
sudo journalctl -k -b --since '5 minutes ago' -g 'avc: *denied|invalid_context|would be invalid'
if sudo test -f /var/log/audit/audit.log; then
    sudo ausearch -m AVC,USER_AVC,SELINUX_ERR,USER_SELINUX_ERR -ts recent -i
fi
ls -Z /usr/bin/Hyprland /usr/bin/podman /usr/bin/conmon
matchpathcon -V /usr/bin/Hyprland /usr/bin/podman /usr/bin/conmon
```

Record the action, source and target contexts, object class and permission. Resolve
incorrect labels first. Check if a missing domain transition is leaving a helper
running as the user manager. Avoid feeding an entire boot into audit2allow.

- **JIT and games.** TEMPEST's desktop, Steam and Wine switches apply to `unconfined_t`.
  The Wine module adds no `user_t` transition to the broad `wine_t` domain. Relabeling
  your runners alone will not enable this profile for a confined session.
  For proven executable-memory needs, prefer a dedicated application domain
  and a trusted entry point. Keep executable stacks and broad home execution separate.
- **Devices and development.** The previous confined session had input-device writes
  from an OpenLogi helper and user-namespace capability denials from network helpers and browser
  processes. Investigate each helper separately. Avoid granting raw input writes,
  tracing or administrative capabilities to all of `user_t`.
- **Rootless Podman.** Follow the separate test below. Keep the original account's
  Quadlets stopped while migrating. Recreate containers from their definitions with
  the new identity after backing up data. Existing container labels may retain the
  previous SELinux identity. Never strip private labels from existing volumes.
- **VMs and administration.** Verify libvirt connections, storage, network helpers and
  sVirt labels with a disposable VM. Keep privileged administration on a separate
  tested login. Verify that a denied operation from the daily account stays denied.

## Test rootless Podman in user_t

TEMPEST provides a third profile. `tempest_podman_u` has only `user_r` and
starts the same confined shell and manager as `user_u`. Its clearance includes all
1,024 categories so Podman can assign private pairs. This clearance applies to
the entire mapped login. Keep `user_u` at `s0` for accounts that do not need it.

The `tempest_user_podman` boolean defaults off. It controls transitions and session
access **system-wide for all user_t and user_systemd_t processes**. It cannot
distinguish Linux accounts or an interactive shell from another program in that
domain. Review other users before enabling it. Role membership in `podman_user_t`,
`podman_user_conmon_t`, `container_t` and `container_init_t` is static. The policy
does not add privileged container types, the rootful engine or an administrative
role to this profile. The rootless engine itself has substantial existing privileges.

### Map the disposable account

First complete the separate account test above and log it out. Use the independent
administrator console. Replace `tempest-test` only if you chose a different name.
Check non-overlapping subordinate UID and GID allocations in `/etc/subuid` and
`/etc/subgid`. Enable the separate switch only after reviewing its system-wide
effect. A temporary setting resets on reboot. For this test use a fully logged-out
disposable account without lingering.

```powershell
sudo semanage user -S tempest -l
sudo setsebool tempest_user_podman on
sudo setempest profile set tempest-test podman --dry-run
sudo setempest profile set tempest-test podman
```

Use `setempest session check --podman` in the new session and
[confirm or roll back](#guarded-profile-changes) from the administrator console.

In a fresh test login, create the standard directories before starting the engine.
Use Bash for the next block. In a new account with no existing config, create
`~/.config/containers/containers.conf` with the TOML below. For an existing file,
merge the setting into its present section.

```bash
id -Z
mkdir -p ~/.config/containers ~/.local/share/containers ~/.cache/containers
setempest session check --podman
```

```toml
[containers]
label_users = true
```

[Podman's label_users option](https://man.archlinux.org/man/containers.conf.5.en)
keeps the calling SELinux user and role for new container processes. Without it, the
default `system_u:system_r` transition failed in the test guest. For the empty test
directories, have the administrator check and correct the initial labels.

```powershell
sudo restorecon -Rv /home/tempest-test/.config/containers /home/tempest-test/.local/share/containers /home/tempest-test/.cache/containers
```

Do this before adding images or private volumes. Keep existing container stores
and their MCS labels intact.

### Verify the workload

Run the following as the test user. For the container example use a trusted local
BusyBox image with the indicated tag, or substitute one you have reviewed. The
example will not pull an image. Use an unused container name.

```powershell
podman info --format '{{.Host.Security.Rootless}} {{.Host.Security.SELinuxEnabled}}'
podman ps
systemd-run --user --wait --pipe --collect /usr/bin/podman ps
podman run --pull=never --network=none --name tempest-probe -d localhost/busybox:latest sleep 300
podman inspect --format '{{.ProcessLabel}} {{.MountLabel}}' tempest-probe
podman exec tempest-probe cat /proc/self/attr/current
/usr/bin/ps -C conmon -o label,pid,comm
podman logs tempest-probe
podman stop -t 5 tempest-probe
podman rm tempest-probe
```

Both security flags should be true. Expect `tempest_podman_u:user_r:user_t:s0-s0:c0.c1023`
in a terminal, `podman_user_t` for the engine, `podman_user_conmon_t:s0` for the monitor
and `tempest_podman_u:user_r:container_t:s0:cX,cY` for the workload. Its mount label
should carry the same pair. Test a second independent container and verify the pairs
differ. Stop if labels are empty or the test workload runs in a host domain.

Repeat under enforcement. Test the actual network backend, pulls, volumes, health
checks, user bus and Quadlet start, stop and restart before migrating services.
Check the labels on individual Quadlet files with `matchpathcon -V`. Files in
`~/.config/containers/systemd` should have type `systemd_conf_home_t`. The user manager
can traverse the parent directories without reading other container configuration
files. The isolated test covered Quadlet generation, local image import, overlay
storage, runc, logs, exec, manual health checks and removal with networking disabled.
Direct `--rootfs` from the home
directory still encountered a mount denial. Do not grant general home mount access
or disable SELinux labeling to work around it.

If the tests pass and you accept the system-wide effect, persist the switch from
the administrator account with `sudo setsebool -P tempest_user_podman on`. Verify
again after reboot. To undo a trial, stop test workloads first, disable the switch
with `sudo setsebool tempest_user_podman off` (add `-P` if persisted), then
[roll back the pending trial](#guarded-profile-changes). If already confirmed,
start a new guarded switch to `user`. Disabling a transition leaves existing
processes in their domains.

## Move your main account only after testing

Verify your required workloads on the disposable account under enforcement.
Save the original mapping and [back up the stores](SETUP.md). Stop workloads
cleanly and log out of the main account. From the independent administrator
account, use the [guarded procedure](#guarded-profile-changes). Replace
`LOGIN` with the main account name.

```powershell
sudo setempest profile set LOGIN user --dry-run
sudo setempest profile set LOGIN user
sudo setempest profile status
```

For Podman, substitute `podman` in both commands after the persistent switch
has been tested. Use `unconfined` for a guarded return to the compatibility
profile. Complete the [label checks](#what-needs-relabeling) and verify the
new login before confirming with `sudo setempest profile confirm LOGIN`.
Keep the recovery account until an enforcing cold boot and the entire workload
checklist succeed.

## Restore the original login mapping

For a pending trial, first try `sudo setempest profile rollback LOGIN`.
If the guard is unavailable, use an independent recovery console and check
`sudo semanage login -S tempest -l` against your saved mapping. Restore the
recorded SELinux user and range for an explicit mapping. If the account
previously inherited its mapping, remove only the override added for the
trial. Verify the table again before rebooting.

Restore the previous `tempest_user_podman` setting if no other account needs it.
Reboot permissively and run `setempest session check` in a fresh session as the target user.
For the disposable account, `sudo semanage login -S tempest -d tempest-test` removes
only its explicit mapping. Lock the test account when done and review its files before
removing it.

See [semanage-login](https://man7.org/linux/man-pages/man8/semanage-login.8.html) and
[loginctl](https://man.archlinux.org/man/loginctl.1.en).
