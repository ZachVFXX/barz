const std = @import("std");
const barz = @import("barz");
const Uevents = barz.Uevents;
const Io = std.Io;
const Self = @This();

pub const Data = struct {
    percent: u8,
};

gpa: std.mem.Allocator,
events: Uevents(.backlight),
interval: Io.Duration,
file: Io.File,
max: u32,
path: []u8,

pub fn init(io: Io, gpa: std.mem.Allocator, name: []const u8, interval: Io.Duration) !Self {
    const path = try gpa.print("/sys/class/backlight/{s}/brightness", .{name});
    errdefer gpa.free(path);

    const max_path = try gpa.print("/sys/class/backlight/{s}/max_brightness", .{name});
    defer gpa.free(max_path);

    const file = try Io.Dir.cwd().openFile(io, path, .{});
    errdefer file.close(io);

    const max_file = try Io.Dir.cwd().openFile(io, max_path, .{});
    defer max_file.close(io);

    const max = try readNumber(io, max_file);
    if (max == 0) return error.InvalidMaxBrightness;

    return .{
        .gpa = gpa,
        .events = .init(),
        .interval = interval,
        .file = file,
        .max = max,
        .path = path,
    };
}

pub fn deinit(self: *Self, io: Io) void {
    self.events.deinit();
    self.file.close(io);
    self.gpa.free(self.path);
}

pub fn read(self: *Self, io: Io) !Data {
    const cur = try readNumber(io, self.file);

    return .{
        .percent = @intCast(@min(100, @as(u64, cur) * 100 / self.max)),
    };
}

pub fn adjust(self: *Self, io: Io, delta: i32) !void {
    if (delta == 0) return;

    const cur = try readNumber(io, self.file);

    var step: i64 = @divTrunc(@as(i64, self.max) * delta, 100);
    if (step == 0) step = if (delta > 0) 1 else -1;

    const next: u32 = @intCast(std.math.clamp(
        @as(i64, cur) + step,
        1,
        self.max,
    ));

    var buf: [16]u8 = undefined;
    const text = try std.fmt.bufPrint(&buf, "{d}", .{next});

    const file = try Io.Dir.cwd().openFile(io, self.path, .{
        .mode = .write_only,
    });
    defer file.close(io);

    try file.writeStreamingAll(io, text);
}

fn readNumber(io: Io, file: Io.File) !u32 {
    var buf: [16]u8 = undefined;
    const n = try file.readPositional(io, &.{&buf}, 0);

    return std.fmt.parseInt(u32, std.mem.trim(u8, buf[0..n], " \n"), 10);
}
