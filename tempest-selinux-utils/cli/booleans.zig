const std = @import("std");
const cli = @import("main.zig");
const is = cli.is;
const Z = [*:0]const u8;
const Args = []const Z;
const print = std.debug.print;

extern fn active_boolean(Z) c_int;
extern fn saved_boolean(Z) c_int;
extern fn boolean_name(Z) Z;
extern fn list_settings(c_int, c_int, c_int, ?Z) c_int;

fn listing(json: bool, all: bool, saved: bool, only: ?Z) !void {
    switch (list_settings(@intFromBool(json), @intFromBool(all), @intFromBool(saved), only)) {
        -1 => return error.PolicyStoreUnavailable,
        -2 => return error.OutputFailed,
        0 => {},
        else => if (!json) return error.BooleanListIncomplete,
    }
}

pub fn status(args: Args) !void {
    var json = false;
    var saved = false;
    for (args) |flag| {
        if (is(flag, "--json") and !json) json = true else if (is(flag, "--saved") and !saved) saved = true else return error.Usage;
    }
    if (saved) try cli.admin("status", args);
    if (!json) {
        cli.heading("SELinux status");
        try cli.command(&.{"/usr/bin/sestatus"}, null);
    }
    return listing(json, json, saved, null);
}

fn bit(s: Z) !c_int {
    if (is(s, "on")) return 1;
    if (is(s, "off")) return 0;
    return error.Usage;
}

fn read(value: c_int) !Z {
    return switch (value) {
        0 => "off",
        1 => "on",
        -2 => error.BooleanMissing,
        else => error.BooleanUnreadable,
    };
}

pub fn run(args: Args) !void {
    if (args.len == 0 or is(args[0], "list")) {
        var all = false;
        var saved = false;
        if (args.len != 0) for (args[1..]) |flag| {
            if (is(flag, "--all") and !all) all = true else if (is(flag, "--saved") and !saved) saved = true else return error.Usage;
        };
        if (saved) try cli.admin("bool", args);
        return listing(false, all, saved, null);
    }
    const input = std.mem.span(args[0]);
    if (input.len == 0 or input.len > 255) return error.InvalidBoolean;
    for (input) |c| if (!std.ascii.isAlphanumeric(c) and c != '_') return error.InvalidBoolean;
    const key = boolean_name(args[0]);
    if (args.len == 1 or (args.len == 2 and is(args[1], "--saved"))) {
        if (args.len == 2) try cli.admin("bool", args);
        try listing(false, false, args.len == 2, key);
        _ = try read(active_boolean(key));
        return;
    }
    const desired = try bit(args[1]);
    var runtime = false;
    var dry = false;
    var expected: ?c_int = null;
    var persisted: ?c_int = null;
    var i: usize = 2;
    while (i < args.len) : (i += 1) {
        if (is(args[i], "--runtime") and !runtime) {
            runtime = true;
        } else if (is(args[i], "--dry-run") and !dry) {
            dry = true;
        } else if (is(args[i], "--expect") and expected == null and i + 1 < args.len) {
            i += 1;
            expected = try bit(args[i]);
        } else if (is(args[i], "--expect-saved") and persisted == null and i + 1 < args.len) {
            i += 1;
            persisted = try bit(args[i]);
        } else return error.Usage;
    }
    if (runtime and persisted != null) return error.Usage;
    _ = try read(active_boolean(key));
    if (!dry or !runtime) try cli.admin("bool", args);
    const stored = if (runtime) -1 else saved_boolean(key);
    const live = active_boolean(key);
    const before = try read(live);
    if (!runtime) _ = try read(stored);
    if ((expected != null and expected.? != live) or (persisted != null and persisted.? != stored)) return error.BooleanChanged;
    cli.heading("Policy change");
    print("{s}   active {s} -> {s}\n", .{ key, before, args[1] });
    if (runtime) print("Runtime only. A reload or reboot can reset this value.\n", .{}) else print("Saved   {s} -> {s}   (persistent)\n", .{ try read(stored), args[1] });
    if (dry) return print("Dry run. No change.\n", .{});
    if (live == desired and (runtime or stored == desired)) return print("Already set.\n", .{});
    const cmd: Args = if (runtime) &.{ "/usr/bin/setsebool", key, args[1] } else &.{ "/usr/bin/setsebool", "-P", key, args[1] };
    var failed = false;
    cli.command(cmd, null) catch {
        failed = true;
    };
    const after = active_boolean(key);
    const saved = if (runtime) -1 else saved_boolean(key);
    if (failed or after != desired or (!runtime and saved != desired)) {
        print("Readback for {s}   active {s}   saved {s}\n", .{ key, read(after) catch "unknown", if (runtime) "unchecked" else read(saved) catch "unknown" });
        return error.BooleanWriteUnverified;
    }
    print("Verified {s} = {s}\n", .{ key, args[1] });
}
