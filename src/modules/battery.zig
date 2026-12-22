const barz = @import("barz");
const Uevents = barz.Uevents;

const std = @import("std");
const Self = @This();

pub const Status = enum { charging, discharging, full, unknown };
pub const Data = struct { percent: u8, status: Status };

events: Uevents(.power_supply),
interval: std.Io.Duration,
cap: std.Io.File,
status: std.Io.File,

pub fn init(io: std.Io, interval: std.Io.Duration) !Self {
    const cap = try std.Io.Dir.cwd().openFile(io, "/sys/class/power_supply/BAT0/capacity", .{});
    errdefer cap.close(io);
    return .{
        .cap = cap,
        .status = try std.Io.Dir.cwd().openFile(io, "/sys/class/power_supply/BAT0/status", .{}),
        .events = .init(),
        .interval = interval,
    };
}

pub fn deinit(self: *Self, io: std.Io) void {
    self.events.deinit();
    self.cap.close(io);
    self.status.close(io);
}

const statuses = std.StaticStringMap(Status).initComptime(.{
    .{ "Charging", .charging },
    .{ "Discharging", .discharging },
    .{ "Full", .full },
});

pub fn read(self: *Self, io: std.Io) !Data {
    var cap_buf: [8]u8 = undefined;
    var st_buf: [16]u8 = undefined;

    const cap_len = try self.cap.readPositional(io, &.{&cap_buf}, 0);
    const st_len = try self.status.readPositional(io, &.{&st_buf}, 0);

    const cap = std.mem.trim(u8, cap_buf[0..cap_len], " \n");
    const st = std.mem.trim(u8, st_buf[0..st_len], " \n");

    return .{
        .percent = try std.fmt.parseInt(u8, cap, 10),
        .status = statuses.get(st) orelse .unknown,
    };
}
