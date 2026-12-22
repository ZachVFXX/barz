const std = @import("std");
const Io = std.Io;
const linux = std.os.linux;
const i3bar = @import("i3bar.zig");
const Bar = @This();

const max_scheduling_state = 16;
const data_cap = 128;

pub const Border = struct {
    color: ?[]const u8 = null,
    top: ?i32 = null,
    right: ?i32 = null,
    bottom: ?i32 = null,
    left: ?i32 = null,
};

pub const Separator = struct {
    visible: ?bool = null,
    width: ?i32 = null,
};

pub const Align = enum {
    center,
    right,
    left,
};

pub const Style = struct {
    id: ?[]const u8 = null,
    text_color: ?[]const u8 = null,
    background_color: ?[]const u8 = null,
    urgent: bool = false,
    border: ?Border = null,
    @"align": ?Align = null,
    separator: ?Separator = null,
    min_width: ?i3bar.MinWidth = null,
};

const SchedulingState = struct {
    key: usize,
    fd: linux.fd_t = -1,
    valid: bool = false,
    ready: bool = false,
    next_due: i96 = 0,
    data: [data_cap]u8 align(16) = undefined,
};

io: Io,

output_buffer: []u8,
len: usize = 0,
blocks: usize = 0,
started: bool = false,
running: bool = true,

scheduling_states: [max_scheduling_state]SchedulingState = undefined,
n_scheduling_states: usize = 0,

now: i96 = 0,
wake: i96 = std.math.maxInt(i96),
dirty: bool = true,

events: i3bar.Events,
in_buf: [512]u8 = undefined,
in_len: usize = 0,
stdin_open: bool = true,

pub fn init(io: Io, output_buffer: []u8, event_buffer: []u8) Bar {
    std.debug.assert(output_buffer.len > 16);
    return .{ .io = io, .output_buffer = output_buffer, .events = .init(event_buffer) };
}

pub fn poll(self: *Bar) !bool {
    if (!self.running) return false;
    if (self.started) try self.wait();
    if (!self.started) {
        self.started = true;
        self.write("{\"version\":1,\"click_events\":true}\n[\n");
    }
    self.output_buffer[0] = '[';
    self.len = 1;
    self.blocks = 0;
    self.now = nowNs(self.io);
    self.wake = std.math.maxInt(i96);
    return true;
}

/// Call from the main loop to exit after the current frame.
pub fn stop(self: *Bar) void {
    self.running = false;
}

pub fn get(self: *Bar, module: anytype) ?@TypeOf(module.*).Data {
    return self.getAs(@TypeOf(module.*), module);
}

/// Explicit type argument for editors that struggle to infer get()'s result.
pub fn getAs(self: *Bar, comptime M: type, module: *M) ?M.Data {
    const D = ?M.Data;
    comptime std.debug.assert(@sizeOf(D) <= data_cap and @alignOf(D) <= 16);

    const state = self.schedulingStateFor(@intFromPtr(module));
    if (@hasField(M, "events")) {
        if (state.ready) {
            state.ready = false;
            if (module.events.changed()) state.next_due = 0;
        }
        // A failed Netlink reader may have disabled its descriptor
        state.fd = module.events.fd;
    }
    const cached: *D = @ptrCast(&state.data);

    if (!state.valid or state.next_due <= self.now) {
        const fresh: D = module.read(self.io) catch null;

        if (!state.valid or !std.meta.eql(fresh, cached.*)) {
            cached.* = fresh;
            self.dirty = true;
        }

        if (@hasField(M, "interval")) {
            const step = module.interval.nanoseconds;
            state.next_due = if (state.valid and state.next_due != 0) state.next_due + step else self.now + step;
            if (state.next_due <= self.now) state.next_due = self.now + step;
        } else {
            state.next_due = std.math.maxInt(i96);
        }
        state.valid = true;
    }

    self.wake = @min(self.wake, state.next_due);
    return cached.*;
}

