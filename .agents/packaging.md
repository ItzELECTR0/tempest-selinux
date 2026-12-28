# Arch packaging and activation

Read the root [Makefile](../Makefile) and the affected recipe. The
[policy](../tempest-selinux-policy/PKGBUILD),
[utilities](../tempest-selinux-utils/PKGBUILD) and
[manager](../tempest-selinux-manager/PKGBUILD) recipes each consume files
from their checkout. The policy also needs its initialized submodule.
Copying just a recipe and `.SRCINFO` loses those inputs.

## Keep the input chain intact

1. Trace changed files through `source`, `prepare()`, `build()`, `check()` and
   `package()`. Check the [policy series](policy.md) or the CLI copy list
   when adding a file. A checksum alone cannot include a file in a build.
2. Follow the [manifest commands](../docs/USAGE.md#development) in the affected
   package directory. The recipe checks the manifest and the manifest checks
   nested files. Review expanded globs for stray editor files. Update both
   layers when necessary. Verify `sha256sum --strict -c sources.sha256`.
3. Refresh `makepkg --printsrcinfo > .SRCINFO` after recipe metadata changes.
   Inspect the diff, including dependency direction, checksums and install
   script name. Version changes belong to the maintainer. Flag the upstream
   date coupling when proposing a policy pin update.
4. Inspect the built archive with `pacman -Qip` and `pacman -Qlp`. Confirm the
   payload and install hooks match the changed behavior. A package build
   does not exercise pacman's install or upgrade hooks.

## Trace policy activation

[The install script](../tempest-selinux-policy/tempest-selinux-policy.install)
uses the same refresh path for installation and upgrade. Replacing the legacy
package name can enter through installation. Test both entry points.
The policy package owns [policy-sync](../tempest-selinux-policy/policy-sync).
Pacman invokes it with `--package` and the CLI uses `--preview` or `--apply`.
Keep the installer independent of the optional CLI.

- Before a live transaction, restore types under `/var/lib/selinux/tempest`
  and `/etc/selinux/tempest`. Ignore cached digests and stay on each filesystem.
  An offline edit can leave `active` unlabeled. The normal pacman file hook
  misses generated store entries and runs after the scriptlet. Never grant
  `semanage_t` general access to `unlabeled_t` to work around that.
- Require a nonempty `tempest.pp`. Install the packaged `.pp` set from
  `/usr/share/selinux/tempest/` in one `semodule -s tempest -n -X 100 -i`
  transaction. A failed transaction stops before reload. Higher-priority
  overrides may still select different code. Inspect effective modules when
  package contents and running behavior disagree.
- Copy `/etc/selinux/config.tempest` only if `/etc/selinux/config` is absent
  and is not a symlink. An existing configuration remains administrator-owned.
- Reload with `semodule -s tempest -R` only when SELinux is enabled, the
  configured type is `tempest` and the live boolean directory contains
  `tempest_unconfined_execmem` or `tempest_mkinitcpio`. This is a guard
  against switching another running policy. Renaming a marker requires
  checking an upgrade from a policy that still exposes the old names. Check again before
  reloading. Check for both `tempest_user_wayland` and `tempest_user_admin`
  to cover the local module and the patched user role. Their values remain
  administrator choices. Only after reload can restorecon apply the new
  defaults to the privilege tools, saved boolean reader and private trial state. Keep those
  path substitutions in the upgrade fixture so tests stay off the host.
- A skipped reload leaves a built store. A failed reload after a successful
  transaction leaves the store updated and live state unverified. Report
  those outcomes separately. Check nonpersistent boolean settings after a
  successful reload. Removal retains the store and local configuration.

Use the [upgrade fixture and guest checks](testing.md). Never source the
unmodified scriptlet into a host shell to simulate an upgrade.
