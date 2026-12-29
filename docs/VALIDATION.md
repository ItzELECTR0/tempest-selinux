# TEMPEST validation

## Installed file verification

- Built the utilities and manager packages with a disposable public
  fingerprint, example fork name and test commit. Both stripped binaries
  retained that identity. Signed temporary copies of those archives and
  the existing policy and metapackage archives with a disposable subkey.
  Inspected the package contents and pacman metadata. In a read-only
  Bubblewrap root with no network, the packaged CLI verified 1,309 files.
  Independent SHA-256 checks matched all three inventories.
- The signing fixture exercised the Experimental repository with a small
  isolated installation. Both a utilities-only install and a full set passed.
  A changed manager, changed configuration, damaged inventory or signature,
  missing inventory and a separate signing key failed verification.
- The Qt mock tests checked the Overview badge, a different signing identity,
  changed running image, unsigned result and missing verification data.
  The generated Stable source archive kept the local build marker.
- No production keys, hosted publish jobs, pacman installs or live policy
  changes were involved. The offline checks do not establish that every
  confined desktop can read every packaged file and invoke GnuPG.

## Permanent login changes and manager tools

- `make test` passed with Zig 0.18.0-dev.2038 and Qt 6.12.1. The fakeroot
  fixture substituted the login table, user manager, readiness checks, system
  commands and recovery directory. A stale manager rejected confirmation and
  left recovery armed. Keeping the same target permanently cleared the trial.
  A late recovery invocation left the permanent mapping in place.
- The fixture checked permanent writes without a timer, failed writes and
  failed effective lookup with both inherited and explicit previous mappings.
  It rejected a stale review and a conflicting trial. The automatic session
  check reported a stale manager, mismatched bus and inactive audio together.
- The Qt bridge and offscreen UI used a fake CLI and authorization program.
  The tests covered a reviewed permanent switch, cancellation, denied access,
  older utilities, failed readback, rollback to inheritance, session results,
  label counts and a blocked policy sync. The Tools pages were inspected
  with mock data at desktop and minimum window sizes.
- Both 0.0.1-1 packages built with `makepkg --check` in temporary trees.
  Their source manifests and generated metadata matched the checkout.
  Archive inspection found both CLI recovery units and the manager launcher.
- These checks did not change live logins, labels, policy or enforcement.
  Real timer expiry across boot, desktop authorization, Hyprland input and
  confined sudo and doas still need a disposable login and independent
  administrator in a matching SELinux guest.

## Container GPU access

