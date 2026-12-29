const std = @import("std");
const labels = @import("labels.zig");
const Z = [*:0]const u8;
const Args = []const Z;
const print = std.debug.print;
const usage =
    \\TEMPEST 0.0.1   /   SELinux for Arch
    \\
    \\Inspect
    \\  setempest verify [--json]
    \\  setempest status [--saved] [--json]
    \\  setempest session check [--auto|--confined|--podman]
    \\  setempest bool list [--all] [--saved]
    \\  setempest bool NAME [--saved]
    \\
    \\Manage
    \\  setempest bool NAME on|off [--runtime] [--dry-run]
    \\  setempest policy sync [--dry-run]
    \\  setempest labels [all|steam|wine|nvidia] [--runner /absolute/path]... [--dry-run]
    \\  setempest watch [--runner /absolute/path]... [--dry-run]
    \\
    \\Watch service (current user)
    \\  setempest watch status [--json]
    \\  setempest watch start|stop [--dry-run] [--json]
    \\  setempest watch enable|disable [--now] [--dry-run] [--json]
    \\Service changes accept --expect ACTIVE STARTUP from watch status.
    \\
    \\Login profiles
    \\  setempest profile list|status
    \\  setempest profile inspect LOGIN --json
    \\  setempest profile set LOGIN unconfined|user|podman [--permanent] [--repair] [--dry-run]
    \\  setempest profile confirm LOGIN [--dry-run]
    \\  setempest profile rollback LOGIN [--dry-run]
    \\
    \\Append --json to session check, labels, policy sync or profile edits.
    \\Profile edits accept --expect TOKEN from profile inspect before --json.
    \\Actions apply immediately. Booleans persist unless you use --runtime.
    \\Use --dry-run to inspect changes. Watch monitors until stopped.
    \\Administrative actions request doas or sudo. Set TEMPEST_SU=sudo to prefer sudo.
    \\Trials roll back after 15 minutes without confirmation. Reboot restarts
    \\the timer. Use --permanent to skip the trial or keep its matching target.
    \\Changes affect future logins. System label repairs persist after rollback.
    \\
;

extern fn getuid() c_uint;
extern fn getenv(Z) ?Z;
extern fn invoke([*:null]const ?Z, ?[*]u8, usize) c_int;
extern fn security_get_boolean_active(Z) c_int;
extern fn access(Z, c_int) c_int;

pub fn is(value: Z, text: []const u8) bool {
    return std.mem.eql(u8, std.mem.span(value), text);
}

pub fn command(args: Args, buffer: ?[]u8) !void {
    var argv: [24:null]?Z = @splat(null);
    if (args.len > argv.len) return error.TooManyArguments;
    for (args, 0..) |arg, i| argv[i] = arg;
    if (invoke(&argv, if (buffer) |b| b.ptr else null, if (buffer) |b| b.len else 0) != 0) {
        print("Command failed: {s}\n", .{args[0]});
        return error.CommandFailed;
    }
}

pub fn capture(args: Args, buf: []u8) ![]const u8 {
    try command(args, buf);
    return std.mem.trim(u8, std.mem.sliceTo(buf, 0), " \r\n\t");
}

pub fn gpu(apply: bool) !usize {
    if (apply and getuid() != 0) return error.AdministratorRequired;
    const nodes = [_]Z{ "/dev/nvidiactl", "/dev/nvidia-modeset", "/dev/nvidia-uvm", "/dev/nvidia-uvm-tools", "/dev/nvidia0", "/dev/nvidia1", "/dev/nvidia2", "/dev/nvidia3", "/dev/nvidia4", "/dev/nvidia5", "/dev/nvidia6", "/dev/nvidia7" };
    var checked: usize = 0;
    var issues: usize = 0;
    for (nodes) |node| {
        if (access(node, 0) != 0) continue;
        checked += 1;
        if (apply) try command(&.{ "/usr/bin/restorecon", "-v", node }, null);
        command(&.{ "/usr/bin/matchpathcon", "-V", node }, null) catch {
            issues += 1;
        };
    }
    if (issues > 0) return error.NvidiaLabelMismatch;
    return checked;
}

