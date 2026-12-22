const std = @import("std");
const linux = std.os.linux;

pub const Subsystem = enum {
    power_supply,
    backlight,
    bluetooth,
    net,
    usb,
    input,
    sound,
    thermal,
    drm,
    block,
    pci,
    platform,
    acpi,
    leds,
    hwmon,
    rfkill,
    video4linux,
    hid,
    tty,
    cpu,
    memory,
};

/// If netlink is unavailable -1, Bar uses the interval
pub fn Uevents(comptime subsystem: Subsystem) type {
    return struct {
        const Self = @This();
        const filter = "SUBSYSTEM=" ++ @tagName(subsystem);

        fd: linux.fd_t = -1,
        pub fn init() Self {
            const S = linux.SOCK;
            const rc = linux.socket(linux.AF.NETLINK, S.DGRAM | S.NONBLOCK | S.CLOEXEC, linux.NETLINK.KOBJECT_UEVENT);
            if (linux.errno(rc) != .SUCCESS) return .{};
            const fd: linux.fd_t = @intCast(rc);
            const addr: linux.sockaddr.nl = .{ .pid = 0, .groups = 1 };
            if (linux.errno(linux.bind(fd, @ptrCast(&addr), @sizeOf(linux.sockaddr.nl))) != .SUCCESS) {
                _ = linux.close(fd);
                return .{};
            }
            return .{ .fd = fd };
        }
        pub fn deinit(self: *Self) void {
            if (self.fd >= 0) _ = linux.close(self.fd);
            self.fd = -1;
        }
        pub fn changed(self: *Self) bool {
            if (self.fd < 0) return false;
            var buf: [8192]u8 = undefined;
            var found = false;
            // Bound each batch so a busy device cannot monopolize the loop
            for (0..64) |_| {
                const n = linux.read(self.fd, &buf, buf.len);
                switch (linux.errno(n)) {
                    .SUCCESS => {
                        if (n == 0) break;
                        var fields = std.mem.tokenizeScalar(u8, buf[0..n], 0);
                        while (fields.next()) |field| {
                            if (std.mem.eql(u8, field, filter)) found = true;
                        }
                    },
                    .AGAIN => break,
                    .INTR => continue,
                    .NOBUFS => found = true,
                    else => {
                        self.deinit();
                        return true;
                    },
                }
            }
            return found;
        }
    };
}