The [Podman procedure](SETUP.md#nvidia-transcoding-in-containers) targets
`container_t` with the default-off `tempest_container_gpu` switch.

- Under enforcement with the earlier policy, Jellyfin 13.0.0 in rootless
  Podman failed CUDA initialization with FFmpeg 8.1.3 exit 187. The NVIDIA
  devices were mounted and correctly labeled. Opening them returned access
  denied. Both H.264 and HEVC encoded on the host GPU and in software inside
  the container. With the host permissive, Jellyfin's FFmpeg decoded synthetic
  H.264 using CUDA and encoded HEVC using NVENC.
- With `strace` injecting `EACCES` on opens of `/proc/driver/nvidia/params`
  and `/proc/sys/vm/mmap_min_addr`, host FFmpeg still encoded HEVC using NVENC.
  The new policy keeps `user_tmpfs_t` and `sysctl_vm_t` file reads denied.
- Compared with `64b74c4` using refpolicy `dcedb06d3650`, checkpolicy and
  libsepol 3.11 and SETools 4.7.1. Both builds used the recipe's modular
  Arch MCS configuration with systemd, 1,024 categories and warnings as
  errors. `sediff` found only the new boolean and one conditional grant
  from `container_t` to `xserver_misc_device_t:chr_file` for
  `append getattr ioctl lock map open read write`. File contexts matched. The new compiled
  test failed on the old policy and passed for both login paths on the new
  policy. A separate `APPS_OFF=unconfined` build and validation passed.
- In a networkless QEMU guest, a process in `container_t:s0:c1,c2` tried
  three synthetic character devices backed by the zero driver. Under
  enforcement, opening the GPU-labeled device at `s0` failed by default.
  With the switch enabled, open, read, write and mmap succeeded. The same
  type at `s0:c3,c4` and generic `device_t` stayed inaccessible in both runs.
  Physical NVIDIA playback with the changed policy under enforcement remains
  unverified.
- `make policy`, `make utils`, `make test`, manifest and package metadata
  checks passed. The compiled checks also passed after importing the
  packaged modules at priority 100 into a private store with `--noreload`.
  The existing ownership and appconfig warnings remain.
- Full `sechecker` runs timed out after 300 seconds on the baseline and
  240 seconds on the changed build. The first ten checks reported the
  same 103 findings. SELint reported the same 13 S-001 and one S-010
  findings. Codespell flagged the same path in `authlogin.fc` and its
  generated copies on both builds.

## 0.0.3 manager and utilities

The release archives are in `dist/`.

| Package                                                 | SHA-256                                                            |
|---------------------------------------------------------|--------------------------------------------------------------------|
| `tempest-selinux-manager-0.0.3-1-x86_64.pkg.tar.zst`    | `292c35b47baba0cceae5c6c248960d0109f824e4908c2a1f645040fcb1799e58` |
| `tempest-selinux-policy-0.0.3-20261020-any.pkg.tar.zst` | `fb47d47fde4da653995ac8256da19ec04e7d43b597fd6e81da4d96feb99e582e` |
| `tempest-selinux-utils-0.0.3-1-x86_64.pkg.tar.zst`      | `b408ed41ea0caa19d0c2aaa02807ef18249dbf0848029a1566035b51dcfbdad4` |

### Manager appearance

The manager before the live mode update is in `dist/before-live-mode/` with SHA-256
`a15f965f7b50268b0f5f2b31200c7b4352115d37511adb82a9efa989f84ce205`.

- `make test` and `make manager` passed. The bridge tests cover disabled
  SELinux, unchanged samples, read failure and recovery during review.
  The appearance tests distinguish the monochrome default from teal.
- A private Wardian build used a simulated enforcement reader and mock CLI.
  Overview and the sidebar followed mode changes without a manual refresh.
  The configured boot mode stayed fixed and an open review remained intact.
- The extracted package links libselinux. With the host enforcing, verified
  the accent shields, banner and default light and dark swatches. No host
  enforcement change was made. The existing Qt JIT denial recurred.

The same-version manager in `dist/before-options/` has SHA-256
`67ccfd2cf624bba9ef125b10c304ea9d1ac0df89165c09599a940cb0bff1d32e`.

- `make test` and `make manager` passed. The appearance tests use a temporary
  config directory and disconnect from the session bus. They check saved
  choices, mode changes, first theme discovery, invalid JSON, fixed mode,
  atomic file replacement and removal.
- A private Wardian desktop ran the manager under enforcement. The test
  build kept Options accessible with a rejected CLI schema. A simulated
  XDG portal supplied initial colors and changed the scheme and system
  accent while the window was open. Actual desktop portals remain untested.
- The extracted manager used the installed 0.0.3 CLI for status and a
  separate XDG config directory. Checked light and dark modes, the custom
  picker, restart, and loading LineThrough's Midnight palette. The known
  Qt JIT denial below recurred. No administrative action was requested.

### Polkit password check

The same-version policy in `dist/before-polkit/` has SHA-256
`863525d07ecdef2b3fb739e48214a3e0faaa6f8107ad6559f64ca37a80b90f89`.
Only `policykit.pp` changed among the packaged modules. The new interface
and generated XML also changed. File contexts were identical.

- With polkit 128-2.1 and pam-selinux 1.7.3-1, the workstation recorded
  `polkit-1` failures and enforcing denials for the password helper.
  Both executable labels matched. See [the login notes](../.agents/logins.md#desktop-authentication).
- `make policy`, `bash tests/upgrade.sh`, the source manifest, `.SRCINFO`
  comparison and `testing/check_fc_files.py` passed. The new compiled test
  failed on the old policy and passed on the rebuild. `sediff` found only
  `allow policykit_auth_t chkpwd_t:process2 nnp_transition;`.
- With `APPS_OFF=unconfined`, `make conf generate`, `make all` and
  `make validate` passed with the existing ownership and appconfig warnings.
  `sesearch` confirmed the same helper permission in this configuration.
- A networkless KVM guest used a synthetic account, the Arch `polkit-1`
  PAM stack and `unix_chkpwd`. A test process stood in for the agent helper
  and verified `policykit_auth_t` and NoNewPrivileges before authentication.
  Setup was permissive. With enforcement on, the same correct credential
  returned `PAM_AUTHINFO_UNAVAIL` before the patch and `PAM_SUCCESS` after.
  A follow-up check with `pam_acct_mgmt` also succeeded after the patch.
  A wrong credential still returned `PAM_AUTH_ERR`. The `net_admin` denials
  persisted even on success. The live desktop prompt remains untested.
- The first ten upstream `sechecker` checks reported the same 103 findings
  on both policies. The full run timed out at 125 seconds. SELint and
  codespell were unavailable.

### Package and frontend checks

- `make policy`, `make utils`, `make manager` and `make test` passed with
  Zig 0.18.0-dev.2036 and Qt 6.12.1. Checked the manifests, generated
  `.SRCINFO`, desktop entry, archive dependencies and contents.
- The policy recipe ran the modular MCS build and validation, compiled
  permissions checks, transition checks and file context assertions.
  `python3 -t -t -E -W error testing/check_fc_files.py` passed.
  Before and after patch 0012, `cmp` found identical linked policies and
  `diff -u` found one new path default, `/usr/lib/tempest/read-booleans`.
  Its sibling control did not match. The existing appconfig warnings remain.
  The full upstream configuration matrix was not run for this path-only change.
- The CLI fixture checked doas preference, sudo fallback and override, rejected
  arguments, failed authorization, a malformed reader response, stale active
  and saved values, failed readback, dry runs and profile recovery. Qt bridge
  tests used substitute utilities and authorization. They covered version skew,
  cancellation, denial, concurrent changes, failed verification and a new
  launch after an external edit.
- A networkless KVM guest on `7.4.0-5-cachyos-eac` loaded 405 packaged modules
  during permissive setup. Under enforcement, root processes in `unconfined_t`
  and `tempest_admin_t` used the packaged utilities to inspect the saved
  value, preview enabling `user_admin`, persist it, disable it temporarily,
  read active off and saved on, then persist off. Both finished enforcing.
  Direct libsemanage access from `tempest_admin_t` had failed on store search.
  Using a separate read-only executable labeled `semanage_exec_t` fixed this.
- On the enforcing workstation in `unconfined_t` the locally built CLI found
  427 booleans including 13 TEMPEST settings. Session and NVIDIA checks
  passed. A private Wardian desktop ran the Qt editor with the local CLI
  and a substitute for pkexec. Checked navigation, search, review,
  cancellation and the NVIDIA preview. A packaged manager build paired with
  the installed 0.0.2 CLI blocked editing. No live desktop authorization,
  installation or host policy changes were attempted.

### Follow-up observations

- Qt 6.12.1 requested `execmod` on a `user_tmpfs_t` JIT memfd from
  `unconfined_t` even with the interpreter requested. The UI worked with
  enforcement on. Keep the denial visible. The private desktop also reported
  a portal registration warning.
- The guest logged `semanage_t` relabel denials for generated configuration
  files on tmpfs while persistent writes verified. Check those labels on a
  representative installed filesystem before proposing changes.
- The workstation denied `semanage_t` writing a redirected `user_tmp_t` log
  and connecting to systemd-machined during local store tests. The package
  build passed. The separate offline import ran inside the guest.
- Verify the live desktop agent with **Load saved values** before editing.
  Check both login domains. Neither a real password prompt nor the behavior
  of other desktop agents was established by the substitute.

## 0.0.2 profile validation

Both builds use Arch refpolicy `dcedb06d365001069ebbaf2b3582d197669f2279`.
The baseline in `dist/before-user-admin/` includes the profile guard and
store recovery. These rebuilds keep both package versions. Check the hashes
before testing.

| Artifact                                                     | SHA-256                                                            |
|--------------------------------------------------------------|--------------------------------------------------------------------|
| `dist/tempest-selinux-policy-0.0.2-20261020-any.pkg.tar.zst` | `ed682af58a3355e03dc45f6374aad14bc7a483b370c8831cf1d49027e84d65f4` |
| `dist/tempest-selinux-utils-0.0.2-1-x86_64.pkg.tar.zst`      | `441eee9a1ac1d311be0fe9bc41aa5573608ca99525bbbd751de2f3ed82966d21` |
| Baseline linked policy                                       | `c281c1e44e795d820972e93a188eb9ed025052226ae79648b9dcb0d17a9e783e` |
| New linked policy                                            | `7a83285122440f5ca3e0e8bb2b5bde41dab25165f1efe4489c3bd88ff58a52d1` |

### Policy and packaging

- Checked with Zig 0.18.0-dev.2034, checkpolicy, policycoreutils and libsepol
  3.11, SETools 4.7.1 and systemd 262.2. `make test`, `make utils` and
  `make policy` passed. The root build needed `--no-print-directory` on the
  nested policy filename lookup. `systemd-analyze verify` passed on both units.
- Baseline and candidate used `make conf`, `make generate`, `make all` and
  `make validate` with `NAME=tempest TYPE=mcs DISTRO=arch SYSTEMD=y UBAC=n`,
  `MONOLITHIC=n DIRECT_INITRC=n MCS_CATS=1024 WERROR=y QUIET=y`. The candidate
  also validated with `APPS_OFF=unconfined`. Upstream context warnings remain.
  The full matrix was not run. The new package modules linked at priority 100
  with `semodule --path` and `--noreload` in a private store. The resulting
  binary matched the candidate byte for byte and passed `check-policy`.
- `sediff` found two new booleans, two types and eight changed attributes.
  `user_r` gained `tempest_admin_t`, `semanage_t`, `setfiles_t` and
  `load_policy_t`. Thirteen transitions were added and two unconditional
  transitions replaced. The expanded diff includes 6,116 added allow rules,
  one modified allow and 1,083 added dontaudit rules from existing interfaces
  and attributes. No explicit suppression or MCS constraint changes were added.
- The full upstream `sechecker` timed out at 215 seconds on an earlier
  candidate. Its first ten checks returned 102 findings before and 103 after.
  The new finding is intentional. `tempest_admin_t` can change enforcement
  when `secure_mode_policyload` permits it. The opt-in controls entry into
  that domain. No exemptions were added. A separate single-pass comparison
  using SETools' executable collector and writer exemptions with inline
  comments stripped flagged the same 56 of 977 types in both builds.
  SELint and codespell were unavailable. The offline npm cache lacked
  markdownlint-cli2.

### Hyprland and administration

Four workstation crash reports show libseat failing to check the active
logind session with a permission error before DRM setup failed. The saved
journal and executable labels also indicated different privilege paths for
doas and sudo. The following tests used disposable networkless KVM guests
with kernel `7.4.0-5-cachyos-eac`, copies of the workstation binaries, test
authorization files and a synthetic UID 1000 session on a serial terminal.
The guests loaded policy during permissive setup and enforced the test cases
except for explicit enforcement toggles.

- On the baseline, `sd_session_is_active` on a labeled test record returned
  `-13`. doas failed at `setresgid`. sudo ran the command as root in `user_t`.
  The package's `post_upgrade` reloaded the new policy under enforcement,
  corrected the doas and trial directory labels and produced the expected
  linked policy hash. The same session probe returned `1`. Disabling
  `tempest_user_wayland` reproduced `-13` and blocked the CLI preview.
- With `tempest_user_admin` off, ordinary root commands through both tools
  remained in `user_t` and could not change enforcement. Enabling the switch
  moved them to `tempest_admin_t`. Both could list and preview mappings and
  toggle guest enforcement. doas added a test mapping and sudo removed it.
  With separate password-based rules limited to `id`, both tools accepted a
  test password, reused authorization and rejected `setenforce`.
- From `unconfined_t` with the new labels and the switch off, both tools
  authenticated and listed login mappings. `doas setsebool -P` successfully
  enabled `tempest_user_admin` under enforcement in the guest.
- In two boots with systemd as PID 1, doas started a guarded change from
  inherited `user_u` to explicit `unconfined_u`. sudo could inspect the trial.
  An accelerated timer restored inheritance on one boot and manual rollback
  through sudo did so on the other. Both cleared the pending record and
  disabled the timer. A separate guest without systemd refused the change.
- The session record and device nodes were synthetic. The systemd tests
  lacked a live logind and system bus. Test SDDM, TTY startup, the NVIDIA
  compositor and the actual administrator rules using the
  [disposable login procedure](USER-T.md) before migrating a daily account.

## Earlier profile guard

Compared with the original split build, the guard added one default-on
boolean, `tempest_user_tmpfs_execute`, and three permission changes. The
boolean gates `user_t` executable mappings of `user_tmpfs_t`. The user bus
broker can request user manager status and the manager can unlink PipeWire
runtime sockets. The tmpfs grant applies to writable objects beyond
PowerShell. Tests keep `execmem`, `execmod` and `execute_no_trans` denied
for the respective confined cases.

### Store recovery under enforcement

The earlier store recovery changes retained the profile guard policy.
Two disposable KVM boots loaded the pre-guard policy
with a deliberately unlabeled `/var/lib/selinux/tempest/active` directory.
Both reproduced the login table error while `tempest status` showed the
missing boolean alongside working settings. The preview identified the
affected directory and left the label unchanged.

- The first boot used `tempest policy sync --apply`. The second invoked
  `post_upgrade` from the built package with its packaged helper.
- Both repaired the store, imported 405 modules and reloaded the policy.
  `tempest_user_tmpfs_execute` appeared and login listing and an explicit
  mapping for a disposable user succeeded with enforcement still on.
- The workstation's manual repair and single-module import were verified
  in permissive mode. The confined profile preview passed without changing
  the account. The enforcing integration tests ran only in guests.

### Login trials

- The failed workstation boot logged a console PAM session followed by a
  PowerShell segmentation fault. A networkless KVM guest reproduced the
  crash in `user_u:user_r:user_t:s0` using the installed PowerShell files
  with no profile. Disabling audit suppression in a private policy exposed
  the denied `execute` on `memfd:doublemapper`. Under enforcement the same
  command exited successfully with the new policy and crashed again with
  just `tempest_user_tmpfs_execute` off.
- In an enforcing guest, the packaged CLI and systemd units used an accelerated
  five-second timer with console logging. A new explicit mapping was removed
  on expiry, restoring inheritance. A separate boot with a staged pending
  record and enabled timer restored `unconfined_u` and its full category range.
  The minimal guest lacked logind and the user bus. Confirmation, stale manager
  rejection, a failed write, failed readback, timer errors and external mapping
  edits were exercised with fixtures.
- Real SDDM sign-in, Hyprland, PipeWire and application behavior with a
  confined account remain unverified. Keep an independent administrator
  and test a disposable login.

## Earlier split-package coverage

A networkless QEMU/KVM guest used kernel `7.4.0-5-cachyos-eac`, disposable
storage and a copy of the old store. It started permissive with the previous
binary. The actual package `post_upgrade` ran `semodule`, reported a reload,
and `semodule -s tempest -lfull` showed `100 tempest pp`. The following
checks ran under enforcement.

- An early boot test exposed a missing `initrc_t` creator. After the correction,
  `mknod` created the five workstation node names as `xserver_misc_device_t`
  and a control node as `device_t`. The node created under the old policy
  retained its original label until repair. After intentionally resetting one
  label in permissive mode, `systemd-tmpfiles --create` in enforcing mode
  restored it and `matchpathcon -V` passed. These were synthetic device nodes.
- Running the packaged `tempest watch` as UID 1000 in `unconfined_t` detected a
  staged runner moved into Steam, a whole-directory replacement, two Steam
  client replacements and a new numeric prefix. The loader, runtime DLL,
  steamclient.so, system32 and dxgi.dll received their expected types.
  An unrelated DLL retained `user_home_t`. A final `tempest labels` found zero
  pending changes. No enforcing denials were printed in the guest check.
- On a labeled filesystem with 0012 or newer loaded, run
  `bash tests/watch.sh` from the utils project after `zig build`. The first
  iteration missed a whole-directory swap. Retaining parent watch state fixed
  that. Both development and packaged binaries passed, including symlink,
  hard-link and unrelated executable controls. The desktop entry passed
  `desktop-file-validate`.
- Read-only workstation checks found the existing five NVIDIA nodes at
  `device_t` and 1,613 pending changes among 17,053 eligible runtime objects,
  including ten GE loaders. The old user manager and bus checks were
  reproduced with `tempest session check`. The host policy, login, Hyprland
  configuration and game files were left untouched. Physical reboot,
  real updater timing, live account migration and gaming still require testing
  with the new packages installed.

For earlier workflow coverage see [the previous validation report](HISTORY.md).
