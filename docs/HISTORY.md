# TEMPEST validation

## 0.0.2 with patches 0001 through 0012

The tested archive is
`build/0012/selinux-policy-tempest-git-0.0.2-20261020-any.pkg.tar.zst`.
The package version is unchanged. The archive SHA-256 digest is
`8588bb5a49fdcd89fd313f117e625da9e680853773ec67d3cae322cd17ed8956`.
The linked policy SHA-256 digest is
`fd88d83853b8ef77bb2e60dcd2d97eef9bc6d76e3a802768b2f010d049c3ce21`.

### Workstation observations before and after the Wine patch

SSH and Limine image generation worked under enforcement on 0011.
The kernel journal showed enforcing `execmod` denials for Among Us and
UnityCrashHandl on GameAssembly.dll. The same denial appeared in permissive
mode. Hades recorded permissive denials on bink2w64.dll and a deleted
`memfd:wine-image`. The kernel suppressed
records around the failed enforcing Hades launch. Its exact cause remains
unconfirmed. The requesting domain was `unconfined_t`. Targets were
`user_home_t` and `user_tmpfs_t`. No game names, store IDs or game DLL paths
occur in patch 0012.

`ls -Z` and `sesearch` showed that system Wine already had an entry point
into `wine_t`, while bundled Wineland loaders had ordinary home content types.
Using the new contexts with `matchpathcon -m file -n -f` selected
`tempest_wine_loader_t` for all 90 eligible files in ten installed Proton builds.

The later local rebuild had the same PKGBUILD and packaged module content.
After enforcement resumed, Steam tracked both launches. Both launchers
exited with status zero. The retained journal had no repeat of the game
`execmod` denials. It did show seven `bluetooth_t` to `wine_t` D-Bus message denials.
Launcher logs cannot confirm successful gameplay or Bluetooth functionality.
No additional D-Bus permission was added.

A later unprivileged `tempest-wine-labels` preview found ten pending
labels in Proton-GE Latest. Wineland already had the new loader type. This
follow-up used read-only host checks. Steam was running, so no relabel was applied.

### Enforcing guest tests

Networkless QEMU/KVM guests used the workstation kernel, private copies of the
runners, fresh prefixes, a `nosuid` home mount and `setpriv --no-new-privs`.
A 64-bit Windows probe reserved the preferred image base and used
`LoadLibraryExA` with `DONT_RESOLVE_DLL_REFERENCES` on copies of the two DLLs
and a renamed control. The probe did not call game code. Wine can report a
successful mapping even when executable protection fails, so the primary test
included Wine's protection errors and enforcing AVCs.

- With 0011, Wineland failed to set protection on all three files. Changing
  `user_execmod_tmpfs` alone did not resolve this.
- On 0012, the default helper applied loader labels as the desktop user.
  A second preview showed zero pending changes. A custom runner labeled via
  `--runner` and a Lutris-layout test binary both entered `wine_t`. Their native
  `mprotect` probes succeeded on modified private file mappings and a memfd.
  The identical binary launched from an ordinary path remained in `unconfined_t`
  and failed all four checks. Turning `tempest_wine_loaders` off reproduced
  both the probe denials and the three Wineland protection failures.
- Wineland, DW-Proton, Proton-CachyOS, Proton-EM, both GE builds, Proton-Tkg,
  Valve Experimental, 11.0 and 9.0 Beta, and system Wine-TKG each mapped the
  three images. The first run of five additional runners failed because the
  guest lacked `/lib/ld-linux.so.2`. Installing the 32-bit loader and runtime
  libraries in the test guest resolved that failure without policy changes.
- The guests were headless and logged display and optional component errors.
  These tests cover relocation and memory protection. Steam pressure-vessel,
  GPU rendering, anti-cheat and actual gameplay were outside the guest tests.

### Wine policy comparison and packaging

- Applied `0001` through `0012` in order against Arch commit `dcedb06d3`.
  `git diff --check` and `python3 -t -t -E -W error testing/check_fc_files.py`
  passed on the upstream tree. Modular Arch MCS `make bare conf generate all validate`
  passed for the desktop and `APPS_OFF=unconfined` builds. The alternate build
  was rerun after temporary space ran out staging a combined VM. Smaller guest
  batches resolved the space issue. Offline ownership and upstream appconfig warnings remain.
