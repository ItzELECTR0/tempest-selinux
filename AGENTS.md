# TEMPEST

TEMPEST is a monorepo for SELinux on Arch Linux. The experimental policy lives in
`tempest-selinux-policy/`. The standalone `setempest` CLI lives in `tempest-selinux-utils/`.
The Qt Quick frontend in `tempest-selinux-manager/` depends on the utilities.
The `tempest-selinux/` metapackage pulls in all three components. Release scripts
live in `release/`.

Read the relevant topics before editing and follow applicable global instructions.
Keep the project name uppercase and package, command and store names lowercase.

- Establish real workflow coverage first. Broad research rules are intentional. Narrow them
  when we understand who depends on them and can test both sides of the change.
- Treat the running machine as someone's working desktop. Keep testing isolated by default.
  Never infer permission to change live policy, logins, boot files or labels from a build request.
- Keep working guidance here, user procedures in the [README](README.md) and its linked guides,
  and test evidence in [validation](docs/VALIDATION.md).

## Read when relevant

- [Research](.agents/research.md) for denials, access proposals and rule tightening.
- [Policy](.agents/policy.md) for module, patch, refpolicy pin or compiled policy changes.
- [Labels](.agents/labels.md) for runtime discovery, file contexts, watcher or GPU changes.
- [Logins](.agents/logins.md) for profiles, sessions, confinement and rootless Podman.
- [Utilities](.agents/utilities.md) when changing the CLI or exposing system operations to clients.
- [Manager](.agents/manager.md) when designing the Qt editor or its interface to the utilities.
- [Packaging](.agents/packaging.md) for Arch recipes, source manifests, upgrades and activation.
- [Testing](.agents/testing.md) when selecting checks, building artifacts or reporting evidence.
