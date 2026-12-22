const std = @import("std");
const Io = std.Io;
const Self = @This();

pub const Data = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,
    utc_offset: i32,
};

interval: Io.Duration,
tz: std.tz.Tz,

pub fn init(io: Io, gpa: std.mem.Allocator, interval: Io.Duration) !Self {
    const buf = try Io.Dir.cwd().readFileAlloc(
        io,
        "/etc/localtime",
        gpa,
        .limited(1024 * 1024),
    );
    defer gpa.free(buf);

    var reader = Io.Reader.fixed(buf);

    return .{
        .tz = try std.tz.Tz.parse(gpa, &reader),
        .interval = interval,
    };
}

pub fn deinit(self: *Self, _: Io) void {
    self.tz.deinit();
}

pub fn read(self: *Self, io: Io) !Data {
    const utc: i64 = @intCast(@divFloor(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s));

    var off: i32 = if (self.tz.timetypes.len > 0) self.tz.timetypes[0].offset else 0;

    for (self.tz.transitions) |tr| {
        if (tr.ts > utc) break;
        off = tr.timetype.offset;
    }

    const es = std.time.epoch.EpochSeconds{ .secs = @intCast(utc + off) };

    const yd = es.getEpochDay().calculateYearDay();
    const md = yd.calculateMonthDay();
    const ds = es.getDaySeconds();

    return .{
        .year = yd.year,
        .month = md.month.numeric(),
        .day = md.day_index + 1,
        .hour = ds.getHoursIntoDay(),
        .minute = ds.getMinutesIntoHour(),
        .second = ds.getSecondsIntoMinute(),
        .utc_offset = off,
    };
}
