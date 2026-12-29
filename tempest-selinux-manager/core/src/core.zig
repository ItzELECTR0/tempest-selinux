const std = @import("std");
const Z = [*:0]const u8;
const Text = []const u8;
fn eq(a: Text, b: Text) bool {
    return std.mem.eql(u8, a, b);
}

const Editor = extern struct {
    args: [12][4096]u8 = undefined,
    count: u32 = 0,
    admin: bool = false,
    review: bool = false,
    pending: bool = false,

    fn add(self: *Editor, text: Text) !void {
        if (self.count == self.args.len or text.len == 0 or text.len >= self.args[0].len) return error.InvalidArgument;
        const dst = &self.args[self.count];
        @memcpy(dst[0..text.len], text);
        dst[text.len] = 0;
        self.count += 1;
    }

    fn build(self: *Editor, action: Text, name: Text, choice: Text, live: Text, saved: Text, option: bool, preview: bool) !void {
        if (eq(action, "overview") or eq(action, "saved")) {
            self.admin = eq(action, "saved");
            try self.add("status");
            try self.add("--json");
            if (self.admin) try self.add("--saved");
            return;
        }
        if (eq(action, "verify")) {
            try self.add("verify");
            try self.add("--json");
            return;
        }
        if (eq(action, "session")) {
            try self.add("session");
            try self.add("check");
            if (choice.len != 0) return error.InvalidProfile;
            try self.add("--auto");
            try self.add("--json");
            return;
        }
        const permanent = eq(action, "permanent");
        const inspect = eq(action, "inspect");
        const set = eq(action, "set") or permanent;
        if (inspect or set or eq(action, "confirm") or eq(action, "rollback")) {
            if (!identifier(name) or eq(name, "__default__") or eq(name, "root")) return error.InvalidLogin;
            self.admin = true;
            self.review = !inspect and !preview;
            try self.add("profile");
            try self.add(if (set) "set" else action);
            try self.add(name);
            if (set) {
                if (!eq(choice, "user") and !eq(choice, "unconfined")) return error.InvalidProfile;
                try self.add(choice);
                if (permanent) try self.add("--permanent");
                if (option) try self.add("--repair");
            }
            if (!inspect) {
                if (live.len == 0 or !std.ascii.isDigit(live[0])) return error.MissingReview;
                try self.add("--expect");
                try self.add(live);
                if (preview) try self.add("--dry-run");
            }
            try self.add("--json");
            return;
        }
        if (eq(action, "watch")) {
            if (name.len != 0 or option or preview) return error.InvalidScope;
            try self.add("watch");
            try self.add(choice);
            if (!eq(choice, "status")) {
                if (!eq(choice, "start") and !eq(choice, "stop") and !eq(choice, "enable") and !eq(choice, "disable")) return error.InvalidAction;
                if ((!eq(live, "active") and !eq(live, "inactive") and !eq(live, "failed")) or
                    (!eq(saved, "enabled") and !eq(saved, "disabled") and !eq(saved, "enabled-runtime"))) return error.MissingReview;
                self.review = true;
                try self.add("--expect");
                try self.add(live);
                try self.add(saved);
            }
            try self.add("--json");
            return;
        }
        self.review = !preview;
        self.admin = true;
        if (eq(action, "boolean")) {
            if (!identifier(name) or !bit(choice) or !bit(live) or (!option and !bit(saved))) return error.InvalidBoolean;
            try self.add("bool");
            try self.add(name);
            try self.add(choice);
            try self.add("--expect");
            try self.add(live);
            if (option) {
                try self.add("--runtime");
            } else {
                try self.add("--expect-saved");
                try self.add(saved);
            }
        } else if (eq(action, "labels")) {
            if (!eq(choice, "steam") and !eq(choice, "wine") and !eq(choice, "nvidia") and !eq(choice, "all")) return error.InvalidScope;
            self.admin = !preview and eq(choice, "nvidia");
            try self.add(action);
            try self.add(choice);
            if (name.len > 0) {
                if (name[0] != '/' or (!eq(choice, "all") and !eq(choice, "wine")) or std.mem.indexOfAny(u8, name, "\n\r") != null) return error.InvalidPath;
                try self.add("--runner");
                try self.add(name);
            }
        } else if (eq(action, "sync")) {
            try self.add("policy");
            try self.add("sync");
        } else return error.InvalidAction;
        if (preview) try self.add("--dry-run");
        if (eq(action, "labels") or eq(action, "sync")) try self.add("--json");
    }
};

