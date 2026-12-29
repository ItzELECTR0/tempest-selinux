const std = @import("std");
const cli = @import("main.zig");
const Z = [*:0]const u8;
const Text = []const u8;
const identity = std.mem.trim(u8, @embedFile("release.txt"), "\r\n");
const root = "";
const signatures = root ++ "/usr/share/tempest/signatures/";
const print = std.debug.print;

extern fn release_open(Z, c_int) c_int;
extern fn release_present(Z) c_int;
extern fn release_snapshot([*]const u8, usize) c_int;
extern fn read(c_int, [*]u8, usize) isize;
extern fn close(c_int) c_int;

fn eq(a: Text, b: Text) bool {
    return std.mem.eql(u8, a, b);
}

// VALIDSIG names the signing subkey first and its primary key last.
// A successful gpgv exit alone would accept any key in the supplied keyring.
fn authentic(status: Text, pin: Text) bool {
    var found = false;
    var lines = std.mem.splitScalar(u8, status, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "[GNUPG:] VALIDSIG ")) continue;
        var fields = std.mem.splitScalar(u8, line["[GNUPG:] VALIDSIG ".len..], ' ');
        for (0..9) |_| _ = fields.next() orelse return false;
        if (found or !eq(fields.next() orelse return false, pin) or fields.next() != null) return false;
        found = true;
    }
    return found;
}

fn signature(comptime part: Text, comptime name: Text, file: Z, pin: Text) !void {
    const dir = signatures ++ part ++ "/";
    var buf: [16384]u8 = undefined;
    // gpgv's human "good signature" can precede a failed fingerprint check.
    const status = cli.capture(&.{ "/usr/bin/gpgv", "--log-file", "/dev/null", "--status-fd", "1", "--keyring", dir ++ "key.gpg", dir ++ name ++ ".sig", file }, &buf) catch return error.SignatureFailed;
    if (!authentic(status, pin)) return error.UnexpectedSigner;
}

fn inventory(comptime part: Text, pin: Text, buf: []u8) !Text {
    const fd = release_open(signatures ++ part ++ "/files", 0);
    if (fd < 0) return error.InventoryUnavailable;
    defer _ = close(fd);
    var n: usize = 0;
    while (n < buf.len) {
        const len = read(fd, buf[n..].ptr, buf.len - n);
        if (len < 0) return error.InventoryUnavailable;
        if (len == 0) break;
        n += @intCast(len);
    }
    if (n == 0 or n == buf.len or buf[n - 1] != '\n') return error.InvalidInventory;
    const snapshot = release_snapshot(buf.ptr, n);
    if (snapshot < 0) return error.InventoryUnavailable;
    defer _ = close(snapshot);
    var path: [64]u8 = undefined;
    const input = try std.fmt.bufPrintSentinel(&path, "/proc/self/fd/{d}", .{snapshot}, 0);
    try signature(part, "files", input.ptr, pin);
    return buf[0 .. n - 1];
}

fn digest(path: Text) ![64]u8 {
    var name: [4096]u8 = undefined;
    const full = try std.fmt.bufPrintSentinel(&name, root ++ "/{s}", .{path}, 0);
    const fd = release_open(full.ptr, @intFromBool(eq(path, "usr/bin/setempest")));
    if (fd < 0) return error.FileUnavailable;
    defer _ = close(fd);
    var hash = std.crypto.hash.sha2.Sha256.init(.{});
    var buf: [65536]u8 = undefined;
    while (true) {
        const n = read(fd, &buf, buf.len);
        if (n < 0) return error.FileUnavailable;
        if (n == 0) break;
        hash.update(buf[0..@intCast(n)]);
    }
    return std.fmt.bytesToHex(hash.finalResult(), .lower);
}

const Report = struct {
    count: usize = 0,
    manager: ?[64]u8 = null,
    policy: bool = false,
};

