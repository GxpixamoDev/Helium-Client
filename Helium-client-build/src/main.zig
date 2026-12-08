const std = @import("std");
const Engine = @import("helium").Engine;
const api = @import("graphics/device.zig");
const c = api.c;
const terrain = @import("graphics/terrain.zig");
const Camera = @import("graphics/pipeline.zig").Camera;
const Surface = @import("graphics/surface.zig").Surface;

const tiles = @import("graphics/tiles.zig");
const Textures = @import("graphics/textures.zig").Textures;
const Window = @import("platform/window.zig").Window;
const Statistics = @import("graphics/statistics.zig").Statistics;
const Update = @import("graphics/frame_upload.zig").Update;
const renderer_probe = @import("graphics/renderer_probe.zig");
const probe = @import("graphics/texture_probe.zig");

const Session = @import("gameplay/session.zig").Session;
const mesher = @import("world/mesher.zig");
const Worker = @import("world/worker.zig").Worker;
const Geometry = @import("graphics/geometry.zig").Geometry;

pub fn main() !void {
    const a = std.heap.page_allocator;
    const args = try std.process.argsAlloc(a);
    defer std.process.argsFree(a, args);
    var limit: ?u32 = null;
    var headless = false;
    var test_textures = false;
    var test_renderer = false;
    var timing = false;
    var fixture = false;
    var asset_path: ?[]const u8 = null;
    var horizon_world: ?[]const u8 = null;
    var world_path: ?[]const u8 = null;
    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--headless")) {
            headless = true;
        } else if (std.mem.eql(u8, arg, "--test-textures")) {
            test_textures = true;
        } else if (std.mem.eql(u8, arg, "--stats")) {
            timing = true;
        } else if (std.mem.eql(u8, arg, "--test-renderer")) {
            test_renderer = true;
            test_textures = true;
            timing = true;
        } else if (std.mem.eql(u8, arg, "--fixture")) {
            fixture = true;
        } else if (std.mem.startsWith(u8, arg, "--assets=")) {
            asset_path = arg["--assets=".len..];
        } else if (std.mem.startsWith(u8, arg, "--horizon-world=")) {
            horizon_world = arg["--horizon-world=".len..];
        } else if (std.mem.startsWith(u8, arg, "--world-dir=")) {
            world_path = arg[12..];
            if (world_path.?.len == 0) return error.EmptyWorldPath;
        } else if (std.mem.startsWith(u8, arg, "--frames=")) {
            limit = try std.fmt.parseUnsigned(u32, arg[9..], 10);
        } else return error.UnknownArgument;
    }
    if (test_textures and (headless or limit != null)) return error.ConflictingProbeOptions;
    var engine = Engine{};
    try engine.start();
    defer engine.stop() catch unreachable;
    var timer = try std.time.Timer.start();
    if (headless) {
        _ = try engine.advance(timer.read());
        std.log.info("headless lifecycle passed", .{});
        return;
    }
    const window = try Window.init();
    defer window.deinit();
    const dev = try api.Device.init(a, window.handle);
    defer dev.deinit();
    var inferred_assets: ?[]u8 = null;
    defer if (inferred_assets) |path| a.free(path);
    var session: ?*Session = null;
    if (!fixture and !test_textures) {
        const game = try a.create(Session);
        errdefer a.destroy(game);
        if (world_path) |path| {
            if (horizon_world != null) return error.ConflictingWorldPaths;
            game.* = try Session.open(path);
        } else {
            const folder = if (horizon_world == null) try @import("platform/world_folder.zig").choose(window.handle) else null;
            defer if (folder) |owned| std.heap.page_allocator.free(owned);
            const path = horizon_world orelse folder orelse {
                a.destroy(game);
                return;
            };
            if (asset_path == null) {
                const sibling = try std.fs.path.resolve(a, &.{ path, "../..", ".local/horizon-client/26.3/assets" });
                inferred_assets = sibling;
                if (std.fs.cwd().access(sibling, .{})) asset_path = sibling else |_| {}
            }
            const view = try @import("horizon/chunk.zig").load(a, path);
            game.* = .{ .world = view.world, .save = null, .player = @import("gameplay/player.zig").Player.spawn(&view.world) };
            std.log.info("Horizon save {s}: {d} chunks, absolute Y {d}..{d} (read-only)", .{ path, view.chunks, view.base_y, view.base_y + 31 });
        }
        session = game;
    }
    defer if (session) |game| {
        if (game.save) |*save| save.close();
        a.destroy(game);
    };
    const terrain_tiles = if (asset_path) |path| try @import("horizon/assets.zig").load(a, path) else tiles.terrainTiles();
    if (asset_path) |path| std.log.info("Loaded seven prepared Horizon textures from {s}", .{path});
    const diagnostic = if (test_textures) try probe.pixels(a) else null;
    defer if (diagnostic) |data| a.free(data);
    const sprites: []const tiles.Tile = diagnostic orelse &terrain_tiles;
    const atlas = try Textures.init(dev, sprites);
    defer atlas.deinit(dev);
    var mesh = if (test_textures) try probe.mesh(a) else if (session) |game| try mesher.build(a, &game.world) else try terrain.fixture(a);
    defer mesh.deinit(a);
    try mesh.validateSprites(sprites.len);
    var geometry = try Geometry.upload(dev, &mesh);
    defer geometry.deinit(dev);
    var worker = Worker{ .allocator = a };
    defer worker.deinit();
    var rendered_revision: u64 = 0;
    std.log.info("{s}: {d} terrain vertices, {d} indices", .{ c.SDL_GetCurrentVideoDriver(), mesh.vertices.items.len, geometry.count });
    var stats = try Statistics.init(dev, timing);
    defer stats.deinit(dev);
    var surface: ?Surface = null;
    defer if (surface) |s| s.deinit(a, dev);
    var camera = Camera{};
    var frames: u64 = 0;
    var window_pixels: [2]c_int = .{ 0, 0 };
    var material_frame: u1 = 0;
    var swapchains: u32 = 0;
    const animation = tiles.highlightFrame(terrain_tiles[2]);
    const probe_sprite = tiles.capacity - 1;
    const original = if (diagnostic) |data| data[probe_sprite] else terrain_tiles[2];
    var wall_timer = try std.time.Timer.start();
    _ = timer.lap();
    while (limit == null or frames < limit.?) {
        if (try window.events(session)) {
            if (test_textures) return error.ProbeInterrupted;
            break;
        }
        if (test_renderer and wall_timer.read() > 30 * std.time.ns_per_s) return error.RendererProbeTimeout;
        const size = try window.drawableSize() orelse {
            c.SDL_Delay(30);
            continue;
        };
        const w, const h = size;
        if (surface) |s| {
            if (window_pixels[0] != w or window_pixels[1] != h) {
                s.deinit(a, dev);
                surface = null;
            }
        }
        if (surface == null) {
            surface = Surface.init(a, dev, @intCast(w), @intCast(h), &atlas, test_textures) catch |err| switch (err) {
                error.SurfaceMinimized => {
                    c.SDL_Delay(30);
                    continue;
                },
                else => return err,
            };
            swapchains += 1;
        }
        window_pixels = .{ w, h };
        const elapsed = timer.lap();
        const steps = try engine.advance(elapsed);
        const dt: f32 = @as(f32, @floatFromInt(@min(elapsed, 100 * std.time.ns_per_ms))) / std.time.ns_per_s;
        if (session) |game| {
            const input = window.movement();
            for (0..@min(steps, 8)) |_| game.player.tick(&game.world, input);
            camera.first_person = 1;
            camera.eye = game.player.eye();
            camera.yaw = game.player.yaw;
            camera.pitch = game.player.pitch;
            camera.selected = if (game.save == null) 0 else @intFromEnum(game.player.selected);
            if (try worker.take()) |rebuilt| {
                var ready = rebuilt;
                defer ready.deinit(a);
                if (worker.revision == game.revision) {
                    try api.check(c.vkWaitForFences(dev.handle, 1, &surface.?.fence, 1, std.math.maxInt(u64)));
                    const replacement = try Geometry.upload(dev, &ready);
                    geometry.deinit(dev);
                    geometry = replacement;
                    rendered_revision = worker.revision;
                }
            }
            if (worker.thread == null and rendered_revision != game.revision) try worker.start(&game.world, game.revision);
            var title: [220]u8 = undefined;
            const text = if (game.save == null) try std.fmt.bufPrintZ(&title, "Helium | Horizon save (read-only) | Click to look, WASD to move", .{}) else try std.fmt.bufPrintZ(&title, "Helium | {s} | {d:.1} {d:.1} {d:.1} | {s}", .{
                @tagName(game.player.selected),                                                                                                               game.player.position[0], game.player.position[1], game.player.position[2],
                if (c.SDL_GetWindowRelativeMouseMode(window.handle)) "1-5 select  |  Esc releases mouse" else "Click to play  |  WASD moves  |  Space jumps",
            });
            if (frames % 10 == 0) try api.sdl(c.SDL_SetWindowTitle(window.handle, text));
        } else window.moveCamera(&camera, dt);
        camera.aspect = @as(f32, @floatFromInt(surface.?.extent.width)) / @as(f32, @floatFromInt(surface.?.extent.height));
        if (test_textures) camera = .{ .yaw = 0, .aspect = 1, .scale = 1 };
        const desired: u1 = if (test_renderer) @intCast(frames % 2) else if (test_textures) 0 else @intCast((engine.ticks / 10) % 2);
        const sprite: u16 = if (test_renderer) probe_sprite else 2;
        const update: ?Update = if (desired != material_frame) .{
            .sprite = sprite,
            .pixels = if (desired == 1) &animation else &original,
        } else null;
        const previous_draws = stats.draws;
        const outcome = try surface.?.draw(dev, geometry.vertices, geometry.indices, geometry.count, camera, update, &stats, timing);
        if (stats.draws != previous_draws) if (update) |item| {
            material_frame = desired;
            if (diagnostic) |data| data[item.sprite] = item.pixels.*;
        };
        switch (outcome) {
            .presented => {
                frames += 1;
                if (diagnostic) |data| {
                    try renderer_probe.verifyFrame(dev, surface.?, data);
                    if (!test_renderer or frames == 5) break;
                    switch (frames) {
                        2 => try renderer_probe.resize(window, 784, 544),
                        3 => try renderer_probe.resize(window, 960, 640),
                        4 => try renderer_probe.minimizeRestore(window),
                        else => {},
                    }
                }
            },
            .retry => {},
            .recreate => {
                surface.?.deinit(a, dev);
                surface = null;
            },
        }
    }
    try stats.collect(dev);
    if (timing) stats.report(dev, frames, wall_timer.read());
    if (test_renderer) {
        if (swapchains < 3 or stats.upload_bytes < 4 * @sizeOf(tiles.Tile)) return error.RendererProbeIncomplete;
        std.log.info("renderer probe passed: {d} swapchains, staged updates and both depth orders verified", .{swapchains});
    }
    std.log.info("presented {d} frames", .{frames});
}
