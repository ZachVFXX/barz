# barz

A lightweight `i3status` replacement for [swaybar](https://github.com/swaywm/sway), written in Zig. Use the default bar or build your own with the Barz library.

## Build

Requires Zig 0.17.x and a [Nerd Font](https://www.nerdfonts.com/) for the icons.

```sh
zig build --release=safe                          # Build
zig build --release=safe run                      # Preview in a terminal
zig build --release=safe --prefix ~/.config/sway/ # Install
```

## Sway

Add this to `~/.config/sway/config`, then run `swaymsg reload`.

```sway
bar {
    position top
    status_command ~/.config/sway/bin/barz
    font pango:Iosevka Nerd Font 14
}
```

## Example

```zig
while (try bar.poll()) {
    defer bar.end();

    if (bar.get(&cpu)) |c| {
        bar.item(.{ .id = "cpu", .urgent = c.percent >= 90 }, "CPU {d:.0}%", .{c.percent});
    }
}
```

[Wiki](https://github.com/ZachVFXX/barz/wiki) · [New project](https://github.com/ZachVFXX/barz/wiki/Installation) · [Icons](https://github.com/ZachVFXX/barz/wiki/Icons) · [Custom modules](https://github.com/ZachVFXX/barz/wiki/Creating-a-Module)

## License

See [LICENSE](LICENSE).