fn identifier(text: Text) bool {
    if (text.len == 0 or text.len > 255 or text[0] == '-') return false;
    for (text) |c| if (!std.ascii.isAlphanumeric(c) and c != '_' and c != '-' and c != '.') return false;
    return true;
}

fn bit(s: Text) bool {
    return eq(s, "on") or eq(s, "off");
}

export fn tempest_plan(e: *Editor, action: Z, name: Z, choice: Z, live: Z, saved: Z, option: bool, preview: bool) bool {
    if (e.pending) return false;
    var plan = Editor{};
    plan.build(std.mem.span(action), std.mem.span(name), std.mem.span(choice), std.mem.span(live), std.mem.span(saved), option, preview) catch return false;
    e.* = plan;
    return true;
}

export fn tempest_start(e: *Editor, approve: bool) bool {
    if (e.pending or e.count == 0 or (e.review and !approve)) return false;
    e.pending = true;
    return true;
}

export fn tempest_finish(e: *Editor, success: bool) void {
    e.pending = false;
    if (success) e.count = 0;
}

test "review binds the draft until completion" {
    const t = std.testing;
    var e = Editor{};
    try t.expect(!tempest_plan(&e, "boolean", "tempest_user_admin", "on", "off", "unknown", false, false));
    try t.expect(tempest_plan(&e, "boolean", "tempest_user_admin", "on", "off", "off", false, false));
    try t.expect(e.admin and !tempest_start(&e, false));
    try t.expect(tempest_start(&e, true));
    try t.expect(!tempest_plan(&e, "sync", "", "", "", "", false, false));
    tempest_finish(&e, false);
    try t.expect(e.count == 7 and !tempest_start(&e, false));
    try t.expect(tempest_start(&e, true));
    tempest_finish(&e, true);
    try t.expect(!tempest_start(&e, true));
}

test "desktop operations never request root" {
    var e = Editor{};
    try std.testing.expect(tempest_plan(&e, "labels", "/tmp/One Wine", "wine", "", "", false, false));
    try std.testing.expect(!e.admin and e.review and e.count == 5);
    try std.testing.expect(tempest_plan(&e, "labels", "", "nvidia", "", "", false, true));
    try std.testing.expect(!e.admin and !e.review);
    try std.testing.expect(tempest_plan(&e, "session", "", "", "", "", false, false));
    try std.testing.expect(!e.admin and !e.review and e.count == 4);
    try std.testing.expect(!tempest_plan(&e, "session", "", "user", "", "", false, false));
    try std.testing.expect(!tempest_plan(&e, "set", "--bad", "user", "", "", false, false));
    try std.testing.expect(!tempest_plan(&e, "run", "", "", "", "", false, false));
}

test "profile writes require reviewed state and a desktop profile" {
    var e = Editor{};
    const expect = std.testing.expect;
    try expect(tempest_plan(&e, "inspect", "test", "", "", "", false, false));
    try expect(e.admin and !e.review);
    try expect(!tempest_plan(&e, "permanent", "test", "user", "", "", false, false));
    try expect(!tempest_plan(&e, "set", "test", "podman", "1000|", "", false, false));
    try expect(tempest_plan(&e, "permanent", "test", "unconfined", "1000|", "", true, false));
    try expect(e.admin and e.review and e.count == 9);
    try expect(!tempest_start(&e, false));
}

test "watch service changes require a reviewed user unit state" {
    var e = Editor{};
    const expect = std.testing.expect;
    try expect(tempest_plan(&e, "watch", "", "status", "", "", false, false));
    try expect(!e.review and !e.admin and e.count == 3);
    try expect(!tempest_plan(&e, "watch", "", "start", "", "", false, false));
    try expect(!tempest_plan(&e, "watch", "/tmp/wine", "start", "inactive", "disabled", false, false));
    try expect(!tempest_plan(&e, "watch", "", "restart", "inactive", "disabled", false, false));
    try expect(tempest_plan(&e, "watch", "", "enable", "active", "disabled", false, false));
    try expect(e.review and !e.admin and e.count == 6 and !tempest_start(&e, false));
}
