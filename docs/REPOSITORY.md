# Install TEMPEST on Arch Linux

Read the [migration guide](SETUP.md) before installing the policy. Its
install hook can reload an active TEMPEST policy. Keep an independent
administrator session open. The policy is experimental on both channels.

| What do I want? | What do I install? |
| --- | --- |
| Everything | `tempest-selinux` |
| The CLI and label watcher | `tempest-selinux-utils` |
| The Qt editor and CLI | `tempest-selinux-manager` |
| Just the policy | `tempest-selinux-policy` |

The repository targets x86_64. It contains these four packages only. You'll
also need the Arch SELinux userspace dependencies. If you haven't set those up,
review the [Arch SELinux guide](https://wiki.archlinux.org/title/SELinux)
and the [AUR build option](#build-from-the-aur) below. A TEMPEST signature
doesn't cover packages from other repositories.

## Trust the release key

Choose Stable for tagged versions or Experimental for builds of `main`.
Both use the same release key. After the first release, download the key
from your chosen channel. In Bash, use `channel=experimental` for Experimental.

```bash
channel=stable
curl -fLSs "https://github.com/ItzELECTR0/tempest-selinux/releases/download/$channel/tempest.asc" -o tempest.asc
gpg --show-keys --with-fingerprint tempest.asc
```

Compare the **full primary fingerprint** with one you obtained independently
from the maintainer. If you can't verify it, stop. The key downloaded from
the release alone cannot establish trust. Use that verified fingerprint in
the following commands. Local signing gives this key trust in pacman's
keyring across repositories.

```bash
read -r -p 'Verified primary fingerprint without spaces: ' fingerprint
sudo pacman-key --add tempest.asc
sudo pacman-key --finger "$fingerprint"
```

Check the fingerprint again before signing.

```bash
sudo pacman-key --lsign-key "$fingerprint"
```

## Choose one channel

Append **one** of these blocks to `/etc/pacman.conf`. Stable tracks version tags.

```ini
[tempest]
SigLevel = Required TrustedOnly
Server = https://github.com/ItzELECTR0/tempest-selinux/releases/download/stable
```

Experimental tracks the main branch.

```ini
[tempest-experimental]
SigLevel = Required TrustedOnly
Server = https://github.com/ItzELECTR0/tempest-selinux/releases/download/experimental
```

Run a full upgrade and install the package you chose. For everything, run

```bash
sudo pacman -Syu tempest-selinux
```

If pacman reports a signature error during an update, wait for the release
to finish and retry. Keep verification enabled. Switching from Experimental
back to Stable may require an explicit downgrade of the individual components.
Check their versions and review the transaction before confirming.

## Check installed files

After installing a prebuilt release, run `setempest verify` as your desktop
user. The manager runs this check on startup and refresh. **Overview** shows
the result, repository, abbreviated commit and expected primary fingerprint.
Choose **Verify again** after a repair. Restart the manager after upgrading.

Each package with installed files carries a signed SHA-256 inventory under
`/usr/share/tempest/signatures/`. The CLI, saved-boolean reader and manager
also have detached OpenPGP signatures there. The verifier checks the signing
key against the primary fingerprint compiled into the CLI, then checks the
repository, commit and contents of the installed files. The manager compares
its own build identity and running executable with the verified result.
Neither check requires a network connection or modifies your keyring.

The CLI always checks the utilities and also checks the manager and policy
when installed. Mixing releases, forks or local packages can prevent a full
verification. A missing file, an unreadable file or a local configuration
edit can also cause a failure. Review the failing path before replacing
anything. If the software itself might have been replaced, check the
packages independently from a trusted system.

This is an integrity check for files listed in the inventories. It depends
on the installed verifier and the original trust decision in pacman. It
doesn't establish the latest release, check live revocation information,
detect extra files, or verify permissions, SELinux labels or the loaded
policy. See the [GnuPG verification model](https://www.gnupg.org/documentation/manuals/gnupg/gpgv.html).

For scripts, `setempest verify --json` returns schema 1. Require both a zero
exit code and `state` equal to `verified`. A local build returns `local` with
exit code zero. A failed deployment check exits nonzero and reports a
`failure` code. A failed check leaves recovery commands available.

## Build from the AUR

After a Stable deployment, review the recipes and their dependencies on the
[AUR](https://aur.archlinux.org/packages?K=tempest-selinux). An AUR helper
such as paru can build them together. Run it as your regular user.

```bash
paru -S tempest-selinux
```

These recipes download checksummed source archives from tagged releases.
The binary repository key signs the prebuilt packages. Your local AUR builds
won't carry that signature. See [usage](USAGE.md) after installation.

## Publish from a fork

Local builds, AUR builds and pull requests need no release key. For a fork
that publishes prebuilt packages, configure the GitHub repository as follows.

1. Set the **repository variable** `SIGNING_FINGERPRINT` to the 40 uppercase
   hexadecimal digits of your OpenPGP primary fingerprint. The build job
   needs this public value before the protected signing job runs. If it was
   previously set only on the signing environment, move it to the repository.
2. Protect the `signing` environment and configure its `SIGNING_SUBKEY`
   and `SIGNING_PASSPHRASE` secrets. Use an armored export with the primary
   secret key omitted and one usable signing subkey. Keep the primary
   secret key offline. The passphrase must be a single nonempty line.
3. Set the fork's repository variable `TEMPEST_PUBLISH` to `true` when ready
   to publish. The upstream repository already enables publishing. Only
   upstream can run the AUR publication job.

The workflow builds Experimental from `main` and Stable from version tags.
The offline signer checks the embedded public identity, signs the final
payloads, rebuilds pacman metadata, then signs the archives and indexes.
Distribute the signed channel packages. The intermediate build artifact
still lacks the signatures. Substitute the fork's owner, repository and
independently verified fingerprint in the installation instructions.

Run `bash release/test-signing.sh` from the checkout for a local rehearsal
on Arch with GnuPG, the build dependencies and Python installed. It creates
disposable keys, packages and an isolated installation, then tests failures.
It does not publish releases or install packages on the host.
