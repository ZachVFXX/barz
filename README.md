# barz

A tiny and fast status bar program for [swaybar](https://github.com/swaywm/sway) (and anything that reads status lines from stdout), written in Zig. A replacement for `i3status`.

## Build

Requires a Zig 0.17.0 toolchain
and a Nerd Font for the icons.

```sh
zig build --release=safe                            # build for release
zig build --release=safe run                        # test it in a terminal
zig build --release=safe --prefix ~/.config/sway/   # install to ~/.config/sway/bin/barz
```

## Use with sway

```
bar {
    position top
    status_command ~/.config/sway/bin/barz
    font pango:Iosevka Nerd Font 14
}
```

Then run `swaymsg reload` or `mod+shift+c` on sway.

## Example


```zig
while (try bar.poll()) {
    defer bar.end();

    if (bar.get(&cpu)) |c| {
        bar.item(.{ .id = "cpu", .urgent = c.percent >= 90 }, "CPU {d:1.0}%", .{c.percent});
    }
}
```

| Call | What it does |
|------|--------------|
| `try bar.poll()` | Start the first frame immediately, then wait for a click, a module event or the next deadline |
| `bar.item(style, fmt, args)` | Append a formatted item |
| `bar.get(&module)` | Get module data and update it if needed |
| `bar.event("module_name")` | Return the next click or scroll event for the item with that ID |
| `bar.refresh(&module)` | Request an immediate refresh on the next frame |
| `bar.end()` | Print the frame if it changed and clear pending clicks |

| Module | Data |
|--------|------|
| `battery` | `percent`, `status` |
| `ram` | `total`, `available`, `used`, `percent` |
| `cpu` | `percent` |
| `clock` | `year`, `month`, `day`, `hour`, `minute`, `second`, `utc_offset` |
| `brightness` | `percent` |
| `speaker`, `micro` | `present`, `percent`, `muted`, `in_use` |


```zig
pub const icon = @import("icon");
icon.md_battery_10 // every name from nerdfonts https://www.nerdfonts.com/cheat-sheet
```

```zig
pub const units = @import("units.zig");
units.from(16_000_000, .kib).to(.gib);

// Example in main.zig
const result = r.used.humanize(.iec);
bar.item(.{ .id = "ram", .urgent = r.percent >= 90 }, "RAM {d:.1} {s}", .{ result.value, result.unit.name() });
```

### Example module

Each left click increments the counter and signals the bar. The module needs no interval.

```zig
const std = @import("std");
const Signal = @import("../helper/signal.zig");
const Self = @This();

pub const Data = struct { count: u64 };

events: Signal,
count: u64 = 0,

pub fn init() !Self {
    return .{ .events = try Signal.init() };
}

pub fn deinit(self: *Self) void {
    self.events.deinit();
}

pub fn increment(self: *Self) void {
    self.count +|= 1;
    self.events.notify();
}

pub fn read(self: *Self, _: std.Io) !Data {
    return .{ .count = self.count };
}
```

To use it, initialize the counter before the loop.

```zig
const Counter = @import("modules/counter.zig");
var counter = try Counter.init();
defer counter.deinit();
```

Add the block and its click handler inside `while (try bar.poll())`.

```zig
if (bar.get(&counter)) |data| {
    bar.item(.{ .id = "counter" }, "Clicks {d}", .{data.count});
}

while (bar.event("counter")) |button| {
    if (button == .left) counter.increment();
}
```

The next `bar.poll()` sees the pending signal. Then `bar.get(&counter)` calls `events.changed()` to consume it and `read()` to get the latest count. Several clicks can trigger a single refresh because the module stores the count.

## License
see `LICENSE`
