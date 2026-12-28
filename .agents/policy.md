# Policy source and review

Paths here are relative to [tempest-selinux-policy](../tempest-selinux-policy/).
Read the pinned [upstream instructions](../tempest-selinux-policy/refpolicy/AGENTS.md)
for reference policy work. Follow their applicable interface, constraint, semantic review
and validation guidance. Use the pinned definitions to resolve macros.

## Find the owner

- `module/tempest.te` owns local declarations, tunables and rules. `tempest.fc` owns
  their path defaults. `tempest.if` is the public interface file. Add an interface
  when another module needs a supported operation. Check existing interfaces first.
- `patches/` holds changes that belong inside the Arch policy sources, including
  login identities, role integration and behavior inside existing modules. Read
  `_patches` in `PKGBUILD` for the actual series. Numbering has gaps. A patch file
  on disk alone does not enter the build.
- The [label guide](labels.md) covers object creation and replacement. The
  [login guide](logins.md) covers the effects of mapping a user. Keep package
  activation in the [scriptlet](packaging.md).

## Work against the exact base

Check `git submodule status -- refpolicy` and `git -C refpolicy status --short`.
The gitlink, checked-out HEAD and `_revision` must agree. Initialize a missing
checkout before reading it. Preserve any local work. An upstream update is a
deliberate pin change. Inspect its diff, recheck each downstream change and
remove patches whose behavior upstream now supplies.

`prepare()` archives the pinned commit into a private tree, applies the series in
order with `git apply --whitespace=error`, copies the module into `policy/modules/apps/`
and runs `conf`. Uncommitted edits inside the submodule cannot affect that archive.
Develop a patch against a disposable copy with its predecessors applied. Keep the
diff relative to the upstream root. Replay the entire series from clean inputs.
Never make a fix solely in `src/tree` or a generated policy file.

## Review what compiles

The recipe's `_make_policy` sets the build options. Preserve modular Arch MCS with
1024 categories. A default upstream build can generate different rules. Review
optional dependencies with the provider present and absent. Keep provider-specific
requirements inside their optional block and inspect both sides of tunables.

For example, the Wine loader transition depends on the unconfined and Wine domains.
Review the entrypoint, transition and process permissions together. A user-writable
loader must stay outside the system `exec_type` set. A general executable type would
also affect consumers outside Wine.

For mkinitcpio, read `10-tempest.conf` alongside the `tempest_mkinitcpio` rules.
Trace how a private build tree gets its labels, which ancestors `kmod_t` traverses,
and where depmod writes indexes. Include an unrelated temporary tree as a control.
Testing the build need not update a boot entry.

Refresh [package inputs](packaging.md), then exercise the [compiled checks](testing.md).
A change to a type, boolean or interface also needs a search for consumers in the
CLI, upgrade script, tests and user instructions.
