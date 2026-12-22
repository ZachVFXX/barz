const std = @import("std");

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{ .default_target = .{ .abi = .musl } });
    const optimize = b.standardOptimizeOption(.{});

    const pipewire = b.dependency("pipewire", .{
        .optimize = optimize,
        .target = target,
    });

    const exe = b.addExecutable(.{
        .name = "barz",
        .linkage = .static,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .strip = true,
            .imports = &.{
                .{ .name = "pipewire", .module = pipewire.module("pipewire") },
                .{ .name = "icon", .module = try iconModule(b) },
            },
        }),
    });

    b.installArtifact(exe);

    const run_step = b.step("run", "Run the bar in your terminal");
    const run_cmd = b.addRunArtifact(exe);

    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
}

fn iconModule(b: *std.Build) !*std.Build.Module {
    const dep = b.dependency("glyphs", .{});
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

        // Several icon names can share one enum value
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

    const file = b.addWriteFiles().add("icon.zig", source.written());
    return b.createModule(.{ .root_source_file = file });
}
