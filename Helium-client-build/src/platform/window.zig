const std = @import("std");
const Session = @import("../gameplay/session.zig").Session;
const PlayerInput = @import("../gameplay/player.zig").Input;
const api = @import("../graphics/device.zig");
const c = api.c;
const Camera = @import("../graphics/pipeline.zig").Camera;

pub const Window = struct {
    handle: *c.SDL_Window,

    pub fn init() !Window {
        c.SDL_SetMainReady();
        try api.sdl(c.SDL_Init(c.SDL_INIT_VIDEO));
        errdefer c.SDL_Quit();
        const handle = c.SDL_CreateWindow("Helium Engine", 960, 640, c.SDL_WINDOW_VULKAN | c.SDL_WINDOW_RESIZABLE | c.SDL_WINDOW_HIGH_PIXEL_DENSITY);
        try api.sdl(handle != null);
        return .{ .handle = handle.? };
    }

    pub fn deinit(self: Window) void {
        c.SDL_DestroyWindow(self.handle);
        c.SDL_Quit();
    }

    pub fn events(self: Window, session: ?*Session) !bool {
        var event: c.SDL_Event = undefined;
        while (c.SDL_PollEvent(&event)) {
            if (event.type == c.SDL_EVENT_QUIT or event.type == c.SDL_EVENT_WINDOW_CLOSE_REQUESTED) return true;
            if (session) |game| {
                const captured = c.SDL_GetWindowRelativeMouseMode(self.handle);
                switch (event.type) {
                    c.SDL_EVENT_WINDOW_FOCUS_LOST => try api.sdl(c.SDL_SetWindowRelativeMouseMode(self.handle, false)),
                    c.SDL_EVENT_MOUSE_MOTION => if (captured) {
                        game.player.yaw = @mod(game.player.yaw + event.motion.xrel * 0.0025, 2 * std.math.pi);
                        game.player.pitch = std.math.clamp(game.player.pitch - event.motion.yrel * 0.0025, -1.55, 1.55);
                    },
                    c.SDL_EVENT_MOUSE_BUTTON_DOWN => {
                        if (!captured) {
                            try api.sdl(c.SDL_SetWindowRelativeMouseMode(self.handle, true));
                        } else if (event.button.button == c.SDL_BUTTON_LEFT or event.button.button == c.SDL_BUTTON_RIGHT) {
                            _ = try game.edit(event.button.button == c.SDL_BUTTON_RIGHT);
                        }
                    },
                    c.SDL_EVENT_KEY_DOWN => {
                        if (event.key.repeat) continue;
                        if (event.key.key == c.SDLK_ESCAPE) {
                            if (!captured) return true;
                            try api.sdl(c.SDL_SetWindowRelativeMouseMode(self.handle, false));
                        }
                        if (event.key.key >= c.SDLK_1 and event.key.key <= c.SDLK_5)
                            game.player.selected = @enumFromInt(event.key.key - c.SDLK_1 + 1);
                    },
                    else => {},
                }
            } else if (event.type == c.SDL_EVENT_KEY_DOWN and event.key.key == c.SDLK_ESCAPE) return true;
        }
        return false;
    }

    pub fn movement(self: Window) PlayerInput {
        if (!c.SDL_GetWindowRelativeMouseMode(self.handle)) return .{};
        const keys = c.SDL_GetKeyboardState(null);
        return .{
            .forward = @as(f32, @floatFromInt(@intFromBool(keys[c.SDL_SCANCODE_W]))) - @as(f32, @floatFromInt(@intFromBool(keys[c.SDL_SCANCODE_S]))),
            .strafe = @as(f32, @floatFromInt(@intFromBool(keys[c.SDL_SCANCODE_D]))) - @as(f32, @floatFromInt(@intFromBool(keys[c.SDL_SCANCODE_A]))),
            .jump = keys[c.SDL_SCANCODE_SPACE],
            .sprint = keys[c.SDL_SCANCODE_LSHIFT],
        };
    }
    pub fn drawableSize(self: Window) !?[2]c_int {
        var size: [2]c_int = undefined;
        try api.sdl(c.SDL_GetWindowSizeInPixels(self.handle, &size[0], &size[1]));
        if (size[0] <= 0 or size[1] <= 0 or c.SDL_GetWindowFlags(self.handle) & c.SDL_WINDOW_MINIMIZED != 0) return null;
        return size;
    }

    pub fn moveCamera(_: Window, camera: *Camera, dt: f32) void {
        const keys = c.SDL_GetKeyboardState(null);
        if (keys[c.SDL_SCANCODE_LEFT]) camera.yaw -= dt;
        if (keys[c.SDL_SCANCODE_RIGHT]) camera.yaw += dt;
        if (keys[c.SDL_SCANCODE_UP]) camera.scale = @min(0.17, camera.scale + 0.06 * dt);
        if (keys[c.SDL_SCANCODE_DOWN]) camera.scale = @max(0.04, camera.scale - 0.06 * dt);
    }
};
