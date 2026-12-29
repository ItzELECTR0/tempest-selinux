const std = @import("std");
const Dir = opaque {};
const Path = [:0]const u8;
const eq = std.mem.eql;
const print = std.debug.print;

extern fn open_dir([*:0]const u8) ?*Dir;
extern fn next_name(*Dir) ?[*:0]const u8;
extern fn closedir(*Dir) c_int;
extern fn watch_dir(c_int, *Dir, c_int) c_int;
extern fn new_monitor() c_int;
extern fn changed(c_int) c_int;
extern fn labels_start() c_int;
extern fn labels_end() void;
extern fn sd_notify(c_int, [*:0]const u8) c_int;
extern fn desktop_domain() c_int;
extern fn check_inode([*:0]const u8, [*:0]const u8, c_int, c_int, c_int, c_int) c_int;
extern fn close(c_int) c_int;

pub const Options = struct {
    steam: bool = true,
    wine: bool = true,
    apply: bool = false,
    watch: bool = false,
    runners: [32]Path = undefined,
    count: usize = 0,

    pub fn addRunner(self: *Options, path: Path) !void {
        if (self.count == self.runners.len or path.len < 2 or path[0] != '/') return error.BadRunner;
        var parts = std.mem.splitScalar(u8, path[1..], '/');
        while (parts.next()) |part| {
            if (part.len == 0 or eq(u8, part, "..") or eq(u8, part, ".")) return error.BadRunner;
        }
        self.runners[self.count] = path;
        self.count += 1;
    }
};

const Kind = enum {
    runner,
    loader,
    custom,
    image,
    nvml,
    client,
    prefix,
    driver,
    fn label(self: Kind) [*:0]const u8 {
        return switch (self) {
            .loader, .custom => "tempest_wine_loader_t",
            .image, .nvml, .client => "tempest_steam_runtime_t",
            .prefix => "tempest_proton_system_t",
            .driver => "tempest_proton_graphics_t",
            .runner => unreachable,
        };
    }
};

const loaders = [_]Path{ "wine", "wine64", "wine-preloader", "wine64-preloader", "wineserver", "wineserver64" };
const graphics = [_]Path{ "d3d9.dll", "d3d10core.dll", "d3d11.dll", "d3d12.dll", "d3d12core.dll", "dxgi.dll", "nvapi.dll", "nvapi64.dll" };
const steam = ".local/share/Steam";
const library = "Gaming/SteamLibrary";

fn imageName(name: []const u8) bool {
    for ([_][]const u8{ ".dll", ".exe", ".sys", ".drv", ".acm", ".ax", ".cpl", ".ocx" }) |ext| {
        if (name.len > ext.len and std.mem.endsWith(u8, name, ext)) return true;
    }
    return false;
}

fn match(pattern: []const u8, name: []const u8) bool {
    if (name.len == 0 or name[0] == '.') return false;
    if (eq(u8, pattern, "#")) {
        for (name) |ch| if (!std.ascii.isDigit(ch)) return false;
        return true;
    }
    return std.mem.endsWith(u8, pattern, "*") and std.mem.startsWith(u8, name, pattern[0 .. pattern.len - 1]);
}

