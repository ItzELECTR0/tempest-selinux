SHELL := /usr/bin/bash
export PKGDEST := $(CURDIR)/dist

.PHONY: all policy utils manager test
all: policy utils manager

policy utils manager:
	mkdir -p "$(PKGDEST)"
	cd tempest-selinux-$@ && makepkg -f

test:
	cd tempest-selinux-utils && zig fmt --check build.zig cli/*.zig && zig build test && zig build
	cd tempest-selinux-policy && bash tests/upgrade.sh
	cd tempest-selinux-utils && bash tests/profile.sh
	cd tempest-selinux-manager && zig fmt --check build.zig core/src/*.zig && zig build test -j4
	cd tempest-selinux-manager && cmake -S . -B build -G Ninja && cmake --build build --parallel 3 && ctest --test-dir build --output-on-failure
