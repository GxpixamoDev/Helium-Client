const std = @import("std");
const api = @import("device.zig");
const c = api.c;
const Window = @import("../platform/window.zig").Window;
const Surface = @import("surface.zig").Surface;
const textures = @import("texture_probe.zig");
const tiles = @import("tiles.zig");

pub fn verifyFrame(dev: api.Device, frame: Surface, data: []const tiles.Tile) !void {
    try api.check(c.vkWaitForFences(dev.handle, 1, &frame.fence, 1, std.math.maxInt(u64)));
    const size = @as(usize, frame.extent.width) * frame.extent.height * 4;
    var mapped: ?*anyopaque = null;
    try api.check(c.vkMapMemory(dev.handle, frame.capture.?.memory, 0, size, 0, &mapped));
    defer c.vkUnmapMemory(dev.handle, frame.capture.?.memory);
    try textures.verify(@as([*]const u8, @ptrCast(mapped.?))[0..size], frame.extent.width, frame.extent.height, frame.bgra, data);
}

pub fn resize(window: Window, width: c_int, height: c_int) !void {
    try api.sdl(c.SDL_SetWindowSize(window.handle, width, height));
    try api.sdl(c.SDL_SyncWindow(window.handle));
    var w: c_int = 0;
    var h: c_int = 0;
    try api.sdl(c.SDL_GetWindowSize(window.handle, &w, &h));
    if (w != width or h != height) return error.ResizeNotApplied;
}

// Wayland's xdg_toplevel has a minimize request but no minimized-state notification.
pub fn minimizeRestore(window: Window) !void {
    if (std.mem.eql(u8, std.mem.span(c.SDL_GetCurrentVideoDriver()), "wayland")) {
        std.log.info("Wayland compositor does not expose minimized state; resize/restore extent tested", .{});
        return;
    }
    try api.sdl(c.SDL_MinimizeWindow(window.handle));
    try api.sdl(c.SDL_SyncWindow(window.handle));
    var timer = try std.time.Timer.start();
    while (try window.drawableSize() != null) {
        if (timer.read() > 3 * std.time.ns_per_s) return error.MinimizeNotObserved;
        c.SDL_PumpEvents();
        c.SDL_Delay(10);
    }
    try api.sdl(c.SDL_RestoreWindow(window.handle));
    try api.sdl(c.SDL_SyncWindow(window.handle));
    timer.reset();
    while (try window.drawableSize() == null) {
        if (timer.read() > 3 * std.time.ns_per_s) return error.RestoreNotObserved;
        c.SDL_PumpEvents();
        c.SDL_Delay(10);
    }
    std.log.info("minimized window suspended drawing and became drawable on restore", .{});
}
