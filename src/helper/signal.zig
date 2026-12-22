const std = @import("std");
const linux = std.os.linux;

const Self = @This();

fd: linux.fd_t,

pub fn init() !Self {
    const rc = linux.eventfd(0, linux.EFD.NONBLOCK | linux.EFD.CLOEXEC);
    if (linux.errno(rc) != .SUCCESS) return error.EventFd;
    return .{ .fd = @intCast(rc) };
}

pub fn deinit(self: Self) void {
    _ = linux.close(self.fd);
}

pub fn notify(self: Self) void {
    const one: u64 = 1;
    while (linux.errno(linux.write(self.fd, @ptrCast(&one), 8)) == .INTR) {}
}

/// One eventfd read consumes every pending notification
pub fn changed(self: Self) bool {
    var count: u64 = undefined;
    while (true) {
        switch (linux.errno(linux.read(self.fd, @ptrCast(&count), @sizeOf(u64)))) {
            .SUCCESS => return true,
            .AGAIN => return false,
            .INTR => continue,
            else => return false,
        }
    }
}
