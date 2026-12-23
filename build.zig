const std = @import("std");

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const with_modules = b.option(bool, "modules", "Expose the built-in modules") orelse b.isRoot();
    const with_icons = b.option(bool, "icons", "Expose Nerd Font icons") orelse b.isRoot();

    const barz = b.addModule("barz", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const modules = if (with_modules) blk: {
        const pipewire = try b.dependencyLazy("pipewire", .{
            .target = target,
            .optimize = optimize,
        });
        const mod = b.addModule("modules", .{
            .root_source_file = b.path("src/modules/root.zig"),
            .target = target,
            .optimize = optimize,
        });
        mod.addImport("barz", barz);
        mod.addImport("pipewire", pipewire.module("pipewire"));
        break :blk mod;
    } else null;

    const icon = if (with_icons)
        try iconModule(b, try b.dependencyLazy("glyphs", .{}))
    else
        null;

    // The bundled configuration imports both optional modules
    if (!b.isRoot() or !with_modules or !with_icons) return;

    const exe = b.addExecutable(.{
        .name = "barz",
        .linkage = .static,
        .root_module = b.createModule(.{
            .root_source_file = b.path("default/main.zig"),
            .target = target,
            .optimize = optimize,
            .strip = true,
            .imports = &.{
                .{ .name = "barz", .module = barz },
                .{ .name = "modules", .module = modules.? },
                .{ .name = "icons", .module = icon.? },
            },
        }),
    });

    b.installArtifact(exe);

    const run_step = b.step("run", "Run the bar in your terminal");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.addPassthruArgs();
}

fn iconModule(b: *std.Build, dep: *std.Build.Dependency) !*std.Build.Module {
    const dir = dep.builder.root.root_dir.handle;
    const alloc = b.allocator;

    b.dependOnFileContents(dep.path("mappings.json"));
    const json = try dir.readFileAlloc(b.graph.io, "mappings.json", alloc, .unlimited);
    const icons = (try std.json.parseFromSliceLeaky(std.json.ArrayHashMap(u21), alloc, json, .{})).map;

    var source = std.Io.Writer.Allocating.init(alloc);
    const out = &source.writer;
    b.dependOnFileContents(dep.path("LICENSE"));
    const license = try dir.readFileAlloc(b.graph.io, "LICENSE", alloc, .unlimited);
    try out.writeAll("// Nerd Fonts - Copyright (c) 2014 Ryan L McIntyre\n");
    var lines = std.mem.tokenizeScalar(u8, license, '\n');
    while (lines.next()) |line| try out.print("// {s}\n", .{line});
    try out.writeByte('\n');

    var tags = std.Io.Writer.Allocating.init(alloc);
    var aliases = std.Io.Writer.Allocating.init(alloc);
    var names = std.AutoHashMap(u21, []const u8).init(alloc);
    for (icons.keys(), icons.values()) |key, code| {
        const name = try std.mem.replaceOwned(u8, alloc, key[3..], "-", "_");
        try out.print("pub const {s}: []const u8 = \"\\u{{{x}}}\";\n", .{ name, code });

        // Several icon names can share one enum value.
        const entry = try names.getOrPut(code);
        if (entry.found_existing) {
            try aliases.writer.print("    pub const {s}: Icon = .{s};\n", .{ name, entry.value_ptr.* });
        } else {
            entry.value_ptr.* = name;
            try tags.writer.print("    {s} = 0x{x},\n", .{ name, code });
        }
    }

    try out.writeAll("\npub const Icon = enum(u21) {\n");
    try out.writeAll(tags.written());
    try out.writeByte('\n');
    try out.writeAll(aliases.written());
    try out.writeAll("\n    pub fn codepoint(self: Icon) u21 {\n        return @backingInt(self);\n    }\n};\n");

    const file = b.addWriteFiles().add("icons.zig", source.written());
    return b.addModule("icons", .{ .root_source_file = file });
}