- `sediff` against the corresponding 0011 binaries showed one new file type
  and five attribute memberships. All 1,034 added allows and 123 added
  dontaudits in the desktop build involve this type except the conditional
  `process2` rule. One new boolean controls the sole new automatic process
  transition, the Wine entry point and the two `process2` permissions.
  The alternate build adds 836 allows and 118 dontaudits involving the new
  type, with no new transition or boolean. No removals or changes to MCS constraints.
- `sesearch` on an initial draft showed that using the system executable macro
  would also give unrelated services such as acpid execute access. The final
  rule omits `exec_type`. The compiled C checks cover that denial, both switch
  states, system Wine, mapping permissions, `user_t` and existing Podman isolation.
- The first ten upstream `sechecker` checks produced the same 102 failing rules
  before and after the patch on desktop, and zero on both alternate builds.
  A full run on the draft timed out after 180 seconds. A separate SETools scan
  used the installed checker's executable collection and exemptions and indexed
  write and append rules in one pass. It flagged the **same 56 of 977** types
  on both desktop policies and **61 of 979** on both alternate policies.
  This rerun contradicts the earlier zero-writer result below. The checker
  exempts user home content, including this new loader type. Such a label is
  no guarantee of trusted code. No exemptions changed. Full upstream CI was not run.
- SELint with upstream flags retained one existing S-010 suggestion in
  `unconfined.if`. Repository codespell flagged the existing abl path and
  generated copies. Targeted spelling checks and markdownlint-cli2 passed.
- `bash -n`, `makepkg --holdver --verifysource`, `makepkg --holdver -f`,
  `makepkg --printsrcinfo` comparison and `pacman -Qip` passed. The archive
  matched the PKGBUILD digest, three helpers, install script, drop-in and
  packaged guides. Installing all 404 modules with `semodule --path` at priority
  100 into a private store reproduced the tested policy byte for byte and
  passed `check-policy` again.

## 0.0.2 with patches 0001 through 0011

The new archive is
`build/0011/selinux-policy-tempest-git-0.0.2-20261020-any.pkg.tar.zst`.
Its SHA-256 digest is `f89996ae53d77fb2487d1683390dc41b06a13e395aff1727e64854e2869cfad4`.
The linked policy SHA-256 digest is
`30a12c89a718c24c9a9e6e1de622ecfb73000a624ea2d7655e60a795961ea2e0`.
The previous eight-patch build and its digest are recorded below.

### Workstation checks

- The retained journal started after the first game and login failures. A new
  permissive Hades launch recorded two denials for winedevice.exe mapping
  sharedgpures.sys and one for Hades.exe mapping the NVML DLL. The fresh
  SSH connection reached OpenSSH. The kernel reported 24 suppressed records
  near that login. The surviving SSH records concerned keyrings, a user database
  socket and lastlog. Those records alone did not establish the shell failure.
- `ls -Z`, `matchpathcon` and `sesearch` showed that the actual PowerShell binary
  had type `lib_t` and the target domain lacked the required entrypoint permission.
  The explicit transition from sshd was also missing with `ssh_sysadm_login` off.
  No keyring or lastlog permissions were added.
- `restorecon -nv` found five NVIDIA nodes labeled `device_t` again. The checked
  home directory entries matched their expected types. `realpath` and
  `matchpathcon` identified a difference between the containers symlink and its
  physical configuration. A temporary file-context substitution for the real
  directory selected `container_conf_home_t` for containers.conf and
  `systemd_conf_home_t` for a sample Quadlet. It left Hyprland files unchanged.
- `/proc/swaps` showed active zram and disk swap. The configured kernel
  files matched the installed kernels. The BLAKE2b values in limine.conf matched
  both kernels and images. `lsinitcpio` listed init, ZFS and the matching
  modules.dep.bin in each existing image. These checks do not prove bootability.
  No host boot entries, packages, labels, booleans or login mappings were changed.

### Enforcing tests in a disposable guest

