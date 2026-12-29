const std = @import("std");
const cli = @import("main.zig");
const Z = [*:0]const u8;
const Args = []const Z;
const print = std.debug.print;
const is = cli.is;
const capture = cli.capture;
const command = cli.command;
const Profile = cli.Profile;
const list = [_]Z{ "/usr/bin/semanage", "login", "-S", "tempest", "-n", "-l" };
const timer = "tempest-profile-rollback.timer";
const service_name = "tempest-profile-rollback.service";

extern fn getuid() c_uint;
extern fn access(Z, c_int) c_int;
extern fn close(c_int) c_int;
extern fn account_uid(Z) c_uint;
extern fn security_get_boolean_active(Z) c_int;
extern fn profile_ready(Z, Z, Z, Z, Z, c_int) c_int;
extern fn profile_effective(Z, Z, Z) c_int;
extern fn profile_lock(create: c_int) c_int;
extern fn profile_save(c_int, Z) c_int;
extern fn profile_read(c_int, [*]u8, usize) c_int;
extern fn profile_clear(c_int) c_int;

fn named(name: []const u8) !Profile {
    for (cli.profiles) |item| if (is(item.name, name)) return item;
    return error.Usage;
}

fn account(login: Z) !c_uint {
    const name = std.mem.span(login);
    if (name.len == 0 or name[0] == '-' or name[0] == '%' or is(login, "__default__") or
        std.mem.indexOfAny(u8, name, " \t\r\n") != null) return error.ExpectRegularLogin;
    const uid = account_uid(login);
    if (uid < 1000 or uid == 65534) return error.ExpectRegularLogin;
    return uid;
}

const Mapping = struct { user: []const u8, range: []const u8 };
fn lookup(output: []const u8, login: []const u8) !?Mapping {
    var found: ?Mapping = null;
    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.tokenizeAny(u8, line, " \t");
        if (!std.mem.eql(u8, fields.next() orelse continue, login)) continue;
        const user = fields.next() orelse return error.InvalidMapping;
        const range = fields.next() orelse return error.InvalidMapping;
        const service = fields.next() orelse return error.InvalidMapping;
        if (!std.mem.eql(u8, service, "*") or fields.next() != null) return error.ServiceSpecificMapping;
        if (found != null) return error.ServiceSpecificMapping;
        found = .{ .user = user, .range = range };
    }
    return found;
}

fn same(a: ?Mapping, b: ?Mapping) bool {
    if (a == null or b == null) return a == null and b == null;
    return std.mem.eql(u8, a.?.user, b.?.user) and std.mem.eql(u8, a.?.range, b.?.range);
}

fn storeError() error{PolicyStoreUnavailable} {
    print("Cannot read the TEMPEST login table. Check /var/lib/selinux/tempest/active and preview label repairs with setempest policy sync --dry-run.\n", .{});
    return error.PolicyStoreUnavailable;
}

fn current(login: Z, buf: []u8) !?Mapping {
    const rows = capture(&list, buf) catch return storeError();
    if (rows.len == 0) return error.EmptyLoginTable;
    return lookup(rows, std.mem.span(login));
}