pub fn item(self: *Bar, style: Style, comptime fmt: []const u8, args: anytype) void {
    var tmp: [256]u8 = undefined;
    var tw = Io.Writer.fixed(&tmp);
    tw.print(fmt, args) catch return;

    var w = Io.Writer.fixed(self.output_buffer[self.len .. self.output_buffer.len - 3]);
    if (self.blocks > 0) w.writeAll(",") catch return;

    const border: Border = style.border orelse .{};
    const sep: Separator = style.separator orelse .{};

    std.json.Stringify.value(i3bar.Block{
        .name = style.id,
        .full_text = tw.buffered(),
        .color = style.text_color,
        .background = style.background_color,
        .urgent = if (style.urgent) true else null,
        .border = border.color,
        .border_top = border.top,
        .border_right = border.right,
        .border_bottom = border.bottom,
        .border_left = border.left,
        .@"align" = if (style.@"align") |al| @tagName(al) else null,
        .separator = sep.visible,
        .separator_block_width = sep.width,
        .min_width = style.min_width,
    }, .{ .emit_null_optional_fields = false }, &w) catch return;

    self.len += w.buffered().len;
    self.blocks += 1;
}

pub fn event(self: *Bar, name: []const u8) ?i3bar.Button {
    return self.events.take(name);
}

pub fn end(self: *Bar) void {
    if (self.dirty) {
        self.dirty = false;
        @memcpy(self.output_buffer[self.len..][0..3], "],\n");
        self.write(self.output_buffer[0 .. self.len + 3]);
    }

    self.events.reset();
}

fn write(self: *Bar, bytes: []const u8) void {
    Io.File.stdout().writeStreamingAll(self.io, bytes) catch {};
}

fn wait(self: *Bar) !void {
    const n = self.n_scheduling_states + 1;
    var fds: [max_scheduling_state + 1]linux.pollfd = undefined;
    fds[0] = .{ .fd = if (self.stdin_open) 0 else -1, .events = linux.POLL.IN };
    for (self.scheduling_states[0 .. n - 1], 1..) |*s, i| {
        fds[i] = .{ .fd = s.fd, .events = linux.POLL.IN };
        s.fd = -1;
    }

    while (true) {
        const ns = std.math.clamp(self.wake - nowNs(self.io), 0, 3600 * std.time.ns_per_s);
        var ts: linux.timespec = .{
            .sec = @intCast(@divTrunc(ns, std.time.ns_per_s)),
            .nsec = @intCast(@mod(ns, std.time.ns_per_s)),
        };
        switch (linux.errno(linux.ppoll(&fds, n, &ts, null))) {
            .SUCCESS => break,
            .INTR => continue,
            else => return error.PollFailed,
        }
    }

    const P = linux.POLL;
    const input = fds[0].revents;
    if (input & (P.ERR | P.NVAL) != 0) self.stdin_open = false;
    if (input & (P.IN | P.HUP) != 0) {
        self.readEvents();
        if (!self.events.isEmpty()) self.dirty = true;
    }

    for (fds[1..n], 0..) |p, i| {
        if (p.revents & (P.HUP | P.NVAL) != 0)
            return error.ModuleFdFailed;
        if (p.revents & (P.IN | P.ERR) != 0)
            self.scheduling_states[i].ready = true;
    }
}

fn readEvents(self: *Bar) void {
    const free = self.in_buf[self.in_len..];
    const rc = linux.read(0, free.ptr, free.len);
    if (rc == 0) {
        self.stdin_open = false;
        return;
    }
    switch (linux.errno(rc)) {
        .SUCCESS => {},
        .INTR, .AGAIN => return,
        else => {
            self.stdin_open = false;
            return;
        },
    }
    self.in_len += @intCast(rc);

    var start: usize = 0;
    while (std.mem.indexOfScalarPos(u8, self.in_buf[0..self.in_len], start, '\n')) |nl| {
        self.events.parse(self.in_buf[start..nl]);
        start = nl + 1;
    }

    const rest = self.in_len - start;
    std.mem.copyForwards(u8, self.in_buf[0..rest], self.in_buf[start..self.in_len]);
    self.in_len = rest;
    if (self.in_len == self.in_buf.len) self.in_len = 0;
}

fn schedulingStateFor(self: *Bar, key: usize) *SchedulingState {
    for (self.scheduling_states[0..self.n_scheduling_states]) |*s| {
        if (s.key == key) return s;
    }
    std.debug.assert(self.n_scheduling_states < max_scheduling_state);
    const s = &self.scheduling_states[self.n_scheduling_states];
    self.n_scheduling_states += 1;
    s.* = .{ .key = key };
    return s;
}

pub fn refresh(self: *Bar, module: anytype) void {
    self.schedulingStateFor(@intFromPtr(module)).next_due = 0;
    self.wake = 0;
}

fn nowNs(io: Io) i96 {
    return Io.Timestamp.now(io, .awake).nanoseconds;
}
