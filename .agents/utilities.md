# Utilities

`tempest-selinux-utils` owns SELinux management for the system. Keep the CLI useful
on a headless machine. The policy package is an optional dependency. Several
operations still require its types, identities or booleans. Distinguish those
requirements from the availability of SELinux itself.

## Trace a command

Start in [cli/main.zig](../tempest-selinux-utils/cli/main.zig). `run` dispatches
arguments, `main` reports failures and returns 1. Update usage, validation, behavior
and examples together. Check missing, repeated and conflicting options, including
an unknown argument after an otherwise valid command.

- Text `status` runs `sestatus`. The versioned JSON view reads libselinux
  directly and includes the active booleans, configured mode and store.
  `cli/settings.c` owns the shared TEMPEST catalog and short names.
  Keep missing, unreadable and disabled values distinct. An older module must
  leave the other results usable.
- `policy sync` delegates to the [policy package helper](packaging.md). Apply
  takes the profile lock and refuses to race a pending trial. Keep a policy
  reload separate from a profile repair.
- `session check` and `profile` concern different moments in a [login](logins.md).
- `runtime` separates fixed NVIDIA nodes from the desktop [label scan](labels.md).
  The continuous watcher is an explicit request to make changes.
- `build.zig` wires the Zig CLI to `cli/linux.c` and libselinux. Follow the actual
  build definition and `PKGBUILD` for toolchain constraints. Keep both consumers
  of the C ABI in sync, including sentinel termination, ownership and errors.

## Actions and credentials

Writes apply by default. Keep `--dry-run` side-effect free and test each
path before adding examples. `--apply` remains a compatibility alias for
existing scripts and the private recovery unit. Never pass the public CLI
flags directly to the private sync helper.

Validate arguments before invoking `admin`. Use fixed doas or sudo paths
and the installed `/usr/bin/setempest`. A rejected request must never retry
with the other tool. Test elevation using the substituted fixture only.

The manager consumes `status --json` schema 1. Treat `unknown`, `missing`,
`unreadable` and `off` separately. The optional `--saved` read calls
`/usr/lib/tempest/read-booleans`. That root-only program accepts no arguments,
uses libsemanage and has an exact `semanage_exec_t` path in patch 0012.
A failed read blocks persistent writes. Keep the active and saved expectations
independent. Verify both after a persistent update and only the active value
after a runtime change. Pending kernel values cannot establish persistence.

## Design a system operation

1. Name the authority for each value. The running kernel, a selected store,
   persistent configuration and an individual session can all disagree. Return
   the source with the result. Keep an unreadable value distinct from false.
2. Identify the capability required. For a boolean, distinguish missing, disabled
   and inaccessible. An unsupported TEMPEST feature should leave unrelated
   inspection available. Never infer the loaded policy from package presence.
3. Separate discovery, validation and the proposed change from execution. Show the
   affected object, previous value, desired value, persistence and recovery action.
   A preview may still require permission to inspect protected state.
4. Bind approval to the reviewed target and values. Recheck mutable inputs before
   writing. If state changed, produce a fresh proposal. Re-read the authoritative
   value after success and distinguish partial application from a failed first step.
5. Keep decision logic independent of both CLI formatting and the [manager](manager.md).
   Test structured outcomes and errors. A translated or reformatted message should
   never change which action a client takes.

## Process boundary

`command` and `capture` call `invoke` with an argument vector and bounded output.
Use absolute executables and separate arguments. Keep user input out of shell
source. Reject option-shaped identifiers where the called tool would parse them
as flags. Exercise malformed, missing and overlong responses.

Keep desktop operations under the caller's identity. Isolate administrative work
to the operation that requires it. Do not retry a failed scan as root. Never
quietly switch enforcement, rewrite configuration or restart a login to make a
diagnostic succeed. Return enough detail for a person to choose the next step.