const Trial = struct {
    login: Z,
    uid: c_uint,
    old: ?Mapping,
    target: Profile,

    fn proposed(self: Trial) Mapping {
        return .{ .user = std.mem.span(self.target.user), .range = std.mem.span(self.target.range) };
    }

    fn describe(self: Trial, permanent: bool) void {
        if (self.old) |old| print("Previous explicit mapping: {s} {s}\n", .{ old.user, old.range }) else print("Previous mapping inherited. Rollback removes the new override.\n", .{});
        print("{s}: {s} (UID {d}) -> {s} {s} in tempest for future logins.\n", .{ if (permanent) "Permanent" else "Trial", self.login, self.uid, self.target.user, self.target.range });
    }

    fn save(self: Trial, dir: c_int) !void {
        var buf: [4096]u8 = undefined;
        const old = self.old orelse Mapping{ .user = "", .range = "" };
        const data = try std.fmt.bufPrintSentinel(&buf, "1\t{s}\t{d}\t{s}\t{s}\t{s}", .{ self.login, self.uid, self.target.name, old.user, old.range }, 0);
        if (profile_save(dir, data.ptr) != 0) return error.CannotSaveRecovery;
    }

    fn parse(data: []u8) !Trial {
        var parts = std.mem.splitScalar(u8, data, '\t');
        if (!std.mem.eql(u8, parts.next().?, "1")) return error.InvalidRecovery;
        const login = parts.next() orelse return error.InvalidRecovery;
        const uid = try std.fmt.parseInt(c_uint, parts.next() orelse return error.InvalidRecovery, 10);
        const target = try named(parts.next() orelse return error.InvalidRecovery);
        const user = parts.next() orelse return error.InvalidRecovery;
        const range = parts.next() orelse return error.InvalidRecovery;
        if (parts.next() != null or (user.len == 0) != (range.len == 0)) return error.InvalidRecovery;
        data[2 + login.len] = 0;
        return .{ .login = @ptrCast(login.ptr), .uid = uid, .target = target, .old = if (user.len == 0) null else .{ .user = user, .range = range } };
    }

    fn checkAccount(self: Trial) !void {
        if (try account(self.login) != self.uid) return error.AccountChanged;
    }

    fn verify(self: Trial) !void {
        var buf: [262144]u8 = undefined;
        if (!same(try current(self.login, &buf), self.proposed()) or profile_effective(self.login, self.target.user, self.target.range) != 1)
            return error.MappingFailed;
    }

    fn apply(self: Trial) !void {
        var buf: [262144]u8 = undefined;
        try self.checkAccount();
        if (!same(try current(self.login, &buf), self.old)) return error.MappingChanged;
        try command(&.{ "/usr/bin/semanage", "login", "-S", "tempest", "-N", if (self.old != null) "-m" else "-a", "-s", self.target.user, "-r", self.target.range, self.login }, null);
        try self.verify();
    }

    fn restore(self: Trial, dir: ?c_int) !void {
        try self.checkAccount();
        var buf: [262144]u8 = undefined;
        const now = try current(self.login, &buf);
        if (!same(now, self.old)) {
            if (!same(now, self.proposed())) return error.MappingChanged;
            if (self.old) |old| {
                var user: [512]u8 = undefined;
                var range: [4096]u8 = undefined;
                const u = try std.fmt.bufPrintSentinel(&user, "{s}", .{old.user}, 0);
                const r = try std.fmt.bufPrintSentinel(&range, "{s}", .{old.range}, 0);
                try command(&.{ "/usr/bin/semanage", "login", "-S", "tempest", "-N", "-m", "-s", u.ptr, "-r", r.ptr, self.login }, null);
            } else try command(&.{ "/usr/bin/semanage", "login", "-S", "tempest", "-N", "-d", self.login }, null);
            if (!same(try current(self.login, &buf), self.old)) return error.RollbackFailed;
        }
        print("Restored the original mapping for {s}. Start a fresh login and user manager.\n", .{self.login});
        if (dir) |fd| try finish(fd);
    }

    fn confirm(self: Trial, dir: c_int, apply_change: bool) !void {
        try self.checkAccount();
        try self.verify();
        var buf: [256]u8 = undefined;
        const sessions = try capture(&.{ "/usr/bin/loginctl", "show-user", self.login, "-p", "Sessions", "--value" }, &buf);
        if (sessions.len == 0) return error.LoginRequired;
        const unit = try std.fmt.bufPrintSentinel(&buf, "user@{d}.service", .{self.uid}, 0);
        try cli.unit(unit.ptr, self.target, false);
        if (!apply_change) return print("Dry run. The trial would be confirmed.\n", .{});
        try finish(dir);
        print("Confirmed the mapping for {s}.\n", .{self.login});
    }
};

fn disarm() !void {
    try command(&.{ "/usr/bin/systemctl", "disable", "--now", timer }, null);
}

fn finish(dir: c_int) !void {
    if (profile_clear(dir) != 0) return error.RecoveryCleanupFailed;
    disarm() catch return error.TimerCleanupFailed;
}