pub const Profile = struct {
    name: Z,
    user: Z,
    range: Z,
    desktop: Z,
    manager: Z,
};
pub const profiles = [_]Profile{
    .{ .name = "unconfined", .user = "unconfined_u", .range = "s0-s0:c0.c1023", .desktop = "unconfined_u:unconfined_r:unconfined_t:s0-s0:c0.c1023", .manager = "unconfined_u:unconfined_r:unconfined_t:s0-s0:c0.c1023" },
    .{ .name = "user", .user = "user_u", .range = "s0", .desktop = "user_u:user_r:user_t:s0", .manager = "user_u:user_r:user_systemd_t:s0" },
    .{ .name = "podman", .user = "tempest_podman_u", .range = "s0-s0:c0.c1023", .desktop = "tempest_podman_u:user_r:user_t:s0-s0:c0.c1023", .manager = "tempest_podman_u:user_r:user_systemd_t:s0-s0:c0.c1023" },
};

fn manager(p: Profile) !void {
    var buf: [4096]u8 = undefined;
    const info = try capture(&.{ "/usr/bin/busctl", "--user", "--no-pager", "status", "org.freedesktop.systemd1" }, &buf);
    var fields = std.mem.splitScalar(u8, info, '\n');
    while (fields.next()) |field| {
        if (std.mem.startsWith(u8, field, "Label=") and is(p.manager, field[6..])) break;
    } else return error.WrongManagerContext;
}

fn busService(p: Profile) !void {
    var bus: [262144]u8 = undefined;
    try command(&.{ "/usr/bin/busctl", "--user", "--no-pager", "list" }, &bus);
    try unit("dbus.service", p, true);
}

fn compatibility(p: Profile) !void {
    if (is(p.name, "podman")) {
        try command(&.{ "/usr/bin/matchpathcon", "-V", "/usr/bin/podman", "/usr/bin/conmon" }, null);
        print("Check tempest_user_podman from an administrator console.\n", .{});
    } else if (is(p.name, "unconfined")) {
        for ([_]Z{ "tempest_unconfined_execmem", "tempest_unconfined_io_uring" }) |key| {
            if (security_get_boolean_active(key) != 1) {
                print("Check the setting for {s}.\n", .{key});
                return error.CompatibilitySetting;
            }
        }
    }
}

fn outcome(result: anyerror!void) ?anyerror {
    result catch |err| return err;
    return null;
}

fn session(args: Args) !void {
    if (getuid() == 0) return error.DesktopUserRequired;
    const auto = args.len == 1 and is(args[0], "--auto");
    var p = if (args.len == 0 or auto) profiles[0] else if (args.len != 1) return error.Usage else if (is(args[0], "--confined")) profiles[1] else if (is(args[0], "--podman")) profiles[2] else return error.Usage;
    heading("Session checks");
    var buf: [4096]u8 = undefined;
    const context = try capture(&.{ "/usr/bin/id", "-Z" }, &buf);
    print("Desktop {s}\n", .{context});
    if (auto) {
        for (profiles) |item| {
            if (is(item.desktop, context)) {
                p = item;
                break;
            }
        } else return error.WrongDesktopContext;
    }
    if (!is(p.desktop, context)) return error.WrongDesktopContext;

    const services = outcome(manager(p));
    const bus = outcome(busService(p));
    const audio = outcome(unit("pipewire.service", p, true));
    const graphics = gpu(false);
    const settings = if (is(p.name, "user")) null else outcome(compatibility(p));
    const gpu_error: ?anyerror = if (graphics) |_| null else |err| err;
    if (gpu_error != null) print("Check GPU labels with setempest labels nvidia --dry-run.\n", .{});
    try reply(.{
        .schema = 1,
        .profile = std.mem.span(p.name),
        .manager = if (services) |err| @errorName(err) else "ok",
        .bus = if (bus) |err| @errorName(err) else "ok",
        .audio = if (audio) |err| @errorName(err) else "ok",
        .graphics = if (graphics) |n| if (n == 0) "skip" else "ok" else |err| @errorName(err),
        .settings = if (settings) |err| @errorName(err) else if (is(p.name, "user")) "skip" else "ok",
    });
    if (services) |err| return err;
    if (bus) |err| return err;
    if (audio) |err| if (err != error.InactiveUnit) return err;
    if (gpu_error) |err| if (!is(p.name, "unconfined")) return err;
    if (settings) |err| return err;
    print("Session contexts and bus verified.\n", .{});
}

