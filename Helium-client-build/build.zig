const std = @import("std");
const builtin = @import("builtin");

comptime {
    if (builtin.zig_version.order(.{ .major = 0, .minor = 15, .patch = 2 }) != .eq)
        @compileError("Helium Engine requires Zig 0.15.2");
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const core = b.addModule("helium", .{
        .root_source_file = b.path("src/core/engine.zig"),
        .target = target,
        .optimize = optimize,
    });
    const client = b.addExecutable(.{
        .name = "helium-client",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "helium", .module = core }},
        }),
    });
    const mod = client.root_module;
    const has_local_sdk = if (b.build_root.handle.access(".graphics-sdk/include", .{})) |_| true else |_| false;
    mod.link_libc = true;
    const sdk = b.option([]const u8, "graphics-sdk", "SDL3 and Vulkan SDK prefix");
    if (sdk) |prefix| {
        mod.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ prefix, "include" }) });
        mod.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ prefix, "lib" }) });
        if (target.result.os.tag == .windows) {
            const dll = b.addInstallBinFile(.{ .cwd_relative = b.pathJoin(&.{ prefix, "bin", "SDL3.dll" }) }, "SDL3.dll");
            b.getInstallStep().dependOn(&dll.step);
        }
    } else if (target.result.os.tag == .linux and target.result.cpu.arch == .x86_64 and has_local_sdk) {
        mod.addSystemIncludePath(b.path(".graphics-sdk/include"));
        mod.addLibraryPath(b.path(".graphics-sdk/lib/x86_64-linux-gnu"));
        client.each_lib_rpath = false;
        mod.addRPathSpecial("$ORIGIN/../lib");
        b.installLibFile(".graphics-sdk/lib/x86_64-linux-gnu/libSDL3.so.0", "libSDL3.so.0");
        b.installFile(".graphics-sdk/share/doc/libsdl3-0/copyright", "licenses/SDL3-Debian.txt");
    }
    mod.linkSystemLibrary("SDL3", .{});
    mod.linkSystemLibrary(if (target.result.os.tag == .windows) "vulkan-1" else "vulkan", .{});
    b.installArtifact(client);
    b.installFile("docs/licenses/Horizon-work-MIT.txt", "licenses/Horizon-work-MIT.txt");
    b.installFile("docs/licenses/Horizon-main-LGPL-3.0.txt", "licenses/Horizon-main-LGPL-3.0.txt");
    b.installFile("docs/licenses/Horizon-main-GPL-3.0.txt", "licenses/Horizon-main-GPL-3.0.txt");
    b.installFile("docs/licenses/SDL3.txt", "licenses/SDL3.txt");
    const run = b.addSystemCommand(&.{b.getInstallPath(.bin, client.out_filename)});
    run.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        run.addArgs(args);
    } else {
        const example = "../horizon-work/saves/New World";
        if (b.build_root.handle.access(example ++ "/level.dat", .{})) {
            run.addArg(b.fmt("--horizon-world={s}", .{b.pathFromRoot(example)}));
        } else |_| {}
    }
    b.step("run", "Run the terrain client").dependOn(&run.step);
    const tests = b.addTest(.{ .root_module = core });
    const test_step = b.step("test", "Run engine and terrain tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    const terrain_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("src/world_tests.zig"),
        .target = target,
        .optimize = optimize,
    }) });
    test_step.dependOn(&b.addRunArtifact(terrain_tests).step);
}