fn arm() !void {
    var buf: [128]u8 = undefined;
    const loaded = try capture(&.{ "/usr/bin/systemctl", "show", service_name, "-p", "LoadState", "--value" }, &buf);
    if (!std.mem.eql(u8, loaded, "loaded")) return error.RecoveryServiceUnavailable;
    try command(&.{ "/usr/bin/systemctl", "enable", "--now", timer }, null);
    const state = try capture(&.{ "/usr/bin/systemctl", "is-enabled", timer }, &buf);
    if (!std.mem.eql(u8, state, "enabled")) return error.TimerNotPersistent;
    const sub = try capture(&.{ "/usr/bin/systemctl", "show", timer, "-p", "SubState", "--value" }, &buf);
    if (!std.mem.eql(u8, sub, "waiting")) return error.TimerNotArmed;
}

fn prepare(trial: Trial, repair: bool) !void {
    const p = trial.target;
    if (is(p.name, "podman") and security_get_boolean_active("tempest_user_podman") != 1) return error.PodmanSwitchOff;
    if (profile_ready(trial.login, p.user, p.range, p.desktop, p.manager, @intFromBool(repair)) != 1) {
        print("Check setempest status. If the running policy is missing settings, preview setempest policy sync --dry-run before retrying.\n", .{});
        return error.LoginNotReady;
    }
    _ = try cli.gpu(repair);
    var buf: [128]u8 = undefined;
    const linger = capture(&.{ "/usr/bin/loginctl", "show-user", trial.login, "-p", "Linger", "--value" }, &buf) catch "unknown";
    if (std.mem.eql(u8, linger, "unknown")) print("No login manager information. Check lingering before switching.\n", .{});
    if (std.mem.eql(u8, linger, "yes")) print("Lingering is enabled. Reboot for a fresh manager. Logout alone may leave services in the old context.\n", .{});
}

pub fn syncPolicy(apply: bool) !void {
    if (getuid() != 0) return error.AdministratorRequired;
    const helper = "/usr/lib/tempest/policy-sync";
    if (access(helper, 4) != 0) {
        print("Install a matching tempest-selinux-policy package with policy sync support.\n", .{});
        return error.PolicyHelperUnavailable;
    }
    if (!apply) return command(&.{ "/usr/bin/bash", helper, "--preview" }, null);
    const dir = profile_lock(1);
    if (dir < 0) return error.RecoveryStoreUnavailable;
    defer _ = close(dir);
    var buf: [4096]u8 = undefined;
    switch (profile_read(dir, &buf, buf.len)) {
        0 => return command(&.{ "/usr/bin/bash", helper, "--apply" }, null),
        1 => return error.TrialPending,
        else => return error.RecoveryReadFailed,
    }
}

fn pending(dir: c_int, record: []u8) !?Trial {
    return switch (profile_read(dir, record.ptr, record.len)) {
        0 => null,
        1 => try Trial.parse(std.mem.sliceTo(record, 0)),
        else => error.RecoveryReadFailed,
    };
}

// Bind a review to this account, its exact row (including inheritance), and
// the recovery action. Never disclose another account's trial details here.
fn snapshot(login: Z, uid: c_uint, row: ?Mapping, trial: ?Trial, expected: ?Z) !void {
    const own = if (trial) |t| is(t.login, std.mem.span(login)) else false;
    if (own and trial.?.uid != uid) return error.AccountChanged;
    const target: []const u8 = if (own) std.mem.span(trial.?.target.name) else if (trial != null) "other" else "none";
    const previous = if (own) trial.?.old else null;
    const empty = Mapping{ .user = "", .range = "" };
    const now = row orelse empty;
    const old = previous orelse empty;
    var buf: [4096]u8 = undefined;
    const token = try std.fmt.bufPrint(&buf, "{d}|{s}|{s}|{s}|{s}|{s}", .{ uid, now.user, now.range, target, old.user, old.range });
    if (expected) |value| {
        if (!is(value, token)) return error.ProfileChanged;
        return;
    }
    try cli.reply(.{ .schema = 1, .store = "tempest", .login = std.mem.span(login), .uid = uid, .mapping = row, .pending = target, .previous = previous, .expect = token });
}

