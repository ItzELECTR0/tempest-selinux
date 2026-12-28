# TEMPEST 0.0.1

TEMPEST builds the Arch SELinux reference policy as a separate modular MCS store with
1,024 categories. If you're migrating an existing compatibility login, check
its mapping in the new store before rebooting. Leave the default mapping intact.
Applications that stay in `unconfined_t` have broad access to your
files. Enforcing protects confined services and labeled workloads but does not isolate
each IDE, browser, game or build from your other personal data.

## Upgrade an existing store

Follow the [upgrade instructions](USAGE.md#upgrade-from-selinux-policy-tempest-git).
Preserve the current policy store and local mappings. Check the SSH switch
after a reload before relying on remote access.

### Test SSH to the current desktop account

If your desktop account uses `unconfined_u` and needs SSH access, test the
login transition temporarily. Keep `ssh_sysadm_login` off. This switch applies
to **all** SSH sessions mapped to `unconfined_t` across network interfaces.
It allows sshd to enter a powerful domain. Leave it off unless you need
remote access to this profile.

```powershell
sudo setsebool tempest_ssh_unconfined on
getsebool tempest_ssh_unconfined ssh_sysadm_login
```

After checking Steam and NVIDIA labels below, test a **new** SSH connection
while enforcing. Confirm `id -Z` in the remote shell. Keep the local console
available. If successful and you accept the scope, persist the setting with
`sudo setsebool -P tempest_ssh_unconfined on`. Reverse with `off`. A temporary
setting also resets on reboot. Disable it after moving all remote logins to
confined profiles. Test confined shells separately, particularly .NET JIT needs.

### Verify mkinitcpio before updating boot entries

The TEMPEST module and `/etc/mkinitcpio.conf.d/10-tempest.conf` work together. The drop-in
labels the fresh root-owned, mode 0700 work directory and the module subtree
before copying modules. This lets depmod generate indexes without granting
`kmod_t` access to ordinary `user_tmp_t` data. It targets the standard
`/tmp/mkinitcpio.XXXXXX` layout. Custom temporary paths, alternate config files
that skip drop-ins and custom build roots are outside this test.

From the local admin console test each installed kernel **under enforcement**
after the desktop checks below. These [mkinitcpio](https://man.archlinux.org/man/mkinitcpio.8.en)
dry runs omit image outputs and disable post-hooks. Check the installed
versions with `/usr/bin/ls /usr/lib/modules`. Replace `KERNEL_VERSION` with
each installed release in turn.

```powershell
sudo mkinitcpio --nopost --no-cmdline -k KERNEL_VERSION
```

Each run should mention `10-tempest.conf`, pass module dependency generation
and exit successfully. If a repair or kernel update is needed, rebuild the
images using your bootloader's normal procedure only after the dry runs pass.
Check each image and the final exit status. Signing alone cannot establish
that the images were built. If a build fails, **do not reboot**. Recover from
the local console using a known working permissive build procedure and verify
the results first.

### Wine and Proton

Follow the [automatic labeling guide](USAGE.md#automatic-runtime-labels).
Keep `tempest_wine_loaders` on for bundled Wine. The previous Steam fallback
is independent. Keep `user_execmod_tmpfs` and global `allow_execmod` off.

With a recovery console available, test under enforcement. While a Windows
program is running, check for `:wine_t:` on its processes and wineserver.

```powershell
/usr/bin/ps -eZ | Select-String 'wine_t|wineserver|\.exe'
```

**Security scope.** This is a broad compatibility profile. The existing `wine_t`
is unconfined in this build. It permits modified executable mappings across file
types, executable stacks and heaps. Code in a user-writable runner can enter it,
and child processes may inherit it. Treat Windows programs as having access to
your personal data. This switch also allows the `unconfined_t` to `wine_t`
transition for system and bundled Wine under `no_new_privs` and on `nosuid`
mounts. It does not enable that transition from `user_t`.

To test without the new behavior, quit Wine and use
`sudo setsebool tempest_wine_loaders off`. Restart the runner. Restore with
`sudo setsebool tempest_wine_loaders on`. Ordinary system Wine transitions
remain in place. Use `-P` only for a choice you intend to persist.

### Zram

Check NVIDIA labels and test Steam under enforcement with an independent recovery
console. For zram, a permissive boot alone cannot prove early startup works under
enforcement. After a successful enforcing boot, verify the swap signature and
activation using the service log and `swapon --show`.

```powershell
sudo journalctl -b -u systemd-zram-setup@zram0.service --no-pager
sudo journalctl -k -b -g 'avc: *denied|invalid_context|would be invalid' --no-pager
```

The zram fix applies to the shared `systemd_generator_t` domain. It lets the helper
read filesystem sysctls and set its own resource limits before running mkswap.
No new raw disk access is granted. Keep the existing swap partition active.
The configured zram device and the kernel's zswap feature are independent.

## Check Podman from PowerShell

TEMPEST supports opt-in rootless Podman transitions for `user_t` and
`user_systemd_t`. Start with [the confined login guide](USER-T.md). Both switches
default off. Existing login mappings remain intact. The SELinux store name stays
lowercase `tempest`.

A working desktop with
`unconfined_u` needs no login mapping change for this upgrade.

Replace `CONTAINER` with a name from `podman ps`. Use absolute paths to avoid
PowerShell aliases. The remaining examples marked Bash require Bash.

```powershell
getenforce
setempest session check
/usr/bin/ls -Z /usr/bin/Hyprland /usr/bin/podman /usr/bin/conmon /usr/bin/runc
matchpathcon -V /usr/bin/Hyprland /usr/bin/podman /usr/bin/conmon /usr/bin/runc
getsebool tempest_container_stdio tempest_container_stdio_getattr tempest_user_podman
podman ps --format '{{.Names}} {{.Status}}'
podman inspect --format '{{.Name}} {{.ProcessLabel}}' CONTAINER
sudo journalctl -k -b --since '5 minutes ago' -g 'avc: *denied|invalid_context|would be invalid' --no-pager
```

With auditd inactive and no audit log, use the kernel journal above. `ausearch` needs
audit records in an accessible file or suitable input stream. Use the timestamps,
process labels and health check history together. Category pairs can change when a
container is recreated. A record with `permissive=1` describes an operation allowed
through by permissive mode. A record with `permissive=0` means enforcement denied that
operation. The application may have a working fallback.

### NVIDIA transcoding in containers

For Jellyfin with NVENC, first expose the selected GPU through Podman
(for example, `--device nvidia.com/gpu=0` with NVIDIA CDI). Keep SELinux
labeling enabled. Check the process type and the host device labels.

```powershell
podman inspect --format '{{.ProcessLabel}}' jellyfin
matchpathcon -V /dev/nvidiactl /dev/nvidia0 /dev/nvidia-uvm
getsebool tempest_container_gpu container_use_dri
```

`tempest_container_gpu` defaults off. Enabling it lets **all** processes in
`container_t` read, write, issue ioctls and map reachable character devices
labeled `xserver_misc_device_t`. This includes NVIDIA nodes and other devices
such as `/dev/kfd`. Expose only the devices each workload needs. The switch
preserves MCS checks and leaves device creation and relabeling unchanged.
For DRM render nodes labeled `dri_device_t`, review the separate upstream
`container_use_dri` switch.

With the updated policy and utilities installed, try a runtime change and
encode one synthetic frame with the official Jellyfin image.

```powershell
setempest bool container_gpu on --runtime
podman exec jellyfin /usr/lib/jellyfin-ffmpeg/ffmpeg -v error -init_hw_device cuda=cu:0 -f lavfi -i color=size=320x240 -frames:v 1 -c:v hevc_nvenc -f null -
```

Check for exit status zero. Under enforcement, play a video that requires
transcoding and verify that Jellyfin uses NVENC. Check for new FFmpeg denials
if playback fails. To save the setting, run `setempest bool container_gpu on`.
Use `setempest bool container_gpu off --runtime` to undo a trial or
`setempest bool container_gpu off` to disable a saved setting.

### Optional metadata access for the compatibility profile

Container health checks can trigger repeated `container_t` to
`unconfined_t:fifo_file getattr` denials even when the containers stay healthy.
Leaving the switch off keeps the denial visible. To try permitting the metadata
query while using the unconfined login, run the following after loading TEMPEST.

```powershell
sudo setsebool tempest_container_stdio_getattr on
```

Wait for several health checks and inspect a fresh journal window. To undo the change,
run `sudo setsebool tempest_container_stdio_getattr off`. Use `-P` only after deciding
to keep the change. The grant also requires `tempest_container_stdio`. It applies to
**all** `container_t` processes and reachable `unconfined_t` FIFOs, including named
pipes. MCS does not constrain `getattr` here. The switch leaves open, read, write,
append, locking and category checks for data unchanged. The confined Podman monitor
has its own type and needs neither compatibility switch.

## Recover a mixed desktop session

If applications are failing under enforcement, use a root console to run `setenforce 0`.
Save your work. Confirm the login mapping and system bus boolean below. Keep
`SELINUX=permissive` in `/etc/selinux/config` during testing, or include `enforcing=0` on
the next boot. Upgrading preserves an existing `SELINUX=enforcing` setting.

Install the packages with `sudo pacman -U` and **reboot permissively**. With lingering
enabled, the systemd user manager, D-Bus and PipeWire can survive logout
with their old `user_u` contexts. A full-range client can then hit
`security_sid_mls_copy` errors on those sockets. Restarting a single app or relabeling
the socket cannot replace that manager. Leave all MCS constraints and the default login intact.

In a fresh terminal run `setempest session check` as your regular user. It checks the
compatibility login, user manager, session bus and new boolean settings. If it fails,
resolve the mismatch before another enforcement trial. For the staged move to
`user_u:user_r:user_t:s0`, see [the confined login guide](USER-T.md).

Two compatibility switches default on for **every process in unconfined_t**. They also affect
background processes in that domain. Neither switch grants access to `user_t`.

- `tempest_unconfined_execmem` permits executable memory for JIT runtimes. The previous
  policy denied this to Discord, Feishin, Steam and Codex. Keep the broader
  `allow_execmem` and `allow_execstack` switches off.
- `tempest_unconfined_io_uring` permits io_uring creation. Test disabling it first
  if your applications can fall back to other I/O. It grants no SQ polling or
  credential override permissions.

## Build and back up

Build from the project root with `make`. Save the original configuration and
take a fresh backup from an administrator console. The following examples use Bash.

```bash
sudo semanage login -l
sudo semanage fcontext -l -C
sudo semanage boolean -l -C
sudo semodule -lfull
sudo tar --xattrs --selinux -C / -cpf /root/selinux-before-tempest.tar etc/selinux var/lib/selinux
```

Keep a copy of the old package and store backup somewhere accessible from recovery.
Choose a fresh backup filename each time. The previous package's removal script deletes
`/etc/selinux/refpolicy-arch` and can remove the config symlink. Do this migration in
permissive mode with a local root console available. Plan to restart containers and VMs.

## Install and migrate before rebooting

Follow the [package installation steps](USAGE.md#upgrade-from-selinux-policy-tempest-git).
Pacman will replace the conflicting policy package. Check for scriptlet errors. TEMPEST
installs modules at priority 100. A switch from another active policy is offline. It creates a
regular permissive config only if no config exists. Check for a dangling link or a
stale selection. Keep any unrelated local options. The intended settings are
`SELINUX=permissive` and `SELINUXTYPE=tempest`. A template is in
`/etc/selinux/config.tempest`.

```bash
cat /etc/selinux/config
sudo semodule -s tempest -lfull | grep -E ' (container|podman|virt|unconfined) '
sudo semanage login -S tempest -l
```

A fresh store defaults to `user_u` at s0. Only use the following example if
the account previously had an explicit `unconfined_u` mapping with the full
category range and the new store has no explicit entry. Replace `LOGIN` with
the account name. Do not change the default login or undo a mapping you
have already tightened.

```bash
sudo semanage login -S tempest -N -a -s unconfined_u -r s0-s0:c0.c1023 LOGIN
sudo semanage login -S tempest -l
```

Check which system bus you use. If you use dbus-broker and previously had
`dbus_broker_system_bus` enabled, preserve that setting in the new store
before rebooting. A fresh Arch policy defaults it off.

```bash
readlink -f /usr/lib/systemd/system/dbus.service
sudo semanage boolean -S tempest -N -m --on dbus_broker_system_bus
sudo semanage boolean -S tempest -l | grep dbus_broker_system_bus
```

Review other local modules, booleans and file contexts individually. Check whether
the policy already covers any SDDM or Syncthing path overrides before carrying
them over. Do not import the old store wholesale. If the config is a stale symlink
to the old package, verify its target before replacing it with a regular copy of the
TEMPEST template. Check the config, store and mapping before rebooting. Same-store upgrades reload automatically.

## Verify the first permissive boot

```bash
sestatus
id -Z
setempest session check
getsebool dbus_broker_system_bus tempest_container_stdio tempest_xdm_execmem xserver_gnome_xdm
sudo restorecon -nRv /usr /etc/selinux /var/lib/selinux
restorecon -nRv "$HOME/.local/state/syncthing"
```

Confirm that the loaded policy is tempest, the mode is permissive and the login has the
expected range for its profile. Review the preview and repeat with `-Rv` only for paths that should
use their default labels. Check separate ZFS datasets too. Avoid recursive forced
relabeling of home directories, VM images, container storage and bind mounts. Those can
carry private category labels. In particular check the following paths after updates.

```bash
matchpathcon -V /usr/bin/{podman,conmon,runc} /usr/lib/podman/quadlet \
    /usr/share/sddm/scripts/{Xsession,wayland-session} /usr/lib/libnghttp2.so.14* \
    /usr/lib/udev/rules.d/60-tpm-udev.rules /usr/lib/libvirt/libvirt_leaseshelper
```

Restart the affected services and recreate running processes after correcting labels.
Fresh conmon processes launched by the unconfined desktop should run at s0 so their
pipes can carry container standard I/O. Check this especially for launches with
no-new-privileges or on nosuid mounts, which can suppress the transition. Old open pipes
keep their original labels.
Verify actual process and mount labels using an existing non-privileged container.

```bash
podman ps
podman inspect --format '{{.ProcessLabel}} {{.MountLabel}}' CONTAINER
ps -eZ | grep -E 'conmon|container_t|svirt_t|syncthing|xdm_t'
sudo journalctl -b -k -g 'avc: *denied|invalid_context|would be invalid' --no-pager
if sudo test -f /var/log/audit/audit.log; then
    sudo ausearch -m AVC,USER_AVC,SELINUX_ERR,USER_SELINUX_ERR -ts boot -i
fi
```

## Enforce in stages

1. While permissive, test fresh SDDM login and unlock, sudo, networking, sound, suspend,
   package updates and builds, Rust, Zig, Svelte, Unity, browser downloads, Steam/Proton,
   Syncthing and VM boot, networking and shutdown. Test rootless Podman start, logs,
   stdin, exec, health checks, bind mounts and Quadlet. Check for new denials after each.
2. Investigate labels and actual process domains first. Use `ls -Z`, `matchpathcon -V`
   and `ps -eZ`. The first sample still had logind raw disk access, kmod home lookups,
   coredump file reads, Xauthority temp files and unlabeled objects. No blanket grants
   were added for these. Review new AVCs before allowing anything or trying enforcement.
3. Keep a working root console open and the boot config permissive. For a short trial
   run `setenforce 1` there and repeat tests. Use `setenforce 0` to recover. If recovery
   is blocked, reboot with `enforcing=0`. Verify the loaded mode with `getenforce`.
   Persist `SELINUX=enforcing` only after successful trials, including a fresh login.
4. Test turning off one compatibility boolean at a time with `sudo setsebool NAME off`.
   Use `on` to revert and `-P` to persist a tested change. `tempest_xdm_execmem` permits
   executable memory across the display manager domain for the SDDM helper. The upstream
   `xserver_gnome_xdm` also grants it. `tempest_container_stdio` permits read, write and
   ioctl on inherited `unconfined_t` pipes subject to MCS. It cannot identify the creator
   by program name. It grants no open permission. The conmon range transition is static.
5. Follow [the confined login guide](USER-T.md) for a separate test login. Add one
   application at a time. Review denials before changing your primary
   mapping. Keep local changes in small patches and update source checksums.

For rollback, boot permissive, reinstall the saved Arch MCS package, restore the original
config and reviewed local settings from backup, verify the refpolicy-arch store and
login mapping, then reboot. TEMPEST removal leaves its local store intact.

See the manuals for [semodule](https://man7.org/linux/man-pages/man8/semodule.8.html),
[login mappings](https://man7.org/linux/man-pages/man8/semanage-login.8.html),
[restorecon](https://man7.org/linux/man-pages/man8/restorecon.8.html) and
[setenforce](https://man7.org/linux/man-pages/man8/setenforce.8.html).
