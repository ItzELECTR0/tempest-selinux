const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const mod = b.createModule(.{
        .root_source_file = b.path("cli/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    mod.linkSystemLibrary("selinux", .{});
    mod.linkSystemLibrary("systemd", .{ .use_pkg_config = .no });
    const reader = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    reader.linkSystemLibrary("semanage", .{});
    reader.linkSystemLibrary("json-c", .{});
    reader.addCSourceFile(.{ .file = b.path("cli/read-booleans.c"), .flags = &.{ "-std=c17", "-Wall", "-Wextra", "-Werror" } });
    b.installArtifact(b.addExecutable(.{ .name = "read-booleans", .root_module = reader }));
    mod.linkSystemLibrary("json-c", .{});
    mod.addCSourceFile(.{ .file = b.path("cli/settings.c"), .flags = &.{ "-std=c17", "-Wall", "-Wextra", "-Werror" } });
    mod.addCSourceFile(.{ .file = b.path("cli/linux.c"), .flags = &.{ "-std=c17", "-Wall", "-Wextra", "-Werror" } });
    mod.addCSourceFile(.{ .file = b.path("cli/profile.c"), .flags = &.{ "-std=c17", "-Wall", "-Wextra", "-Werror" } });
    const exe = b.addExecutable(.{ .name = "setempest", .root_module = mod });
    b.installArtifact(exe);
    const tests = b.addTest(.{ .root_module = mod });
    b.step("test", "Run tests").dependOn(&b.addRunArtifact(tests).step);
}
