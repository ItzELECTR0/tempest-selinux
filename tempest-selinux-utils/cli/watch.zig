const std = @import("std");
const cli = @import("main.zig");
const Z = [*:0]const u8;
const unit = "tempest-watch.service";
const ctl = "/usr/bin/systemctl";
const Action = enum { status, start, stop, enable, disable };
const Active = enum { inactive, active, failed, activating, deactivating, reloading, maintenance, refreshing };
const Startup = enum { enabled, disabled, @"enabled-runtime" };
const State = struct { active: Active, startup: Startup };

fn parse(output: []const u8) !State {
    var loaded = false;
    var active: ?Active = null;
    var startup: ?Startup = null;
    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "LoadState=") and !loaded) {
            if (!std.mem.eql(u8, line, "LoadState=loaded")) return error.WatchUnitUnavailable;
            loaded = true;
        } else if (std.mem.startsWith(u8, line, "ActiveState=") and active == null) {
            active = std.meta.stringToEnum(Active, line["ActiveState=".len..]) orelse return error.InvalidWatchState;
        } else if (std.mem.startsWith(u8, line, "UnitFileState=") and startup == null) {
            startup = std.meta.stringToEnum(Startup, line["UnitFileState=".len..]) orelse return error.WatchUnitUnavailable;
        } else return error.InvalidWatchState;
    }
    if (!loaded or active == null or startup == null) return error.InvalidWatchState;
    return .{ .active = active.?, .startup = startup.? };
}

fn read() !State {
    var buf: [512]u8 = undefined;
    return parse(cli.capture(&.{ ctl, "--user", "show", unit, "--property=LoadState,ActiveState,UnitFileState" }, &buf) catch return error.WatchManagerUnavailable);
}

fn report(state: State, failure: ?anyerror, preview: bool) !void {
    cli.heading("Label watcher");
    if (!cli.machine) _ = std.c.printf("  %s   %s\n  Start at login   %s\n", unit, @tagName(state.active).ptr, @tagName(state.startup).ptr);
    try cli.reply(.{
        .schema = 1,
        .unit = unit,
        .active = @tagName(state.active),
        .startup = @tagName(state.startup),
        .preview = preview,
        .failure = if (failure) |err| @errorName(err) else null,
    });
    if (failure) |err| return err;
}

pub fn run(args: []const Z) !void {
    const action = std.meta.stringToEnum(Action, std.mem.span(args[0])) orelse return error.Usage;
    var expected: ?State = null;
    var apply: ?bool = null;
    var now = false;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (action == .status) return error.Usage;
        if (cli.is(args[i], "--expect") and expected == null and i + 2 < args.len) {
            expected = .{
                .active = std.meta.stringToEnum(Active, std.mem.span(args[i + 1])) orelse return error.Usage,
                .startup = std.meta.stringToEnum(Startup, std.mem.span(args[i + 2])) orelse return error.Usage,
            };
            i += 2;
        } else if (cli.is(args[i], "--now") and !now and (action == .enable or action == .disable)) {
            now = true;
        } else if (apply == null) {
            apply = try cli.applyFlag(args[i]);
        } else return error.Usage;
    }
    const before = try read();
    if (expected) |prior| if (!std.meta.eql(before, prior)) return report(before, error.WatchStateChanged, false);
    if (action == .status) return report(before, null, false);
    const verb = @tagName(action);
    if (apply == false) {
        if (!cli.machine) _ = std.c.printf("Would run systemctl --user %s %s%s\n", verb.ptr, if (now) @as(Z, "--now ") else "", unit);
        return report(before, null, true);
    }
    const command: []const Z = if (now)
        &.{ ctl, "--user", "--no-ask-password", verb, "--now", unit }
    else
        &.{ ctl, "--user", "--no-ask-password", verb, unit };
    var failed = false;
    cli.command(command, null) catch {
        failed = true;
    };
    const after = read() catch return error.WatchResultUnknown;
    const matches = switch (action) {
        .start => after.active == .active,
        .stop => after.active == .inactive,
        .enable => after.startup == .enabled and (!now or after.active == .active),
        .disable => after.startup == .disabled and (!now or after.active == .inactive),
        .status => unreachable,
    };
    return report(after, if (failed) error.WatchCommandFailed else if (!matches) error.WatchChangeUnconfirmed else null, false);
}

test "require one complete, loaded user unit state" {
    const good = "UnitFileState=enabled-runtime\nLoadState=loaded\nActiveState=failed";
    try std.testing.expectEqual(State{ .active = .failed, .startup = .@"enabled-runtime" }, try parse(good));
    try std.testing.expectError(error.InvalidWatchState, parse(good ++ "\nActiveState=inactive"));
    try std.testing.expectError(error.InvalidWatchState, parse("LoadState=loaded\nActiveState=active"));
    try std.testing.expectError(error.WatchUnitUnavailable, parse("LoadState=masked"));
}