KVM used a networkless guest with a private root, a snapshot disk and the installed
7.4.0-5-cachyos-eac kernel. The harness loaded each policy and entered enforcing
mode before the workload probes. It used the real PowerShell, kmod and mkinitcpio
binaries. Early harness attempts needed the Arch library symlink labels, device
links, runtime libraries and module dependencies added to the guest.

- A non-root process in `sshd_t` called setexeccon for the mapped desktop login
  and executed /usr/bin/pwsh. The baseline and a shell-label-only build failed
  with permission denied. Enabling only `tempest_ssh_unconfined` on the candidate
  let PowerShell print the expected marker and full-range `unconfined_t` context.
  Disabling the switch reproduced the failure. This isolates the final login
  transition. It does not test the SSH transport, PAM stack or interactive PTY.
- With a minimal base hook and zram module dependencies, mkinitcpio 42.2 failed
  at depmod directory search under the baseline. With the new drop-in and
  `tempest_mkinitcpio` on, both `7.3.9-1-cachyos-bore-lto` and
  `7.4.0-5-cachyos-eac` produced module indexes and compressed images. The
  documented dry runs also passed. Turning the switch off restored the failures.
  An inherited descriptor for a simulated Limine lock still logged append denials
  without blocking either build. No general lock write permission was added.
  Tests omitted the full host hook set, signing and deployment to the ESP.
