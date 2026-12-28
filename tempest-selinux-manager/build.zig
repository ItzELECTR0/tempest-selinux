const std = @import("std");

pub fn build(b: *std.Build) void {
    const core = b.createModule(.{
        .root_source_file = b.path("core/src/core.zig"),
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
        .pic = true,
        .link_libc = true,
    });
    const lib = b.addLibrary(.{ .name = "tempest_core", .root_module = core });
    lib.bundle_compiler_rt = true;
    b.installArtifact(lib);
    b.step("test", "Check editor actions").dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core })).step);
}
