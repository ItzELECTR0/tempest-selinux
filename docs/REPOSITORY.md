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