pub fn unit(name: Z, p: Profile, user: bool) !void {
    var pidbuf: [32]u8 = undefined;
    const pid = try capture(&.{ "/usr/bin/systemctl", if (user) "--user" else "--system", "show", name, "-p", "MainPID", "--value" }, &pidbuf);
    const number = try std.fmt.parseInt(u32, pid, 10);
    if (number == 0 and is(name, "pipewire.service")) {
        print("PipeWire inactive. Check audio separately.\n", .{});
    }
    if (number == 0) return error.InactiveUnit;
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&pidbuf, "{d}", .{number}, 0);
    const context = try capture(&.{ "/usr/bin/ps", "-ww", "-p", path.ptr, "-o", "label=" }, &buf);
    print("{s} {s}\n", .{ name, context });
    if (user) {
        var fields = std.mem.splitScalar(u8, context, ':');
        if (!is(p.user, fields.first())) return error.StaleSessionUser;
    } else if (!is(p.manager, context)) {
        print("Expected {s} for {s}. The running user manager has a different context.\n", .{ p.manager, name });
        return error.WrongManagerContext;
    }
}

fn runtime(args: Args, watch: bool) !void {
    if (!watch and args.len > 0 and is(args[0], "nvidia")) {
        if (args.len > 2) return error.Usage;
        const apply = args.len == 1 or try applyFlag(args[1]);
        if (apply) try admin("labels", args);
        heading("NVIDIA labels");
        return reply(.{ .schema = 1, .checked = try gpu(apply) });
    }
    if (getuid() == 0) return error.DesktopUserRequired;
    var opts: labels.Options = .{ .apply = true, .watch = watch };
    var scope = false;
    var i: usize = 0;
    if (!watch and args.len > 0 and !std.mem.startsWith(u8, std.mem.span(args[0]), "-")) {
        opts.steam = !is(args[0], "wine");
        opts.wine = !is(args[0], "steam");
        if (opts.steam and opts.wine and !is(args[0], "all")) return error.Usage;
        i = 1;
    }
    while (i < args.len) : (i += 1) {
        if (is(args[i], "--runner") and i + 1 < args.len and opts.wine) {
            i += 1;
            try opts.addRunner(std.mem.span(args[i]));
        } else if (!scope) {
            opts.apply = try applyFlag(args[i]);
            scope = true;
        } else return error.Usage;
    }
    const home = std.mem.span(getenv("HOME") orelse return error.InvalidHome);
    if (home.len < 2 or home[0] != '/') return error.InvalidHome;
    heading(if (opts.apply) "Runtime labels" else "Runtime labels (dry run)");
    try labels.reconcile(&opts, home);
}

extern fn execv(Z, [*:null]const ?Z) c_int;
extern fn fflush(?*anyopaque) c_int;

// Reserve stdout for one structured reply. Keep subprocess diagnostics on stderr.
pub var machine = false;
var replied = false;
extern var tool_json: c_int;

