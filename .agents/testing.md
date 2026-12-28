# Choosing checks

Use Bash for the commands below. Run builds at nice 19 and idle I/O priority.
Keep the total build budget within eight threads. Run one
build at a time. Check available CPUs with `taskset -pc "$$"` and constrain the
whole build process tree to an allowed subset when tools auto-detect parallelism.
For example, if CPUs 0 through 3 are allowed, use the following from the root.

```bash
nice -n 19 ionice -c 3 taskset -c 0-3 make test
```

Avoid assuming a top-level make job limit controls nested Zig invocations.
See the [build instructions](../docs/USAGE.md#build-locally) for prerequisites.
Run packaging as a regular user. The root `make policy` and `make utils`
targets use `makepkg -f` and can replace same-named archives under `dist/`.
Preserve any baseline needed for comparison first.

## Local checks

`make test` checks Zig formatting, runs Zig tests, builds the CLI and runs
two shell fixtures. It skips package builds, the real watcher and live policy
changes. For a focused rerun, use the corresponding package directory.

- In `tempest-selinux-utils/` use `zig fmt --check build.zig cli/*.zig`,
  `zig build test -j4` and `zig build -j4`. Check usage and error exits with
  `zig-out/bin/setempest`. The utils package also validates the desktop file.
- `bash tests/profile.sh` in utils compiles a temporary copy under fakeroot.
  Keep the substitutions for system commands, devices, readiness checks and
  the recovery directory effective when moving code. Include inherited and
  explicit mappings, stale manager, administrator drift and timer failure.
  Verify the real timer separately in a guest with a disposable login.
- `bash tests/upgrade.sh` in `tempest-selinux-policy/` redirects absolute paths
  in both the scriptlet and sync helper. Inspect the substitutions before
  testing changes. Include an unlabeled store, an older running module, a
  disabled or shadowed replacement and failures before and after import.

## Manager changes

Run the [editor checks](manager.md#integration) with the matching CLI.
Exercise startup with an older CLI too. Read-only inspection should work
without a polkit prompt. Use a disposable guest for saved boolean tests
with the packaged reader and its normal label. Compare both admin domains
and verify the saved value after a temporary override.

## Policy changes

Build `make policy` after [refreshing sources](packaging.md). The recipe runs
upstream validation and [check-policy.c](../tempest-selinux-policy/tests/check-policy.c)
against the compiled binary. It also checks named device transitions with
`sesearch` and path defaults with `matchpathcon`. Extend the appropriate checks
with a positive and a nearby negative case.

Use explicit paths to saved before and after binaries and the newly generated
file contexts. For example, with those paths set in the environment, run the
following to inspect a device-label change.

```bash
sediff "$before" "$after"
sesearch -T -t device_t -c chr_file "$after"
matchpathcon -m chr_file -n -f "$contexts" /dev/nvidiactl
```

Compare the complete semantic change with the intended change. Include optional
module configurations and the upstream checks applicable to the edit.
Investigate new findings separately from existing [validation results](../docs/VALIDATION.md).
Record incomplete runs, timeouts and skipped checks explicitly.

## Integration checks

- For an offline transaction, stage the packaged configuration and modules in
  a disposable root with its own store. Verify every destination is inside it.
  Use an explicit absolute `semodule --path` root, `--noreload`, store `tempest`
  and priority 100. Verify the resulting binary. Use a disposable guest for
  actual scriptlet activation, an enforcing boot and recovery.
- In an isolated labeled environment with the matching policy loaded, run
  `bash tests/watch.sh` from utils after building. It uses a temporary HOME,
  changes real labels and stops its own watcher. Run as an unconfined desktop
  user. Check the [replacement cases](labels.md) against the packaged binary
  too. An unlabeled filesystem cannot establish watcher correctness.
- For a login change, use the [disposable account procedure](../docs/USER-T.md)
  in a guest with an independent administrator session. For boot work, verify
  the generated image and a bootable fallback before testing restart.

Report which artifact ran, where it ran, the active policy and enforcement
state where applicable, what the control did and what still needs real
hardware or user testing. A successful build alone says nothing about a live
upgrade or a complete game launch.
