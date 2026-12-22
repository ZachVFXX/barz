const std = @import("std");
const units = @import("barz").units;
const Io = std.Io;
const Self = @This();

pub const Data = struct {
    total: units.Size,
    available: units.Size,
    used: units.Size,
    percent: f64,
};

interval: Io.Duration,
file: Io.File,

pub fn init(io: Io, interval: Io.Duration) !Self {
    return .{
        .file = try Io.Dir.cwd().openFile(io, "/proc/meminfo", .{}),
        .interval = interval,
    };
}

pub fn deinit(self: *Self, io: Io) void {
    self.file.close(io);
}

pub fn read(self: *Self, io: Io) !Data {
    var buf: [512]u8 = undefined;

    const n = try self.file.readPositional(io, &.{&buf}, 0);
    var lines = std.mem.splitScalar(u8, buf[0..n], '\n');

    var total: ?u64 = null;
    var available: ?u64 = null;

    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "MemTotal:")) total = try kb(line);
        if (std.mem.startsWith(u8, line, "MemAvailable:")) available = try kb(line);
        if (total != null and available != null) break;
    }

    const total_kib = total orelse return error.InvalidMemInfo;
    const available_kib = available orelse return error.InvalidMemInfo;

    if (total_kib == 0) return error.InvalidMemInfo;

    const used_kib = total_kib -| available_kib;

    return .{
        .total = units.from(total_kib, .kib),
        .available = units.from(available_kib, .kib),
        .used = units.from(used_kib, .kib),
        .percent = @as(f64, @floatFromInt(used_kib)) / @as(f64, @floatFromInt(total_kib)) * 100.0,
    };
}

fn kb(line: []const u8) !u64 {
    var it = std.mem.tokenizeAny(u8, line, " \t:");
    _ = it.next();

    const value = it.next() orelse return error.InvalidMemInfo;

    return std.fmt.parseInt(u64, value, 10);
}