fn component(comptime part: Text, comptime required: []const Text, pin: Text, result: *Report) !void {
    errdefer print("Could not verify the {s} package. Check the installed release and its signatures.\n", .{part});
    var buf: [524288]u8 = undefined;
    const files = try inventory(part, pin, &buf);
    var lines = std.mem.splitScalar(u8, files, '\n');
    if (!eq(lines.next().?, "TEMPEST-v1 " ++ identity ++ " " ++ part)) return error.DifferentRelease;
    var previous: Text = "";
    var seen: [required.len]bool = @splat(false);
    while (lines.next()) |line| {
        if (line.len <= 66 or !eq(line[64..66], "  ")) return error.InvalidInventory;
        const path = line[66..];
        if ((!std.mem.startsWith(u8, path, "usr/") and !std.mem.startsWith(u8, path, "etc/") and !std.mem.startsWith(u8, path, "var/")) or
            std.mem.indexOf(u8, path, "/../") != null or std.mem.indexOfScalar(u8, path, 0) != null or
            std.mem.order(u8, previous, path) != .lt) return error.InvalidInventory;
        previous = path;
        errdefer print("File check failed for /{s}\n", .{path});
        const actual = try digest(path);
        if (!eq(line[0..64], &actual)) return error.FileChanged;
        inline for (required, 0..) |name, i| {
            if (eq(path, name)) {
                seen[i] = true;
                if (comptime !eq(part, "policy"))
                    try signature(part, std.fs.path.basename(name), root ++ "/" ++ name, pin);
                if (eq(name, "usr/bin/setempest-manager")) result.manager = actual;
            }
        }
        result.count += 1;
    }
    for (seen) |ok| if (!ok) return error.IncompleteInventory;
}

fn verifyAll(pin: Text) !Report {
    var result = Report{};
    try component("utils", &.{ "usr/bin/setempest", "usr/lib/tempest/read-booleans" }, pin, &result);
    if (release_present(signatures ++ "manager") != 0 or release_present(root ++ "/usr/bin/setempest-manager") != 0)
        try component("manager", &.{"usr/bin/setempest-manager"}, pin, &result);
    if (release_present(signatures ++ "policy") != 0 or release_present(root ++ "/usr/lib/tempest/policy-sync") != 0) {
        try component("policy", &.{"usr/share/selinux/tempest/tempest.pp"}, pin, &result);
        result.policy = true;
    }
    return result;
}

pub fn run() !void {
    if (comptime eq(identity, "source")) {
        if (!cli.machine) print("Local build. Repository signature checks do not apply.\n", .{});
        return cli.reply(.{ .schema = 1, .state = "local" });
    }
    const pin = identity[0..40];
    const result = verifyAll(pin) catch |err| {
        switch (err) {
            error.UnexpectedSigner => print("The signing key does not match the primary fingerprint {s}.\n", .{pin}),
            error.DifferentRelease => print("Install matching packages from the same repository and commit.\n", .{}),
            error.FileUnavailable => print("A file is missing, unreadable, or different from the running executable.\n", .{}),
            error.SignatureFailed, error.InventoryUnavailable => print("Check the installed verification files and GnuPG.\n", .{}),
            else => {},
        }
        return err;
    };
    if (!cli.machine) print("Verified {d} installed files.\nPrimary fingerprint  {s}\nRepository and commit  {s}\n", .{ result.count, pin, identity[41..] });
    try cli.reply(.{ .schema = 1, .state = "verified", .identity = identity, .count = result.count, .manager = if (result.manager) |*value| @as(Text, value) else null, .policy = result.policy });
}

test "only a single full primary fingerprint can authorize a signature" {
    const pin = "0123456789ABCDEF0123456789ABCDEF01234567";
    const line = "[GNUPG:] VALIDSIG ABCD 2026-01-01 1 0 4 0 22 8 00 " ++ pin;
    try std.testing.expect(authentic(line, pin));
    try std.testing.expect(!authentic(line, "ABCD"));
    try std.testing.expect(!authentic(line ++ "\n" ++ line, pin));
    try std.testing.expect(!authentic("[GNUPG:] GOODSIG " ++ pin, pin));
}
