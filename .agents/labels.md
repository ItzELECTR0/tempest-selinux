# Label ownership and replacement

A default path context, the label on an existing inode and the label assigned
at creation are separate facts. Test all three. Moving a staged directory into
place can bring in an entire tree of existing inodes. A creation rule at the
destination alone cannot address that case.

## Follow one runtime object

1. Look up the path in [tempest.fc](../tempest-selinux-policy/module/tempest.fc)
   and the generated file contexts. Check the real object class, home layout,
   local overrides and actual context. A matching regular expression in the
   source does not establish which default wins.
2. Trace the creator, parent type and basename through
   [tempest.te](../tempest-selinux-policy/module/tempest.te).
   For example, the named graphics transitions need a `tempest_proton_system_t`
   parent. Check the parent before investigating a new `dxgi.dll`.
3. Follow `Scan.run`, `walk` and `Kind.label` in
   [labels.zig](../tempest-selinux-utils/cli/labels.zig). These select known
   runner roots, runtime files, numeric Steam prefixes and a small set of graphics
   objects. Keep traversal directed. Adding an installer layout should not trigger
   recursive scans of a home, game library or Windows prefix.
4. Check the exact file and nearby controls through the [package tests](testing.md).
   Cover a valid loader, an adjacent tool such as `winecfg`, and an unrelated
   executable with the same basename elsewhere.

`labels all` covers Wine and Steam. Explicit `--runner` paths replace automatic
discovery for that invocation. They opt into custom loader handling without
requiring a matching policy path default. Preserve absolute path validation and
the restriction to eligible loaders. Keep system Wine under its own policy.

## Preserve the filesystem boundary

[linux.c](../tempest-selinux-utils/cli/linux.c) uses `openat2` with symlink
resolution disabled. `check_inode` pins the object with `O_PATH` and operates
through `/proc/self/fd`. Keep checks and changes on that same object. Reject
foreign ownership, special files, multiply linked regular files and loaders
without an execute bit. An explicitly selected directory does not waive these checks.

For normal repairs, require the policy default to agree with the requested type
before changing it. Preserve the existing SELinux user, role and MCS range.
Keep absent or ineligible, already current, would change or changed, and failed
outcomes distinguishable. Verify a second scan finds no pending repairs.

## Exercise update races

`watch` runs as a non-root `unconfined_t` desktop process. Keep the initial scan
and event-driven scans on the same reconciliation path. Install parent watches
before descending. Retain the parent when a watched child moves away. The C
monitor coalesces events for 300 ms and treats queue overflow as requiring a
full scan. Events are hints to recheck the filesystem.

Exercise an update staged outside the watched tree, a whole-directory swap under
the same name, a write followed by chmod, and a fresh prefix. Check that repair
events settle. Record any interval in which a launcher can race the repair.
The [autostart instructions](../docs/USAGE.md#automatic-runtime-labels) cover XDG
and Hyprland. Keep user startup files outside project edits.

## NVIDIA nodes

The policy's `tempest_gpu_creator` name transitions cover late character device
creation. `tempest-nvidia.conf` uses tmpfiles `z` for existing early nodes.
Neither mechanism is the user watcher. The CLI's `gpu` checks fixed paths and
uses administrative `restorecon` only on explicit apply.

Keep names consistent across transitions, file defaults, tmpfiles, CLI and
recipe assertions. Check an early node, a recreated node and an unrelated
control name. Label assignment and access to the resulting device need separate
review. A synthetic node test cannot establish physical driver startup behavior.