- The packaged Steam helper applied labels to guest copies of the actual
  sharedgpures.sys and nvml.dll. Its second preview reported zero changes.
  Modified private executable mappings passed on both files and failed on the
  control other.sys. An ldconfig launch with no-new-privileges on a nosuid
  bind mount succeeded despite the same transition denial as pv-adverb.
  The [kernel's fallback](https://github.com/torvalds/linux/blob/master/security/selinux/hooks.c)
  can retain the calling domain. No new transition exception was added.
  Full Hades startup with the updated policy still needs a workstation test.

### Build and review

The same cached commit, build options and separate make goals as below passed
for the eight- and eleven-patch trees, with and without `APPS_OFF=unconfined`.
Temporary-store ownership and appconfig warnings remain. `git diff --check`,
`python3 -t -t -E -W error testing/check_fc_files.py` and the
`cc -Wall -Wextra -Werror` linked-policy checks passed.

- `sediff` found two booleans, two types and five modified type attributes.
  Of 1,706 added allows and 251 added dontaudits, all except two conditional
  allows and one transition dontaudit involve the two new temporary types.
  The SSH rules use an explicit transition. With unconfined disabled only rules
  involving the two new types were added. There is no SSH transition in that build.
- The first ten upstream checks run with `sechecker` gave the same 102 failing
  rules on both desktop policies. An equivalent single-pass SETools writer
  check with the existing read-only executable exemptions found zero unexpected
  writers across 977 executable types in each desktop policy and 979 in each
  alternate build. The full upstream CI matrix was not run.
- SELint 1.5.0 with the upstream CI flags reported the same S-010 suggestion for
  the inherited pipe rule on both trees. Repository codespell reported only
  the existing abl path and generated copies. Targeted spelling checks and
  markdownlint-cli2 passed.
- `bash -n`, `makepkg --holdver --verifysource`, `makepkg --holdver`,
  `makepkg --printsrcinfo` comparison and `pacman -Qip` passed. Archive content
  comparisons covered the PKGBUILD digest, both helpers, guides, install script
  and drop-in. Installing the 404 packaged modules into an isolated store with
  `semodule --path` at priority 100 reproduced the tested policy byte for byte
  and passed the compiled checks.

## 0.0.2 with patches 0001 through 0008

The tested archive is `build/selinux-policy-tempest-git-0.0.2-20261020-any.pkg.tar.zst`.
The original six-patch package has the same version. Use the directory and digest
to distinguish them.

| Artifact            | SHA-256                                                            |
| ------------------- | ------------------------------------------------------------------ |
| New package         | `c8049fccee2e8343d2b4faf9085b0cd8c85c333989aaded12c96e42385baebaf` |
| Six-patch policy    | `1da3d11e515f6ec35092b48bfebf045974a7868c7e712aef422139454cf7633b` |
| Eight-patch policy  | `6153180d1279d8fc842cc4f16f27547328f791ac3a13211d63e6af781f34aa73` |

### Steam and Proton

The workstation journal contained 40 enforcing `unconfined_t` to `xdg_data_t:file`
denials of `execmod`. Six involved steamclient.so and 34 involved Wine images
including wineboot.exe, steam.exe and ntdll.dll. Decoding the audit paths and
running `matchpathcon -m file -f` on all ten distinct files with the candidate
contexts selected `tempest_steam_runtime_t` for every one. A control executable,
unrelated DLL and config file retained their normal home labels.

Tests ran as a non-root desktop user in disposable, networkless KVM guests.
The guest kernel loaded the linked policy, switched to enforcing and ran
the probes with fresh prefixes. No host Steam session or game saves were used.

- Proton-Wineland Latest x86_64_v3 was the primary runtime. Direct Wine first
  and repeat launches, 32-bit cmd.exe, `proton runinprefix` and `proton run`
  passed. The full launcher needed a virtual X display and client libraries.
  The guest lacked a running Steam client and logged a native steamclient
  initialization error. A file written by the launched Windows command confirmed
  execution independently of the launcher exit code.
- Labeling only the runtime left a denial for xalia.exe on dxgi.dll. A Windows
  test using LoadLibrary failed with error 998 on seven graphics libraries.
  Prelabeling dxgi.dll alone failed because Wineland recreated it. With the new
  directory labels and named transitions, both 64-bit and 32-bit probes loaded
  DXGI, D3D8, D3D9, D3D10Core, D3D11, D3D12, D3D12Core, DirectDraw and the
  respective NVAPI library. Both launcher runs had zero enforcing denials.
  The tests covered the default Steam library and a second library under the home directory.
  Running `tempest-steam-labels` again reported zero changes.
- Lighter tests used each build's bundled Wine to create a fresh prefix and run
  `cmd.exe /c echo TEMPEST-WINE-OK`. DW-Proton, Proton-CachyOS, Proton-EM,
  Proton-GE, Proton-GE RTSP, Proton-Tkg, Experimental, 11.0 and 9.0 (Beta)
  passed, as did standalone Wine-TKG 11.20. Proton 10.0 and Hotfix contained
  no Wine executable. A deliberate modified mapping of an unrelated DLL
  still failed. Global `allow_execmod` stayed off.
- Proton 9.0 (Beta) passed the minimal headless test twice. In a separate
  guest with Xvfb and additional 32-bit libraries it timed out during initial
  prefix setup in both enforcing and permissive modes. No corresponding Wine
  AVC was observed. Its graphical startup remains unverified.

These checks do not verify GPU rendering, a logged-in Steam session, individual
games, anti-cheat or pressure-vessel integration. No permissions were added for
unrelated AVCs. The desktop exception does not apply to a future `user_t` login.

### Zram

The host had a 16 GiB zram device but only the disk swap partition was active.
The setup service's makefs child was denied filesystem sysctl reads and
`setrlimit`. The old policy reproduced the failure with the host's zram settings,
`fs.nr_open=2147483584` and soft/hard descriptor limits of 2048 and 2097152.
The guest's default limits initially hid the problem. The failed run lacked a
valid swap header. With patch 0008 the same generator in `systemd_generator_t`
formatted the device under enforcement. A separate enforcing run activated
it with swapon in `fsadm_t` and verified the entry in `/proc/swaps`. That run
logged an unrelated denial on the guest's inherited console descriptor. No
console permission was added. A cold boot of the workstation remains to be tested.

### Policy comparison and packaging

Both trees used the cached commit and build options in the 0.0.1 section below.
The default and `APPS_OFF=unconfined` builds passed the separate `make -j6` goals
`bare`, `conf`, `generate`, `all` and `validate` with the same temporary store
ownership and appconfig warnings. `git diff --check` and
`python3 -t -t -E -W error testing/check_fc_files.py` passed.

- `sediff` found one new boolean, three types, six modified type attributes and
  eight named file transitions. Attribute expansion accounts for the large rule
  count. Of 3,114 added allows, 3,113 involve the new types. All 369 added
  dontaudits involve those types. The two new `tempest_steam_execmod` grants
  target the runtime and graphics file types. Neither ordinary home files nor
  general XDG data gain this permission.
- The other new allow and two modified rules give all `systemd_generator_t`
  processes read access to filesystem sysctls and permission to set their own
  resource limits. Only these three changes remain with unconfined disabled.
- `cc -Wall -Wextra -Werror check-policy.c -l:libsepol.a` and the compiled tests
  passed. Tests include positive and negative checks for the new switches,
  ordinary home files, the prefix directory type, `user_t`, MCS, Quadlet,
  Podman and sysctl writes.
- `bash -n`, `makepkg --holdver --verifysource`, `makepkg --holdver -f`,
  `makepkg --printsrcinfo` comparison and `pacman -Qip` passed. Archive inspection
  verified the PKGBUILD digest, both helpers, install script and packaged guides.
  Reinstalling all 404 modules with `semodule --path` at priority 100 into an
  isolated store produced the identical linked policy and passed the C tests.
- `sechecker testing/sechecker.ini POLICY` passed executable integrity,
  CAP_NET_ADMIN and systemd transitions. Eight privilege checks failed. All
  102 failing rules matched the sorted six-patch baseline findings exactly.
  The security review below explains the scope of these findings.
- SELint using the upstream CI flags found the baseline S-010 in unconfined.if.
  The suggested macro adds getattr, lock and append. Full codespell still flags
  the existing `abl` path in authlogin.fc and generated copies. Targeted spelling
  checks and markdownlint-cli2 passed. No exemptions were added.

## 0.0.2 Podman milestone with patches 0005 and 0006

Two containers passed health checks despite repeated pipe metadata
AVCs. In an enforcing guest the stdout stat denial reproduced with the metadata
switch off and succeeded with it on. The opt-in permission covers reachable
`unconfined_t` FIFOs, including across MCS categories. It adds no data access.

Compared with the four-patch build, `sediff` showed two booleans, a new SELinux
user, four additional role types, 37 conditional allows, two conditional process
transitions and two standard transition dontaudits. The ordinary `user_u` range
is unchanged. The new login and switch are documented in [USER-T.md](USER-T.md).

With the six-patch binary, an isolated enforcing guest tested rootless Podman
from `tempest_podman_u:user_r:user_t:s0-s0:c0.c1023`. Checks included listing,
local BusyBox image import, overlay storage, runc, attached and detached runs,
inspect, logs, exec, a healthy manual health check, stop and removal. Two
containers received different category pairs. Matching private volume access
worked and mismatched access failed. Networking was disabled in the guest.

A synthetic `user_systemd_t` launch passed Podman listing and Quadlet dry-run
generation of demo.service. A full live user manager with D-Bus, production
Quadlets and networking remain unverified. Arbitrary home rootfs access and
unrelated process probes remained restricted. The final eight-patch policy
retains these rules and passed the compiled regression checks.
With simulated systemd and D-Bus responses, `tempest-session-check --podman`
accepted the matching profile and rejected both an old user manager and a stale
bus identity.

## Historical four-patch desktop validation

The archive is `selinux-policy-tempest-git-0.0.2-20261020-any.pkg.tar.zst`.
Its SHA-256 digest is `318a3d8908813c06975a6bf3b32e6dc88a6be8fbc31899d0ddb115877c51ec38`.
The policy binary has SHA-256
`49b5afb216186c2db47153ef56cbf667599514925cfab5806507a99024eca5ec`.

### Evidence from the 0.0.1 boot

The kernel journal showed 18 enforcing denials of `execmem` and 15 of `io_uring:allowed`
from `unconfined_t`. The former match the JIT allocation failures. Whether the latter
are necessary for these applications remains unverified. There was no specific denial
tying the clipboard errors to SELinux.

The systemd user manager started before the desktop login mapping changed.
`loginctl show-user`, `ps -eZ`, `id -Z` and the PAM context lookup showed a lingering
`user_u` manager and services alongside a full-range `unconfined_u` login. The kernel
reported 511 invalid contexts during category copying for audio, D-Bus and systemd.
`matchpathcon -V` and `restorecon -nv` found five NVIDIA character devices with
`device_t`. Hyprland aborted during framebuffer allocation. The cause remains unconfirmed.
See [the recovery instructions](USAGE.md#recover-a-failed-policy-upgrade) and [the confined login guide](USER-T.md).

### Build and policy comparison

The baseline had patches 0001 through 0003. The candidate added 0004. Both used the
same cached commit, options and build steps as 0.0.1 below. All four builds passed,
with the same ownership and appconfig warnings. `git diff --check` and
`python3 -t -t -E -W error testing/check_fc_files.py` passed on the candidate.

- `sediff` found two new default-on booleans. Each controls one new permission for
  `unconfined_t` on itself, either `process:execmem` or `io_uring:allowed`. Nothing
  else changed in the linked policy. With `APPS_OFF=unconfined`, both binaries were
  byte-identical to the previously checked alternate build.
- `cc -Wall -Wextra -Werror check-policy.c -l:libsepol.a` and the resulting tests
  passed. The added cases cover both permissions, unchanged denials for `user_t`,
  executable stacks and heaps, credential override, SQ polling and GPU labels.
  The container transition, MCS separation and journal tests also passed.
- `sechecker testing/sechecker.ini POLICY` failed eight checks. The 102 failing rules
  matched the baseline's sorted findings exactly. Executable integrity, CAP_NET_ADMIN
  and systemd transitions passed. The scope of the existing findings is described below.
- SELint initially reported ordering problems without its default configuration.
  Running SELint with its supplied configuration and the upstream CI flags on both
  trees failed with the same single S-010 suggestion in `unconfined.if` from 0003.
  The suggested macro would add getattr, lock and append to the inherited pipe rule.
  Repository-wide codespell flagged the existing `abl` in `authlogin.fc` and generated
  copies. Targeted spelling checks and markdownlint-cli2 passed. No new exemptions
  were added.

### Packaging and session checks

`bash -n`, `makepkg --holdver --verifysource`, `makepkg --holdver`, `pacman -Qip` and
the `makepkg --printsrcinfo` comparison passed. Archive checks verified the PKGBUILD
hash, documentation, executable helper and install script. An isolated 0.0.1 upgrade
with redirected paths and `semodule --path` preserved a config edit and installed 404
modules at priority 100. Its policy matched the tested binary and passed the C tests.

`tempest-session-check` rejected the actual mixed session. Simulated consistent
sessions passed for both profiles. Tests also caught an unreachable bus, a disabled
compatibility switch, a stale audio service and incorrect NVIDIA labels in confined mode.
The updated package still needs a fresh login and live enforcing workload tests.
There was no live installation, relabel, login mapping change or policy reload by the tests.

## 0.0.1 original validation

The tested archive is `selinux-policy-tempest-git-0.0.1-20261020-any.pkg.tar.zst`.
Its SHA-256 digest is `dd426978355909389b34b40e53171bfa8a23aff1dfadd7cf6e04a782bb1c070b`.

### Inputs and coverage

The baseline was the cached Arch fork at `dcedb06d365001069ebbaf2b3582d197669f2279`.
The candidate was that commit with the three patches in PKGBUILD order. Tests used Git
2.98.0, Python 3.14.10, SELinux userspace 3.11, SETools 4.7.1 and makepkg 7.1.0.
No upstream fetch, live policy reload, relabel or enforcing boot was performed.

The targeted build used the following options for both trees. A second comparison added
`APPS_OFF=unconfined` to both trees. The package ships the first configuration.

```text
NAME=tempest DISTRO=arch TYPE=mcs SYSTEMD=y UBAC=n MONOLITHIC=n
DIRECT_INITRC=n MCS_CATS=1024 WERROR=y QUIET=y UNK_PERMS=deny
```

All four builds passed `make bare`, `make conf`, `make generate`, `make all` and
`make validate`. The binaries came from
`tmp/policy_root/etc/selinux/tempest/policy/policy.35`. The SHA-256 digest of the
packaged configuration's linked binary is
`1562b4b9d9739fd3d4bf9121c4fbcaf266264b77c774979914da21f8da5d9410`.

The unprivileged temporary store emitted ownership warnings. The upstream ignored grep
exit for an empty customizable-types list and the appconfig warnings were also present
on the unmodified baseline. The latter include stale user context entries. They need
live login testing. This was an Arch MCS review, not the full upstream CI matrix.

### Compiled changes

Both `sediff BASE_POLICY CHANGED_POLICY` comparisons completed. The packaged configuration
added two default-on booleans, 13 allow rules and one range transition. It changed seven
allow rules and replaced one conditional rule. There were no MCS constraint, role, user,
permissive-domain or attribute changes. The alternate build omitted the pipe access,
conmon entry point and range transition when the unconfined module was absent.

- The desktop patch adds a separate switch for display manager executable memory,
  tmpfs metadata lookup by Xauth and XDG directory traversal by Syncthing. Two conditional
  Syncthing rules lose redundant directory permissions that are now unconditional.
- The service patch lets journald traverse the unit and tmpfs directories and read unit
  links. It adds user database socket reads for polkit, dnsmasq, logrotate and tmpfiles.
  The latter three can connect to machined. Polkit can query system status. The libvirt
  leases helper and setfiles can query procfs and FAT filesystem metadata respectively.
- The Podman patch adds an s0 conmon range transition for unconfined callers and the
  conmon entry point needed when the SID changes. The first candidate computed the new
  SID but lacked entry point access. The final regression test catches that failure.
  Container pipe access remains conditional. No home or raw disk access was added.

The new interfaces `systemd_read_userdb_runtime_sockets`, `podman_conmon_entrypoint` and
`unconfined_rw_inherited_pipes` grant only the needed operations. The existing alternatives
manage socket nodes, transition into a different domain or also permit opening pipes.
The callers are the four services above, `unconfined_t` and `container_t`, respectively.

File context comparisons and `matchpathcon -f` checks confirmed the two SDDM session
scripts and Arch Quadlet binary. The generated home contexts include Syncthing state.
Existing Podman, conmon, runc, QEMU, libvirt helper, library and udev labels were checked.

### Checks and limitations

- `git diff --check` and `python3 -t -t -E -W error testing/check_fc_files.py` passed.
- `bash -n` passed for both packaging scripts. `makepkg --printsrcinfo` matched .SRCINFO.
  A test mirror switched from 20260909 to 20261020 and the release followed the date.
- `makepkg --holdver --verifysource` and `makepkg --holdver` passed. The package check
  uses the linked policy to test transition, descriptor and pipe access, same and
  different MCS categories, home file isolation and journal access. Compiling
  `check-policy.c` with `cc -Wall -Wextra -Werror` also passed.
- `pacman -Qip` and archive inspection passed. The install, upgrade and removal hooks
  were exercised with paths redirected to a temporary root and `semodule --path`.
  `semodule -lfull` showed 404 packaged modules at priority 100. The installed policy
  matched the tested binary byte for byte. Upgrade preserved a local config edit.
- SELint and codespell were unavailable. Markdownlint was absent from the offline npm
  cache. Network restrictions prevented fetching tools. No exemptions were added.

### Security review

The packaged desktop configuration fails eight privilege checks in
`sechecker testing/sechecker.ini POLICY`. Its 102 findings match the unpatched
configuration rule for rule. Executable integrity, CAP_NET_ADMIN and the systemd
transition check passed. The findings cover SELinux policy loading, boolean changes,
enforcement changes, kernel module access, SYS_ADMIN, SYS_RAWIO and process context
changes. These are permitted policy paths, including conditional rules. They do not
count observed attacks or imply an ordinary process has all corresponding Linux
capabilities. No exemptions were added to make these checks pass.

For the comparison, the first ten checks from the same configuration were also run
against the baseline and the sorted failing rules were compared with the candidate.
A separate single-pass SETools scan using the repository's existing exemptions found
zero unexpected writers among 977 executable types in both desktop builds. The alternate
build with `APPS_OFF=unconfined` passed all 11 upstream checks, including executable
integrity, and the equivalent independent scan over 979 types. Removing unconfined
support would require a different login and workload migration plan.

The journal sample covered two boots and 15,731 denial records. Of these, 8,026 concerned
container standard I/O and 6,559 concerned journald unit traversal and links. These
counts identify priorities. They do not predict how many denials will remain after
relabeling and starting new processes. The tests used synthetic contexts with different
category pairs. Live Podman, graphical login, VM and development sessions still require
testing as described in README.md.
