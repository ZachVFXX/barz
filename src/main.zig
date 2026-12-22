const std = @import("std");
const Bar = @import("bar.zig");
const Clock = @import("modules/clock.zig");
const Battery = @import("modules/battery.zig");
const Cpu = @import("modules/cpu.zig");
const Ram = @import("modules/ram.zig");
const Brightness = @import("modules/brightness.zig");
const Pipewire = @import("modules/pipewire.zig");
const icon = @import("icon");
const builtin = @import("builtin");
const units = @import("units.zig");

pub const std_options: std.Options = .{
    .log_scope_levels = &.{
        .{ .scope = .wrap_dlfcn, .level = if (builtin.optimize != .debug) .err else .info },
    },
};

const battery_icons = [_][]const u8{
    icon.md_battery_outline,
    icon.md_battery_10,
    icon.md_battery_20,
    icon.md_battery_30,
    icon.md_battery_40,
    icon.md_battery_50,
    icon.md_battery_60,
    icon.md_battery_70,
    icon.md_battery_80,
    icon.md_battery_90,
    icon.md_battery,
};

const battery_charging_icons = [_][]const u8{
    icon.md_battery_charging_outline,
    icon.md_battery_charging_10,
    icon.md_battery_charging_20,
    icon.md_battery_charging_30,
    icon.md_battery_charging_40,
    icon.md_battery_charging_50,
    icon.md_battery_charging_60,
    icon.md_battery_charging_70,
    icon.md_battery_charging_80,
    icon.md_battery_charging_90,
    icon.md_battery_charging_100,
};

const cpu_icon = if (builtin.target.ptrBitWidth() == 64) icon.md_cpu_64_bit else icon.md_cpu_32_bit;

const clock_icons = [_][]const u8{
    icon.md_clock_time_twelve,
    icon.md_clock_time_one,
    icon.md_clock_time_two,
    icon.md_clock_time_three,
    icon.md_clock_time_four,
    icon.md_clock_time_five,
    icon.md_clock_time_six,
    icon.md_clock_time_seven,
    icon.md_clock_time_eight,
    icon.md_clock_time_nine,
    icon.md_clock_time_ten,
    icon.md_clock_time_eleven,
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;

    var cpu = try Cpu.init(io, gpa, .fromSeconds(1));
    defer cpu.deinit(io);

    var ram = try Ram.init(io, gpa, .fromSeconds(2));
    defer ram.deinit(io);

    var battery = try Battery.init(io, gpa, .fromSeconds(30));
    defer battery.deinit(io);

    var brightness = try Brightness.init(io, gpa, "amdgpu_bl0", .fromMilliseconds(25));
    defer brightness.deinit(io);

    var audio = try Pipewire.init(io, gpa, .fromMilliseconds(25));
    defer audio.deinit(io);

    var clock = try Clock.init(io, init.gpa, .fromSeconds(1));
    defer clock.deinit(io);

    var output_buffer: [512]u8 = undefined;
    var event_buffer: [512]u8 = undefined;
    var bar = Bar.init(io, &output_buffer, &event_buffer);
    var i: usize = 0;
    while (true) {
        i += 1;
        bar.begin();
        defer bar.end();

        while (bar.event("speaker")) |b| {
            switch (b) {
                .left => audio.toggleMute(.speaker),
                .scroll_up => audio.adjustVolume(.speaker, 5),
                .scroll_down => audio.adjustVolume(.speaker, -5),
                else => continue,
            }
        }

        while (bar.event("micro")) |b| {
            switch (b) {
                .left => audio.toggleMute(.micro),
                .scroll_up => audio.adjustVolume(.micro, 5),
                .scroll_down => audio.adjustVolume(.micro, -5),
                else => continue,
            }
        }

        while (bar.event("brightness")) |b| {
            switch (b) {
                .scroll_up => {
                    try brightness.adjust(init.io, 5);
                    bar.refresh(&brightness);
                },
                .scroll_down => {
                    try brightness.adjust(init.io, -5);
                    bar.refresh(&brightness);
                },
                else => continue,
            }
        }

        if (bar.get(&cpu)) |c| bar.item(.{ .id = "cpu", .text_color = if (c.percent < 90) null else "#ff4114", .min_width = .{ .text = "CPU 00%" }, .@"align" = .left }, "CPU {d: >2.0}%", .{c.percent});

        if (bar.get(&ram)) |r| {
            const result = r.used.humanize(.iec);
            bar.item(.{ .id = "ram", .text_color = if (r.percent < 90) null else "#ff4114" }, "RAM {d:.1} {s}", .{ result.value, result.unit.name() });
        }

        if (bar.get(&audio)) |d| {
            if (d.speaker.present) {
                bar.item(.{ .id = "speaker" }, "{s} {d: >3.0}% {s}", .{
                    if (d.speaker.muted) icon.md_volume_off else icon.md_volume_high,
                    d.speaker.percent,
                    if (d.speaker.in_use) icon.cod_circle_filled else icon.cod_circle,
                });
            }
            if (d.micro.present) {
                bar.item(.{ .id = "micro" }, "{s} {d: >3.0}% {s}", .{
                    if (d.micro.muted) icon.md_microphone_off else icon.md_microphone,
                    d.micro.percent,
                    if (d.micro.in_use) icon.cod_circle_filled else icon.cod_circle,
                });
            }
        }

        if (bar.get(&brightness)) |b| bar.item(.{ .id = "brightness", .min_width = .{ .text = "100%  " }, .@"align" = .left }, "{s} {d: >3.0}%", .{ icon.md_brightness_7, b.percent });

        if (bar.get(&battery)) |b| {
            const idx = @min(b.percent / 10, battery_icons.len - 1);
            const battery_icon = if (b.status == .charging) battery_charging_icons[idx] else battery_icons[idx];
            bar.item(.{ .id = "battery" }, "{d: >3.0}% {s}", .{ b.percent, battery_icon });
        }

        if (bar.get(&clock)) |t| {
            bar.item(.{ .id = "clock" }, "{s} {d:0>2}:{d:0>2}:{d:0>2}", .{ clock_icons[t.hour % 12], t.hour, t.minute, t.second });
            bar.item(.{ .id = "date" }, "{s} {d}-{d:0>2}-{d:0>2}", .{ icon.fa_calendar_day, t.year, t.month, t.day });
        }
    }
}