const Scan = struct {
    options: *const Options,
    monitor: c_int,
    checked: usize = 0,
    fixes: usize = 0,
    failures: usize = 0,

    fn file(self: *Scan, path: Path, kind: Kind) void {
        const result = check_inode(path.ptr, kind.label(), @intFromBool(kind == .prefix), @intFromBool(kind == .loader or kind == .custom), @intFromBool(kind == .custom), @intFromBool(self.options.apply));
        switch (result) {
            0 => return,
            1 => {},
            2 => {
                if (self.fixes < 8) print("{s} -> {s}\n", .{ path, kind.label() });
                self.fixes += 1;
            },
            else => {
                if (self.failures < 8) print("Could not check or label {s}\n", .{path});
                self.failures += 1;
                return;
            },
        }
        self.checked += 1;
    }

    fn runner(self: *Scan, root: Path, custom: bool, steam_images: bool) !void {
        if (self.options.wine) {
            inline for (.{ "", "files/", "dist/" }) |prefix| {
                inline for (.{ "bin", "lib/wine/i386-unix", "lib/wine/x86_64-unix", "lib64/wine/i386-unix", "lib64/wine/x86_64-unix" }) |dir| {
                    try self.walk(root, prefix ++ dir, if (custom) .custom else .loader);
                }
            }
        }
        if (self.options.steam and steam_images) {
            inline for (.{ "files/lib/wine/", "files/lib64/wine/" }) |base| {
                try self.walk(root, base ++ "i386-windows", .image);
                try self.walk(root, base ++ "x86_64-windows", .image);
                try self.walk(root, base ++ "nvidia-libs/nvml/wine/x86_64-windows", .nvml);
            }
        }
    }

    // Only descend into known directory layouts. Wildcards consume one
    // component, # means a decimal Steam app ID. No recursive prefix scans.
    fn walk(self: *Scan, root: Path, tail: []const u8, kind: Kind) anyerror!void {
        const dir = open_dir(root.ptr) orelse return;
        defer _ = closedir(dir);
        if (self.monitor >= 0) {
            const leaf = tail.len == 0 and kind != .runner;
            const dirty = watch_dir(self.monitor, dir, @intFromBool(leaf));
            if (dirty < 0) return error.WatchLimit;
            if (leaf and dirty == 0) {
                if (kind == .prefix) try self.walk(root, "drivers", .driver);
                return;
            }
        }
        var buf: [4096]u8 = undefined;
        if (tail.len != 0) {
            const end = std.mem.indexOfScalar(u8, tail, '/') orelse tail.len;
            const component = tail[0..end];
            const rest = if (end == tail.len) "" else tail[end + 1 ..];
            if (std.mem.endsWith(u8, component, "*") or eq(u8, component, "#")) {
                while (next_name(dir)) |ptr| {
                    const name = std.mem.span(ptr);
                    if (match(component, name)) try self.walk(try join(&buf, root, name), rest, kind);
                }
            } else try self.walk(try join(&buf, root, component), rest, kind);
            return;
        }

        switch (kind) {
            .runner => try self.runner(root, false, std.mem.indexOf(u8, root, "/.local/share/Steam/") != null),
            .loader, .custom => for (loaders) |name| self.file(try join(&buf, root, name), kind),
            .image => while (next_name(dir)) |ptr| {
                const name = std.mem.span(ptr);
                if (imageName(name)) self.file(try join(&buf, root, name), kind);
            },
            .nvml => self.file(try join(&buf, root, "nvml.dll"), kind),
            .client => self.file(try join(&buf, root, "steamclient.so"), kind),
            .prefix => {
                self.file(root, kind);
                for (graphics) |name| self.file(try join(&buf, root, name), .driver);
                try self.walk(root, "drivers", .driver);
            },
            .driver => self.file(try join(&buf, root, "sharedgpures.sys"), kind),
        }
    }

    fn run(self: *Scan, home: Path) !void {
        if (self.options.count > 0) {
            for (self.options.runners[0..self.options.count]) |root| {
                if (self.monitor >= 0) {
                    const split = std.mem.lastIndexOfScalar(u8, root, '/').?;
                    var parent_buf: [4096]u8 = undefined;
                    const parent = try std.fmt.bufPrintSentinel(&parent_buf, "{s}", .{root[0..@max(1, split)]}, 0);
                    const dir = open_dir(parent.ptr) orelse return error.InvalidRunnerParent;
                    defer _ = closedir(dir);
                    if (watch_dir(self.monitor, dir, 0) < 0) return error.WatchLimit;
                }
                const before = self.checked;
                try self.runner(root, true, false);
                if (before == self.checked and !self.options.watch) {
                    print("No eligible Wine loaders in {s}\n", .{root});
                    self.failures += 1;
                }
            }
            return;
        }
        try self.walk(home, steam ++ "/compatibilitytools.d/*", .runner);
        inline for (.{ steam, library }) |base| {
            if (self.options.wine or eq(u8, base, steam))
                try self.walk(home, base ++ "/steamapps/common/Proton*", .runner);
            if (self.options.steam) {
                inline for (.{ "system32", "syswow64" }) |dir|
                    try self.walk(home, base ++ "/steamapps/compatdata/#/pfx/drive_c/windows/" ++ dir, .prefix);
            }
        }
        if (self.options.steam) {
            try self.walk(home, steam ++ "/steamrt32", .client);
            try self.walk(home, steam ++ "/steamrt64", .client);
        }
        if (self.options.wine) {
            for ([_][]const u8{ ".local/share/umu/compatibilitytools.d/*", ".config/heroic/tools/proton/*", ".config/heroic/tools/wine/*", ".local/share/bottles/runners/*", ".local/share/lutris/runners/wine/*", ".local/share/lutris/runners/proton/*" }) |path|
                try self.walk(home, path, .runner);
        }
    }
};

fn join(buf: []u8, root: Path, name: []const u8) !Path {
    return std.fmt.bufPrintSentinel(buf, "{s}/{s}", .{ root, name }, 0);
}

pub fn reconcile(opts: *const Options, home: Path) !void {
    if (opts.watch and desktop_domain() != 1) return error.UnconfinedDesktopRequired;
    const dir = open_dir(home.ptr) orelse return error.InvalidHome;
    _ = closedir(dir);
    const fd = if (opts.watch) new_monitor() else -1;
    if (opts.watch and fd < 0) return error.InotifyUnavailable;
    defer if (fd >= 0) {
        _ = close(fd);
    };
    var first = true;
    while (true) {
        if (labels_start() != 0) return error.TempestPolicyUnavailable;
        var scan = Scan{ .options = opts, .monitor = fd };
        {
            defer labels_end();
            try scan.run(home);
        }
        if (first or scan.fixes + scan.failures > 0)
            print("Checked {d}, {s} {d}, errors {d}\n", .{ scan.checked, if (opts.apply) "repaired" else "would repair", scan.fixes, scan.failures });
        if (!opts.watch) {
            try @import("main.zig").reply(.{ .schema = 1, .checked = scan.checked, .fixes = scan.fixes, .failures = scan.failures });
            if (scan.failures > 0) return error.IncompleteScan;
            return;
        }
        if (first) {
            // A service start should wait for the initial scan and inotify watches.
            if (sd_notify(0, "READY=1") < 0) return error.WatchNotifyFailed;
            print("Watching runtime directories for updates.\n", .{});
        }
        first = false;
        if (changed(fd) != 0) return error.InotifyReadFailed;
    }
}

test "runner and prefix matching" {
    try std.testing.expect(match("Proton*", "Proton - Experimental"));
    try std.testing.expect(!match("Proton*", "Another Game"));
    try std.testing.expect(match("#", "123"));
    try std.testing.expect(!match("#", "123abc"));
    try std.testing.expect(imageName("dxgi.dll"));
    try std.testing.expect(!imageName("notes.txt"));
    var options: Options = .{};
    try std.testing.expectError(error.BadRunner, options.addRunner("/tmp/../usr"));
}