pub fn reply(value: anytype) !void {
    if (!machine) return;
    const allocator = std.heap.c_allocator;
    const bytes = try std.json.Stringify.valueAlloc(allocator, value, .{});
    defer allocator.free(bytes);
    replied = true;
    if (std.c.printf("%.*s\n", @as(c_int, @intCast(bytes.len)), bytes.ptr) < 0 or fflush(null) != 0)
        return error.OutputFailed;
}

pub fn heading(title: Z) void {
    if (machine) return;
    _ = std.c.printf("TEMPEST   /   %s\n----------------------------------------\n", title);
    _ = fflush(null);
}

pub fn admin(group: Z, args: Args) !void {
    if (getuid() == 0) return;
    const tool: Z = if (getenv("TEMPEST_SU")) |pref|
        if (is(pref, "sudo")) "/usr/bin/sudo" else if (is(pref, "doas")) "/usr/bin/doas" else return error.InvalidElevationTool
    else if (access("/usr/bin/doas", 1) == 0) "/usr/bin/doas" else "/usr/bin/sudo";
    if (access(tool, 1) != 0) return error.ElevationToolUnavailable;
    var argv: [24:null]?Z = @splat(null);
    if (args.len + 3 + @as(usize, @intFromBool(machine)) > argv.len) return error.TooManyArguments;
    argv[0] = tool;
    argv[1] = "/usr/bin/setempest";
    argv[2] = group;
    for (args, 3..) |arg, i| argv[i] = arg;
    if (machine) argv[args.len + 3] = "--json";
    _ = execv(tool, &argv);
    return error.ElevationFailed;
}

pub fn applyFlag(flag: Z) !bool {
    if (is(flag, "--dry-run")) return false;
    if (is(flag, "--apply")) return true;
    return error.Usage;
}

fn run(args: Args) !void {
    if (args.len == 0 or is(args[0], "--help") or is(args[0], "help")) return print("{s}", .{usage});
    if (is(args[0], "verify") and args.len == 1) return @import("verify.zig").run();
    if (is(args[0], "status")) return @import("booleans.zig").status(args[1..]);
    if (is(args[0], "bool")) return @import("booleans.zig").run(args[1..]);
    if (is(args[0], "policy") and args.len >= 2 and is(args[1], "sync")) {
        if (args.len > 3) return error.Usage;
        const apply = args.len == 2 or try applyFlag(args[2]);
        try admin("policy", args[1..]);
        heading("Policy sync");
        return @import("profile.zig").syncPolicy(apply);
    }
    if (is(args[0], "session") and args.len > 1 and is(args[1], "check")) return session(args[2..]);
    if (is(args[0], "profile")) return @import("profile.zig").run(args[1..]);
    if (is(args[0], "watch")) {
        if (args.len > 1 and args[1][0] != '-') {
            if (getuid() == 0) return error.DesktopUserRequired;
            return @import("watch.zig").run(args[1..]);
        }
        if (machine) return error.Usage;
        return runtime(args[1..], true);
    }
    if (is(args[0], "labels")) return runtime(args[1..], false);
    return error.Usage;
}

pub fn main(init: std.process.Init.Minimal) u8 {
    var args = init.args.vector[1..];
    if (args.len > 1 and is(args[args.len - 1], "--json") and
        (is(args[0], "verify") or is(args[0], "profile") or is(args[0], "policy") or is(args[0], "session") or is(args[0], "labels") or is(args[0], "watch")))
    {
        machine = true;
        tool_json = 1;
        args = args[0 .. args.len - 1];
    }
    run(args) catch |err| {
        if (!replied) reply(.{ .schema = 1, .failure = @errorName(err) }) catch {};
        print("TEMPEST: {s}\n", .{@errorName(err)});
        if (err == error.Usage) print("{s}", .{usage});
        return 1;
    };
    if (!replied) reply(.{ .schema = 1 }) catch return 1;
    return 0;
}

test {
    _ = labels;
    _ = @import("watch.zig");
    _ = @import("verify.zig");
    _ = @import("profile.zig");
}
