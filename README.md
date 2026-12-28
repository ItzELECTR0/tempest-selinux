# TEMPEST-SELinux

TEMPEST is a desktop SELinux manager with an experimental SELinux policy for Arch Linux.

## [License](LICENSE)

The project is licensed under the GNU General Public License version 2

## [Policy](tempest-selinux-policy/)

The goal is to one day reach **least privilege** on Arch. For now, I keep the policy broad on purpose for research. I test everyday tasks like desktop sessions, browsing the web, running games natively and through Proton, building software and other stuff to find out which permissions each of those needs.

DON'T rely on the current policy to isolate anything from your personal files. It is not ready by a long shot, and it will probably be a while until it's ready to be daily-driven by anyone.

I develop the policy for Arch Linux. I can't guarantee compatibility with other distros.

If you'd like to help test or contribute additions, I'm more than happy to look at them. I'll do so in my own time.

## [Manager](tempest-selinux-manager/)

I'm also building a **general-purpose SELinux manager** for Arch Linux, with the goal of letting you keep whichever SELinux policy you use and tweak it to your heart's content.

The current desktop app shows enforcement status and lets you edit SELinux booleans. It is just a frontend for the [`setempest` CLI](tempest-selinux-utils/), which you can just run on its
own if you want. The manager and policy can be installed independently.

Again, contributions are more than welcome. I'd prefer those over donations honestly.

## Guides & Resources

- [Install from the signed pacman repository or the AUR](docs/REPOSITORY.md)
- [Build the packages](docs/USAGE.md#build-locally)
- [Install or migrate to TEMPEST](docs/SETUP.md)
- [Use the manager and CLI](docs/USAGE.md)
- [Try a confined login](docs/USER-T.md)
- [See what has been tested](docs/VALIDATION.md)
