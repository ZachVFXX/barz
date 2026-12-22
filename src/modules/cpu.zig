const std = @import("std");
const Io = std.Io;
const Self = @This();

pub const Data = struct {
    percent: f32,
};

interval: Io.Duration,
file: Io.File,
prev_idle: u64 = 0,
prev_total: u64 = 0,

pub fn init(io: Io, interval: Io.Duration) !Self {
    return .{
        .file = try Io.Dir.cwd().openFile(io, "/proc/stat", .{}),
        .interval = interval,
    };
}

pub fn deinit(self: *Self, io: Io) void {
    self.file.close(io);
}

pub fn read(self: *Self, io: Io) !Data {
    var buf: [256]u8 = undefined;

    const n = try self.file.readPositional(io, &.{&buf}, 0);
    const s = buf[0..n];
    const end = std.mem.indexOfScalar(u8, s, '\n') orelse s.len;

    var it = std.mem.tokenizeScalar(u8, s[0..end], ' ');
    _ = it.next();

    var total: u64 = 0;
    var idle: u64 = 0;
    var col: usize = 0;

    while (it.next()) |tok| : (col += 1) {
        if (col >= 8) break;
        const value = try std.fmt.parseInt(u64, tok, 10);
        total += value;
        if (col == 3 or col == 4) idle += value;
    }

    const dt: f32 = @floatFromInt(total -| self.prev_total);
    const di: f32 = @floatFromInt(idle -| self.prev_idle);

    const percent: f32 = if (self.prev_total != 0 and dt != 0) std.math.clamp(100.0 * (1.0 - di / dt), 0.0, 100.0) else 0.0;

    self.prev_total = total;
    self.prev_idle = idle;

    return .{ .percent = percent };
}
