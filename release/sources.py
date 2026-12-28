#!/usr/bin/env python3
"""Build standalone AUR recipes and deterministic Stable source archives."""
import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def run(*args, cwd=None):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def bundle(pkg, version, out):
    recipe = (pkg / "PKGBUILD").read_text()
    metadata = run("makepkg", "--printsrcinfo", cwd=pkg) + "\n"
    if metadata != (pkg / ".SRCINFO").read_text():
        sys.exit(f"Regenerate {pkg}/.SRCINFO")
    if f"\npkgver={version}\n" not in recipe:
        sys.exit(f"{pkg} does not match v{version}")
    dest = out / "aur" / pkg
    dest.mkdir(parents=True)
    shutil.copy("LICENSE", dest)
    if pkg.name != "tempest-selinux":
        # Only package inputs enter the archive, never the surrounding checkout.
        direct = re.findall(r"^\tsource = (.+)$", metadata, re.M)
        nested = [line.split("  ", 1)[1] for line in (pkg / "sources.sha256").read_text().splitlines()]
        run("sha256sum", "--strict", "-c", "sources.sha256", cwd=pkg)
        name = f"{pkg}-{version}"
        archive = out / "sources" / f"{name}.tar.xz"
        with tempfile.TemporaryDirectory() as tmp:
            tree = Path(tmp) / name
            for path in direct + nested:
                target = tree / path
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(pkg / path, target)
            shutil.copy("LICENSE", tree)
            if pkg.name == "tempest-selinux-policy":
                shutil.copy(pkg / f"{pkg}.install", dest)
                revision = run("git", "rev-parse", "HEAD", cwd=pkg / "refpolicy")
                if f"\n_revision={revision}\n" not in recipe:
                    sys.exit("Wrong refpolicy revision")
                run("git", "archive", "-o", tree / "refpolicy.tar", revision, cwd=pkg / "refpolicy")
                start = recipe.index("prepare() {")
                end = recipe.index("_prepare_tree() {")
                recipe = recipe[:start] + 'prepare() {\n    cp "$startdir/refpolicy.tar" .\n    _prepare_tree\n}\n\n' + recipe[end:]
            run("tar", "--sort=name", "--mtime=@0", "--owner=0", "--group=0",
                "--numeric-owner", "--mode=u+rwX,go+rX,go-w", "-cJf", archive, "-C", tmp, name)
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        start = recipe.index("source=(")
        end = recipe.index(")", recipe.index("sha256sums=(", start)) + 1
        recipe = (recipe[:start] + 'source=("$url/releases/download/v$pkgver/$pkgname-$pkgver.tar.xz")\n'
                  + f"sha256sums=('{digest}')" + recipe[end:])
        copies = "\n".join(f'    cp "$srcdir/$pkgname-$pkgver/{file}" .' for file in direct)
        recipe = recipe.replace("$startdir", "$srcdir/$pkgname-$pkgver")
        recipe = recipe.replace("prepare() {", "prepare() {\n" + copies, 1)
    (dest / "PKGBUILD").write_text(recipe)
    (dest / ".SRCINFO").write_text(run("makepkg", "--printsrcinfo", cwd=dest) + "\n")


if __name__ == "__main__":
    tag, output = sys.argv[1:]
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        sys.exit("Expected a vX.Y.Z tag")
    out = Path(output).resolve()
    (out / "sources").mkdir(parents=True)
    for part in ("-policy", "-utils", "-manager", ""):
        bundle(Path("tempest-selinux" + part), tag[1:], out)