fn inspect(dir: c_int, login: Z) !void {
    var record: [4096]u8 = undefined;
    var buf: [262144]u8 = undefined;
    try snapshot(login, try account(login), try current(login, &buf), try pending(dir, &record), null);
}

pub fn run(args: Args) !void {
    const inspecting = cli.machine and args.len == 2 and is(args[0], "inspect");
    const listing = args.len == 1 and is(args[0], "list");
    const recover = args.len == 2 and is(args[0], "recover") and is(args[1], "--apply");
    const status = args.len == 1 and is(args[0], "status");
    const confirm = args.len >= 2 and is(args[0], "confirm");
    const rollback = args.len >= 2 and is(args[0], "rollback");
    const set = args.len >= 3 and is(args[0], "set");
    if (cli.machine and (listing or recover or status)) return error.Usage;
    if (inspecting) _ = try account(args[1]);
    if (!inspecting and !listing and !set and !recover and !status and !confirm and !rollback) return error.Usage;
    var apply = true;
    var explicit = false;
    var repair = false;
    var permanent = false;
    var expected: ?Z = null;
    if (set or confirm or rollback) {
        if (set) _ = try named(std.mem.span(args[2]));
        var i: usize = if (set) 3 else 2;
        while (i < args.len) : (i += 1) {
            const arg = args[i];
            if (is(arg, "--repair") and set and !repair) {
                repair = true;
            } else if (is(arg, "--permanent") and set and !permanent) {
                permanent = true;
            } else if (is(arg, "--expect") and expected == null and i + 1 < args.len) {
                i += 1;
                if (!std.ascii.isDigit(args[i][0])) return error.Usage;
                expected = args[i];
            } else if (!explicit) {
                apply = try cli.applyFlag(arg);
                explicit = true;
            } else return error.Usage;
        }
        _ = try account(args[1]);
    }
    if (recover and getuid() != 0) return error.AdministratorRequired;
    try cli.admin("profile", args);
    cli.heading(if (listing) "Login mappings" else if (!apply) "Login profile (dry run)" else "Login profile");
    if (listing) return command(&list, null) catch return storeError();
    const dir = profile_lock(@intFromBool(set and apply));
    if (dir < 0 and dir != -2) return error.RecoveryStoreUnavailable;
    defer if (dir >= 0) {
        _ = close(dir);
    };
    if (inspecting) return inspect(dir, args[1]);
    var record: [4096]u8 = undefined;
    const active = try pending(dir, &record);
    if (recover) return if (active) |trial| trial.restore(dir) else disarm();
    if (status) {
        if (active) |trial| {
            trial.describe(false);
            return command(&.{ "/usr/bin/systemctl", "list-timers", "--all", "--no-pager", timer }, null);
        }
        return print("No pending profile change.\n", .{});
    }
    const login = args[1];
    const uid = try account(login);
    var buf: [262144]u8 = undefined;
    const row = if (expected != null or (set and active == null)) try current(login, &buf) else null;
    if (expected != null) try snapshot(login, uid, row, active, expected);
    if (active) |trial| {
        try resolve(dir, trial, args, apply, permanent, repair);
    } else {
        if (!set) return error.NoPendingTrial;
        try change(dir, .{ .login = login, .uid = uid, .old = row, .target = try named(std.mem.span(args[2])) }, apply, permanent, repair);
    }
    if (cli.machine) inspect(dir, login) catch return error.ProfileReadbackFailed;
}

