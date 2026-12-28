# Manager

[The manager](../tempest-selinux-manager/) is the Qt Quick frontend for
[utilities](utilities.md). Keep Qt, graphical authorization and application
metadata in the manager package. The CLI works over a terminal without it.

## Editor and authorization

- `core/src/core.zig` validates an action and freezes the argument vector,
  review requirement and authorization choice. The nested path keeps sources
  outside makepkg's disposable `src/`. `core.h` and Zig share an internal C ABI.
  Keep the fixed bounds and field order identical. The GUI thread owns the
  editor. A failed operation leaves its draft available for a fresh review.
- `app/bridge.cpp` drives asynchronous QProcess instances. Keep the desktop
  unprivileged. The bridge only executes the installed CLI. Each administrative
  call uses `pkexec --disable-internal-agent` and the desktop agent.
  Never pass user text to a shell, prompt for a password in QML or elevate the
  watcher. Preserve the user's context when loading the saved values as root.
- `ui/` shows the CLI's settings and an explicit review for writes. Keep the
  session check profile independent of the proposed login. Hold selection and
  navigation steady during requests. A cancelled review must issue no command.
  An older or incompatible CLI disables editing. Keep CLI diagnostics plain text.

## Appearance

Keep Options available with an incompatible CLI. Appearance belongs to
`app/themesource.cpp` and needs no CLI action or authentication. The four
QSettings keys are `theme`, `mode`, `accent` and `customAccent`. See the
[theme example](../docs/USAGE.md#manager-appearance) for paths and JSON.

Use the local `ui/Theme.qml` singleton for semantic colors, selection and
radii. Include `ui/qmldir` in both Qt resources and the package copy list.
The Qt style stays Basic. The launcher SVG keeps its own colors. Both
in-app shields use `Shield.qml` and the primary/on-primary color pair.
Keep the sidebar status dot and warning text independent of accents.

Check the portal's initial ReadOne replies and subsequent SettingChanged
signals on a private session bus. Verify unavailable settings, a fixed base,
atomic theme replacement and a restart with a temporary XDG config home.
Keep the saved mode intact while the current theme overrides it.

## Integration

Use the versioned `setempest status --json` snapshot. The subprocess boundary
keeps packaging independent and lets a single reviewed operation run with
different privileges. Exit status drives results for the other commands.
Never parse human diagnostics to decide whether to mutate state.

The status snapshot seeds `backend.mode`. A visible window polls only
`security_getenforce()` every two seconds. Bind live indicators to that
property and keep `snapshot.configured` for the boot mode. A separate
`modeChanged` signal keeps polling independent of pending reviews, saved
booleans and CLI output. Test mode changes with a substitute reader.

Run `make test` from the project root. CTest builds a separate bridge with
both executables bound to `tests/mock`. For a private display build, pass
absolute paths to CMake as `TEMPEST_TEST_CLI` and `TEMPEST_TEST_AUTH`. That
configuration disables installation. Keep authentication fake for GUI tests
unless using an isolated system with an actual test agent.

## Review a change end to end

For a login edit, fetch the selected store and current mapping through utils.
Represent inheritance explicitly. Keep the draft separate from observed state.
Show the proposed identity, range, affected login, when it takes effect and how
to recover. If a separate switch affects other users, expose that as a separate
decision. A successful write can still leave the running desktop unchanged.

Keep the desktop app unprivileged. Request authorization for the reviewed
operation only. Revalidate at the point of mutation, then query the result.
If another administrator changed the target, invalidate the old preview. If
authorization was denied, retain the draft without claiming it was applied.
If verification failed, show what is known before offering a retry.

Use a fake utilities implementation for editor tests. Exercise missing
capabilities, delayed replies after selection changes, cancellation, a rejected
write, a committed change with failed readback and a fresh launch after an
external CLI edit. Compare each proposal with the CLI for the same input.
