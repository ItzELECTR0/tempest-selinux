# Using TEMPEST 0.0.1

**Commands now apply changes by default.** Add `--dry-run` to scripts that
only inspect labels, sync plans or login changes. The old `--apply` spelling
still works. Login changes default to a [15-minute trial](#login-profiles).

Launch `setempest-manager` from a terminal or open TEMPEST in the app menu.
Select **Booleans**, search by name or purpose and choose On or Off.
**Load saved values** reads the configured store. Review both values before
saving, or select **Runtime only**. The manager uses the desktop
[polkit agent](https://polkit.pages.freedesktop.org/polkit/pkexec.1.html)
for administrative actions. Start it as your normal desktop user.

The sidebar and Overview check the live enforcement mode every two seconds
while the window is visible. Use **Refresh** for the full status, including
the configured boot mode and active booleans.

Open **Session** to check your running desktop, user services and message
bus without administrator access. **Check again** repeats those checks.
Inactive audio can mean that nothing is playing. If services have a different
profile, save your work and restart to get a fresh user manager.

Use **File labels** to check games or graphics devices before repairing them.
Selecting a specific Wine runner limits the manual check or repair to that
folder. Under **Background monitoring**, **Start** and **Stop** control the
current session. **Enable** and **Disable** control startup at future logins.
The [user service](#automatic-runtime-labels) watches standard Steam and Wine
folders and keeps running after you close TEMPEST. Use **Refresh** to see
changes made in a terminal.

**Policy sync** has a separate preview and asks for approval before reloading
the policy.

In a terminal, start with these checks.

```powershell
setempest status
setempest verify
setempest bool list
setempest bool list --all
setempest bool user_wayland --saved
setempest bool ssh_unconfined on --dry-run
setempest labels --dry-run
```

Short names work for the bundled TEMPEST settings. Full policy names work too.
The following examples **change system-wide settings**. Check
[admin access](USER-T.md#administration-from-user_t) before enabling it.

```powershell
setempest bool user_admin on
setempest bool tempest_user_admin off
setempest bool ssh_unconfined on --runtime
```

Boolean writes persist across reboot by default. A reload can reset runtime
changes. `setempest status --saved` compares active and saved values.
Use `setempest status --json` for scripts.

Prebuilt repository packages support [installed file verification](REPOSITORY.md#check-installed-files).
The manager checks them on Overview. A source build needs no key and skips
the automatic check.

The installed CLI requests doas when available, otherwise sudo. A rejected
request ends the operation. Set `$env:TEMPEST_SU = "sudo"` in PowerShell
or `export TEMPEST_SU=sudo` in Bash to select sudo explicitly. The other
accepted value is `doas`. Reading the protected store can require authorization
even for a dry run. Run session checks, Steam and Wine repairs as yourself.

## Manager appearance

Open **Options** to switch between System, Light and Dark. System follows
the desktop and falls back to dark. Choose an accent swatch or use **+**
for a color picker and six-digit hex input. The System accent appears when
the desktop shares one. Material defaults to white in dark mode and black
in light mode. The in-app shields and Overview banner follow the accent.
Changes apply immediately and save for your account.

To try a custom theme, click **Open themes folder** and save a file like
`Midnight.json` there. Select it in Options and choose the Default accent
to use its primary color. Edits reload while the manager is open.

```json
{
  "radius": 14,
  "colors": { "primary": "#8ecfd4" },
  "dark": { "surface": "#101820", "on_surface": "#dfe8f0" },
  "light": { "surface": "#f0f4f8", "on_surface": "#1b2421" }
}
```

Set `"base": "dark"` or `"base": "light"` to lock a theme to one mode.
By default, the manager reads `~/.config/TEMPEST/themes/` and saves
preferences in `~/.config/TEMPEST/TEMPEST.conf`. Both follow `XDG_CONFIG_HOME`.

## Build locally

From the repository root, initialize the pinned submodule and build as a regular
user with the Arch SELinux toolchain and Zig installed. Development used Zig
0.18.0-dev.2036 and Qt 6.12.1. Package recipes list the dependencies. Each recipe uses checked
sources in this checkout, so keep its project directory with its PKGBUILD.

```bash
git submodule update --init
./build-all.sh
```

By default, the script builds and checks all four packages without installing
them. It replaces the TEMPEST archives in `dist/` only after all four builds
succeed.
It also clears TEMPEST archives left in the package directories by `makepkg`.
Move any archives you want for rollback to a separate directory first.

The `tempest-selinux` metapackage depends on the policy, utilities and manager.
See [repository setup](REPOSITORY.md) for prebuilt packages or the AUR.

Run `./build-all.sh --install` (or `./build-all.sh -i`) to install all four
packages together after a successful build. The script prefers `paru -U`,
then `yay -U`, then `doas pacman -U` or `sudo pacman -U`.

Build trees and caches are temporary. A successful run also clears the packages'
old `src/`, `pkg/`, `.zig-cache/` and `zig-out/` directories and the manager's
`build/` directory.

For development, `make policy`, `make utils`, `make manager` and `make meta` build individual
packages. Run the full local test suite separately.

```bash
make test
```

## Upgrade from selinux-policy-tempest-git

Use the [migration guide](SETUP.md) first for backups or an initial policy
switch. For an existing TEMPEST installation, keep an administrator console open,
stop games and close the launchers. Check for temporary boolean settings you
depend on. From the project root in PowerShell, install the three components
and metapackage together. For a CLI-only system, omit the manager and metapackage.

```powershell
sestatus
getsebool tempest_ssh_unconfined tempest_user_podman dbus_broker_system_bus
sudo pacman -U ./dist/tempest-selinux-policy-0.0.1-20261020-any.pkg.tar.zst ./dist/tempest-selinux-utils-0.0.1-1-x86_64.pkg.tar.zst ./dist/tempest-selinux-manager-0.0.1-1-x86_64.pkg.tar.zst ./dist/tempest-selinux-0.0.1-1-any.pkg.tar.zst
setempest status
sudo semodule -s tempest -lfull | Select-String ' tempest '
setempest session check
setempest labels --dry-run
```

Accept replacement of the legacy package. Check pacman's scriptlet output.
On an active TEMPEST installation, the package repairs labels in the TEMPEST
store and configuration directories before importing the modules. It installs
the packaged modules at priority 100 in one transaction, preserves higher
priorities and login mappings, then checks the reloaded policy. It updates the
labels on sudo, doas, the doas runtime directory, the saved boolean reader
and the private trial state when present.
On another policy or with SELinux disabled, it builds the store offline.

### If desktop authentication fails

Stop after a failed prompt. Repeated polkit failures can also lock you out of
doas and sudo. Keep your session open and check `faillock`. If you're locked
out, wait for the configured timeout before trying again.

After updating the TEMPEST policy, check the loaded rule in a terminal.

```powershell
sesearch -A -s policykit_auth_t -t chkpwd_t -c process2 -p nnp_transition
```

If there's no `allow` rule, check the upgrade below before authenticating.
Otherwise, try **Booleans** > **Load saved values** once. It changes no settings.

### Recover a failed policy upgrade

Pacman can finish replacing files even when the module transaction fails.
Check `setempest status` and `/var/log/pacman.log`. A missing setting can indicate
an older running module. An existing setting showing `off` is a valid value.
If `semanage` cannot open the store under enforcement, check its labels first.

From an independent administrator account, preview the repair with both
current packages installed. Keep the existing login until the checks pass.

```powershell
setempest policy sync --dry-run
```

The preview covers current store and configuration labels under
`/var/lib/selinux/tempest` and `/etc/selinux/tempest`. Only the live reload
can supply new defaults for the tools and trial state above.
For example, the `active` directory needs `semanage_store_t`. The preview
uses [restorecon](https://man7.org/linux/man-pages/man8/restorecon.8.html)
without writing labels. Applying also imports all installed modules and
[reloads the policy](https://man7.org/linux/man-pages/man8/semodule.8.html).
A reload can reset temporary booleans. Save the settings you depend on first.

```powershell
setempest policy sync
setempest status
sudo setempest profile list
```

The CLI refuses to apply a sync during a pending profile trial. It leaves
enforcement and login mappings alone. If a setting is still missing, inspect
`sudo semodule -s tempest -lfull` for disabled modules and higher priorities.
Reloading alone cannot import a module that never reached the store.

## Automatic runtime labels

`setempest watch` runs as the desktop user in `unconfined_t`. On startup it checks
known runtime locations and repairs mismatches. It then uses
[inotify](https://man7.org/linux/man-pages/man7/inotify.7.html) to detect new
prefixes, replacement files and entire runner directories moved into place by
updaters such as ProtonPlus. It watches parent directories before scanning
children, coalesces events and skips unchanged runtime directories. A queue
overflow triggers a full reconciliation. It never needs a privileged daemon.

The utils package installs an opt-in systemd user service. Run these commands
as your desktop user. The watcher stays active when you close the manager or
terminal and follows the lifetime of your systemd user manager.

| Goal | Command |
| --- | --- |
| Check current and login settings | `setempest watch status` |
| Start or stop now without changing future logins | `setempest watch start` or `setempest watch stop` |
| Change future logins only | `setempest watch enable` or `setempest watch disable` |
| Start now and on future logins | `setempest watch enable --now` |
| Stop now and turn off login startup | `setempest watch disable --now` |

Add `--dry-run` to preview a change. If a combined action fails, check both
settings. The login setting may have changed even if startup failed. You can
also manage the same service with systemd and inspect its logs.

```bash
systemctl --user enable --now tempest-watch.service
systemctl --user status tempest-watch.service
journalctl --user -u tempest-watch.service
systemctl --user disable --now tempest-watch.service
```

On upgrade the package removes its old XDG autostart entry. End any running
foreground or autostart watcher and remove any manual startup command (including
Hyprland startup entries) before starting the service to avoid duplicate scans.
You can still run `setempest watch` directly for a foreground session.

Wait for the first scan to finish before launching a game. If a launcher replaces
files and immediately executes them, a race is possible. Retry after the watcher
reports the update. A missed update is picked up on its next start.

Use `setempest labels --dry-run`, `setempest labels steam --dry-run` or
`setempest labels wine --dry-run` for a preview. Remove `--dry-run` to repair. The scanner checks known
Steam runtime files, graphics files in numeric Steam prefixes and Wine loaders
in Steam, Heroic, Bottles, Lutris and UMU layouts. It skips symbolic links,
multiply linked files and objects owned by someone else. It checks the policy
default before changing a type and preserves SELinux identity, role and MCS
range. It never recursively relabels games or prefixes.

For custom runners use a separate invocation, replacing the example with an
absolute directory that contains `bin`, `dist/bin` or `files/bin`.

```powershell
setempest labels wine --dry-run --runner "$HOME/Runners/My Wine"
setempest watch --runner "$HOME/Runners/My Wine"
```

Repeat `--runner` to select more directories. Explicit mode checks only these
runners, including replacements under the same parent. It overrides the default
type for eligible Wine executables there. Only select runners you trust.
System Wine already uses `wine_exec_t`.

## NVIDIA

The kernel policy assigns `xserver_misc_device_t` at creation to the named
character devices created by supported boot, display and desktop domains.
A [tmpfiles rule](https://man7.org/linux/man-pages/man5/tmpfiles.d.5.html)
also restores the labels on nodes created early. It covers `nvidia0` through
`nvidia7`, `nvidiactl`, `nvidia-modeset`, `nvidia-uvm` and `nvidia-uvm-tools`.
It does not grant applications access to generic `device_t` nodes. Inspect once
after installation and repair existing mismatches if needed.

```powershell
setempest labels nvidia --dry-run
setempest labels nvidia
setempest session check
```

## Login profiles

In the manager, open **My login** and choose **Load saved profile**.
Authorization lets TEMPEST read your account's saved mapping and check for
a pending trial. The current session can differ from the next login.
An inherited mapping follows system defaults and group rules.

Choose **Unconfined** or **Confined**, then **15-minute trial** or
**Permanent**. Use **Check readiness** to preview without changing anything.
Review the account, identity, range and recovery choice before applying.
For a pending trial, reopen **My login** and load the profile to confirm,
roll back or keep a desktop profile permanently. Use the CLI for another
account or the specialized Podman profile.

Hyprland support is on by default. Confined administration through sudo and
doas is a separate, system-wide opt-in. Read the
[scope and checks](USER-T.md#administration-from-user_t) before enabling it.

Install both rebuilt packages. Keep an independent administrator account open
and [try a disposable login](USER-T.md#try-a-separate-login-first) before
moving your main account. Preview the change, then start a **15-minute trial**.

```powershell
setempest profile set tempest-test user --dry-run
setempest profile set tempest-test user
sudo setempest profile status
```

Sign in afresh as the test user. Check a TTY, graphical login and the session
command below. A lingering user manager may need a reboot. The timer starts
a fresh 15 minutes each time it activates at boot.

| Profile      | SELinux user       | Session check after a fresh login    |
|--------------|--------------------|--------------------------------------|
| `unconfined` | `unconfined_u`     | `setempest session check`            |
| `user`       | `user_u`           | `setempest session check --confined` |
| `podman`     | `tempest_podman_u` | `setempest session check --podman`   |

If the new login works, run `sudo setempest profile confirm tempest-test` from
the administrator account while the test session is open. If it fails, leave
the machine running and let the timer restore the previous mapping, or run
`setempest profile rollback tempest-test` immediately. Start a fresh
session and user manager after rollback. See the
[trial guide](USER-T.md#guarded-profile-changes) for recovery limits and label repairs.

### Switch permanently

To return to a known working profile, run these from a working administrator
account. Replace `LOGIN` with the affected user's Linux login name.

```bash
setempest profile status
setempest profile set LOGIN unconfined --permanent --dry-run
setempest profile set LOGIN unconfined --permanent
```

**There is no timed recovery with `--permanent`.** Keep a separate administrator
login available. TEMPEST runs its readiness checks and verifies the mapping.
Start a fresh login and user manager to use it. No confirmation is needed.
If the same login is already trying that exact profile, this keeps it and
cancels automatic rollback. Resolve any other pending trial first.

### Results for clients

`setempest status --json` advertises `tools: 1` for clients that need structured
tool results. Append `--json` as the last argument to `session check --auto`,
`labels`, `policy sync` or profile edits. Read the exit status and the schema 1
object on stdout. Errors can include a `failure` code or individual check
results. Diagnostics stay on stderr.

The `watchService: 1` capability adds `watch status --json` and JSON replies
for service changes. Pass the observed `active` and `startup` strings as
`--expect ACTIVE STARTUP` before `--json` to reject a stale review. Even on
failure a reply can include the latest observed state.

`setempest profile inspect LOGIN --json` requires administrator access. It
reports the UID, explicit `tempest` mapping (null means inherited), pending
trial target (`none` or `other` when applicable) and prior mapping for that trial.
Pass its `expect` value as one argument to `--expect` on a profile edit to reject
a stale review. Successful edits return the updated state with `--json`.

## Development

- The policy recipe exports the submodule commit to a private build tree, applies
  `patches/` in order and installs `module/tempest.{te,if,fc}` there before
  compiling modular Arch MCS policy. It leaves the submodule clean. Patch numbers
  retain historical identifiers. The old desktop, Steam, Wine and mkinitcpio
  patches now live in that module.
- For an upstream update, review the new commit and patches, update the gitlink,
  `_revision` and the upstream commit date in `pkgrel`. Validate before shipping.
- For policy source edits, run `sha256sum module/tempest.* patches/*.patch tests/check-policy.c > sources.sha256`
  in the policy directory. For utility edits, run `sha256sum cli/* > sources.sha256`
  in the utils directory. For manager edits, run
  `sha256sum core/src/* app/* ui/* data/* tests/* > sources.sha256` in its directory.
  Then run `updpkgsums` in the affected package directory.
- See [test results](VALIDATION.md) and [legacy package history](HISTORY.md).
