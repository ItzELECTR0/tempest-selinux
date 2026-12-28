# Policy research

The first question is whether a whole workflow works under enforcement. The second is
which permissions make that possible. A broad rule can be a useful experiment even
when we expect to replace it. A quiet audit log alone answers neither question.

## Start with the failing operation

1. Identify a repeatable action and its visible success condition. Record the boot,
   time window, launch path, effective domain, enforcement state at the time and
   relevant application and policy versions. Include a working control if available.
2. Correlate kernel AVCs, userspace denials and application logs by time and audit
   serial. Use the journal when auditd has no log. Keep the source and target
   contexts including categories, class, permission, executable, path and permissive
   flag. Preserve the first failure separately from follow-on crashes.
3. Distinguish the loaded policy from the configured store and the package on disk.
   Check active booleans, local module priorities, process contexts and actual versus
   expected labels. A stale user manager can outlive a login change. A replaced inode
   can lose its old label while its pathname stays identical.
4. Explain the decision against the compiled policy. Check transitions, conditional
   rules, roles and MCS constraints as appropriate. Also look for ordinary file
   permissions, mount options and application failures. An AVC in permissive mode shows
   a check occurred. Establish causality separately.

Keep raw logs, personal paths and account data out of fixtures. Retain the distinctions
that matter, such as two different category sets or a space in a runner path.

## Choose a useful scope

Group cases by what performs the operation, what object it needs and how that object
gets there. For example, two Proton games failing in different engines may share a
loader, runtime library or prefix creation problem. Compare a native game, a bundled
loader, a system Wine install and a replacement runner. Follow the actual process
transition and label before changing permissions. A game ID makes a useful test input
but a poor policy boundary.

For each proposed grant, identify every domain and target reached after interface
and attribute expansion. Say which broader cases are deliberate, what remains denied,
which switch or revert removes the access, and what evidence would justify a narrower
scope. Put the durable reason next to the owning rule or test. Never turn a collection
of unrelated AVCs directly into policy or hide unexplained failures with `dontaudit`.

## Decide when to tighten

- Establish a working baseline across the affected workflows. Include startup, normal
  use, updates and a fresh session where relevant. Check the [test scope](testing.md).
- Change one dimension at a time, such as the target type, creator set, permissions
  or default value. Review the compiled difference, including lost transitions.
- Repeat the positive cases under enforcement and prove an unrelated case stays
  outside the grant. For an isolation change, exercise the boundary itself.
- If evidence is incomplete, say what remains uncertain. Keep a reproducible case
  for the next investigation. Do not silently drop compatibility to improve a count.

A useful report names the symptom, observed mechanism, proposed scope, control,
tested environment, remaining uncertainty and recovery path. Keep future research
questions separate from [validation results](../docs/VALIDATION.md).
