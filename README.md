# Barz

A fast and lightweight `i3status` replacement for [swaybar](https://github.com/swaywm/sway), written in Zig. Use the default bar or build your own with the Barz library.

## Build

Requires Zig 0.17.x and a [Nerd Font](https://www.nerdfonts.com/) for the icons.

```sh
zig build --release=safe                          # Build
zig build --release=safe run                      # Preview in a terminal
zig build --release=safe --prefix ~/.config/sway/ # Install
```
or use it easily as a [library](https://github.com/ZachVFXX/barz/wiki/Installation) 

## Sway

Add this to `~/.config/sway/config`, then run `swaymsg reload`.

```sway
bar {
    position top
    status_command ~/.config/sway/bin/barz
    font pango:Iosevka Nerd Font 14
}
```

## [Example](https://github.com/ZachVFXX/barz/wiki)


```zig
const std = @import("std");
const Bar = @import("barz").Bar;
const modules = @import("modules");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var clock = try modules.clock.init(io, init.gpa, .fromSeconds(1));
    defer clock.deinit(io);

    var output: [4096]u8 = undefined;
    var events: [512]u8 = undefined;
    var bar = Bar.init(io, &output, &events);

    while (try bar.poll()) {
        defer bar.end();

        if (bar.get(&clock)) |t| {
            bar.item(.{ .id = "clock" }, "{d:0>2}:{d:0>2}:{d:0>2}", .{
                t.hour, t.minute, t.second,
            });
        }
    }
}
```

[Wiki](https://github.com/ZachVFXX/barz/wiki) · [New project](https://github.com/ZachVFXX/barz/wiki/Installation) · [Icons](https://github.com/ZachVFXX/barz/wiki/Icons) · [Custom modules](https://github.com/ZachVFXX/barz/wiki/Creating-a-Module)

## License

See [LICENSE](LICENSE).