fn resolve(dir: c_int, trial: Trial, args: Args, apply: bool, permanent: bool, repair: bool) !void {
    const set = is(args[0], "set");
    const confirm = is(args[0], "confirm");
    trial.describe(false);
    if (set) {
        if (!permanent or !is(trial.login, std.mem.span(args[1])) or !is(trial.target.name, std.mem.span(args[2]))) {
            print("Resolve the pending trial first. Check setempest profile status.\n", .{});
            return error.TrialPending;
        }
        try trial.checkAccount();
        try trial.verify();
        try prepare(trial, repair and apply);
        if (!apply) return print("Dry run. Keep this mapping permanently and cancel automatic rollback.\n", .{});
        try trial.checkAccount();
        try trial.verify();
        try finish(dir);
        return print("Kept the mapping for {s} permanently. Automatic rollback cancelled. Start a fresh login and user manager.\n", .{trial.login});
    }
    if (!is(trial.login, std.mem.span(args[1]))) return error.WrongLogin;
    if (confirm) return trial.confirm(dir, apply) catch |err| {
        if (err != error.TimerCleanupFailed and err != error.RecoveryCleanupFailed) {
            print("Trial NOT confirmed. Automatic rollback is still pending. Check setempest profile status.\n", .{});
            if (err == error.WrongManagerContext or err == error.LoginRequired or err == error.InactiveUnit)
                print("Sign in as {s} with a fresh user manager and retry before expiry. Lingering may require a reboot.\nTo keep this mapping without testing the session, use setempest profile set {s} {s} --permanent. This removes automatic recovery.\n", .{ trial.login, trial.login, trial.target.name });
        }
        return err;
    };
    if (!apply) return print("Dry run. The previous mapping would be restored.\n", .{});
    return trial.restore(dir);
}

fn change(dir: c_int, trial: Trial, apply: bool, permanent: bool, repair: bool) !void {
    const login = trial.login;
    trial.describe(permanent);
    if (same(trial.old, trial.proposed())) {
        try trial.verify();
        try prepare(trial, repair and apply);
        return print("Already mapped. No login change.\n", .{});
    }
    if (permanent) {
        print("No trial or automatic rollback. Keep an independent administrator login to undo this change.\n", .{});
    } else print("Keep an independent administrator login. Test a fresh login and run setempest profile confirm {s} as administrator within 15 minutes of activation or boot.\n", .{login});
    print("Optional --repair can correct system executable and NVIDIA labels. These repairs persist after login rollback.\n", .{});
    try prepare(trial, repair and apply);
    if (!apply) return print("Preview only. No mapping change.\n", .{});
    if (!permanent) {
        try trial.save(dir);
        arm() catch |err| {
            try finish(dir);
            return err;
        };
    }
    trial.apply() catch |err| {
        print("Mapping failed. Attempting immediate recovery.\n", .{});
        trial.restore(if (permanent) null else dir) catch |restore_err| {
            print("Could not verify recovery. Inspect setempest profile list and setempest profile status before logging out.\n", .{});
            return restore_err;
        };
        return err;
    };
    if (permanent) return print("Saved permanently for {s}. No confirmation needed. Start a fresh login and user manager to use it.\n", .{login});
    print("Pending confirmation. Restart the session and user manager. Run setempest profile status as administrator to inspect recovery.\n", .{});
}

test "only explicit login rows count" {
    const rows = "__default__  user_u s0 *\nexample2 staff_u s0 *\nexample unconfined_u s0-s0:c0.c1023 *\n";
    try std.testing.expect((try lookup(rows, "missing")) == null);
    const row = (try lookup(rows, "example")).?;
    try std.testing.expectEqualStrings("unconfined_u", row.user);
    try std.testing.expectEqualStrings("s0-s0:c0.c1023", row.range);
}

test "a service override cannot be lost in a profile trial" {
    try std.testing.expectError(error.ServiceSpecificMapping, lookup("test user_u s0 *\ntest staff_u s0 sshd\n", "test"));
    try std.testing.expectError(error.InvalidMapping, lookup("test user_u\n", "test"));
}

test "recovery requires a complete versioned record" {
    var data = "1\ttest\t1000\tuser\tunconfined_u\ts0-s0:c0.c1023".*;
    const t = try Trial.parse(&data);
    try std.testing.expectEqualStrings("test", std.mem.span(t.login));
    try std.testing.expectEqualStrings("s0-s0:c0.c1023", t.old.?.range);
    var truncated = "1\ttest\t1000\tuser\tunconfined_u\t".*;
    try std.testing.expectError(error.InvalidRecovery, Trial.parse(&truncated));
}
