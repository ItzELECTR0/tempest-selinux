# Login mappings and running sessions

Use [USER-T.md](../docs/USER-T.md) for the actual migration, relabel review,
disposable login, Podman checks and recovery. Keep those instructions there.
The CLI's `profiles` table in [main.zig](../tempest-selinux-utils/cli/main.zig)
defines each expected mapping, desktop context and manager context.

## Identify what changed

- A Linux account can inherit a mapping or have its own explicit record.
  `profile list` and `profile set` use the `tempest` store and require an
  administrator, including preview. `lookup` matches an exact login field.
  Absence of an explicit row does not establish the inherited effective identity.
- `profile set` accepts an existing login with UID at least 1000 except 65534.
  Reject group selectors, option-like names and `__default__`. Preserve the
  no-op when user and range already match. Add or modify only that login,
  then read back both fields. Test two names sharing a prefix.
- Record whether a row existed before migration. Restoring inheritance means
  removing the added override. Recreating today's inherited value explicitly
  would change how the account follows later defaults.
- The mapping affects future logins. Existing processes, user services and files
  have separate contexts. Avoid broad forced relabels of home directories.
  Review path defaults, real symlink targets, custom labels and container
  categories before deciding which objects need repair.

## Protect the trial

[profile.zig](../tempest-selinux-utils/cli/profile.zig) owns the transaction.
[profile.c](../tempest-selinux-utils/cli/profile.c) checks actual login context
selection and raw access vectors against the loaded policy. Checking a raw decision
also catches an enforcing failure while the machine is permissive. Inspect both
the resolved shell and its runtime. Executable memory checks alone missed
CoreCLR's executable mapping of a `user_tmpfs_t` memfd.

Keep repairs explicit and confined to known system paths. The current CLI
checks the home directory without writing it. A label repair can persist after
a failed trial. Never promise a filesystem rollback.

- Hold the lock on the private `/var/lib/tempest` directory through every mutation.
  A single pending record stores the login, UID, target and prior explicit row
  or inheritance. Preserve its format across upgrades. Check the existing row
  again immediately before writing. The lock only coordinates TEMPEST processes.
- Save and sync recovery data, then verify the recovery unit is loaded and the
  timer is persistently enabled and waiting. A runtime-only unit cannot recover
  a reboot. Keep the two units packaged together and disabled outside trials.
- Use `semanage login -N` to update mappings without reloading policy.
  Verify both the explicit table and libselinux lookup. On failure, restore
  only if the UID and mapping still match. Leave conflicts visible for review.
- Confirmation is an administrator decision after testing the new login.
  Check logind for a session and read the actual manager context. A lingering
  manager alone cannot establish that the account can log in.
- Clear verified recovery state before disabling the timer. A late recovery
  invocation must be harmless after confirmation. Exercise timer expiry,
  a fresh boot with a pending record and failed writes in isolation.

## Diagnose a mixed session

Check the desktop user's `id -Z` and the MainPID of `user@UID.service`. The
confined desktop uses `user_t` while its manager uses `user_systemd_t`. A
lingering manager can carry an earlier identity across a new login. Inspect
the user bus and the D-Bus and PipeWire service identities before proposing
a socket permission. Keep an independent recovery login available.

`session check` reads the label of `org.freedesktop.systemd1` on the user bus.
This avoids giving the confined user broad access to the manager's proc files.
It compares the full desktop and manager contexts. For the two
user units it compares the SELinux user. Inactive PipeWire produces a warning.
GPU mismatches fail confined checks and warn in the unconfined check. A pass
does not exercise audio playback, game startup, SSH or container isolation.

## Preserve the Podman distinction

The ordinary `user` profile uses `user_u` at `s0`. The `podman` profile gives
`tempest_podman_u` the category range `s0-s0:c0.c1023` while keeping `user_r`
and `user_t`. Review patch `0006` when changing either side of that contract.

`tempest_user_podman` is a separate policy-wide opt-in. Its conditional rules
can affect other sessions in the same domains. The profile command checks
the active switch before applying a changed Podman mapping. Session checks
verify the Podman and conmon executable labels and remind the administrator
to check the switch. Neither command enables it.

Test the actual rootless launch chain, inherited pipes, user services and
distinct container categories. Check an ordinary confined login with the
switch off and on. A metadata denial for a FIFO alone does not establish
a need for read or write access. Preserve negative tests for cross-category
access even during broad compatibility experiments.

## Separate the desktop from privileged commands

The libseat failure was in `sd_session_is_active`, before DRM allocation.
An existing directory search suppression hid it from kernel AVCs. Keep both
the raw preflight and an enforcing probe against a labeled session file.
Verify the switch with `xserver_allow_dri` off so independent grants do not
mask a regression.

Patch 0011 labels doas for the existing sudo role template. Only the user
caller supplies the optional switch. Test default and enabled transitions,
including a shell, journalctl, semanage and restorecon. Check direct access
from `user_t` stays denied. SELinux sees the launching domain and entry
label. It cannot infer a PAM decision or the requested Unix UID. Exercise
password and cached authorization plus a denied command in an isolated guest.

The named `tempest_profile_state_t` directory lets the command domain use
the same lock and record as the recovery service. Keep ordinary `var_lib_t`
file writes out of this grant. A rollback must work with administration off.

## Desktop authentication

Check the polkit helper unit and PAM stack separately from sudo and doas.
With `NoNewPrivileges=yes`, the normal `unix_chkpwd` transition also needs
`process2 nnp_transition` from `policykit_auth_t` to `chkpwd_t`. Patch 0013
limits this to the helper. A paired `execute_no_trans` denial is the fallback
when the transition fails. Keep it denied. Use a disposable guest account
for positive and negative PAM checks to avoid locking a real login.
