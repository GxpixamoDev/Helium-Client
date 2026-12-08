const std = @import("std");
const c = @import("../graphics/device.zig").c;
const Selection = struct {
    done: std.atomic.Value(bool) = .init(false),
    path: ?[]u8 = null,
    failed: bool = false,
};

fn selected(context: ?*anyopaque, files: [*c]const [*c]const u8, _: c_int) callconv(.c) void {
    const result: *Selection = @ptrCast(@alignCast(context.?));
    defer result.done.store(true, .release);
    if (files == null) {
        result.failed = true;
    } else if (files[0] != null) {
        result.path = std.heap.page_allocator.dupe(u8, std.mem.span(files[0])) catch {
            result.failed = true;
            return;
        };
    }
}

pub fn choose(window: *c.SDL_Window) !?[]u8 {
    var result = Selection{};
    c.SDL_ShowOpenFolderDialog(selected, &result, window, null, false);
    while (!result.done.load(.acquire)) {
        c.SDL_PumpEvents();
        c.SDL_Delay(16);
    }
    if (result.failed) return error.WorldFolderDialogFailed;
    return result.path;
}
