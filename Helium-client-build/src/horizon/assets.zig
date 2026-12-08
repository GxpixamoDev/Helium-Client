// Load the block textures that horizon-prepare places in the version's assets directory.
// GTK's PNG decoder is loaded on demand on Linux. The source assets stay in the user's installation.
const std = @import("std");
const tiles = @import("../graphics/tiles.zig");
const Bitmap = opaque {};
const Decoder = struct {
    library: std.DynLib,
    open: *const fn ([*:0]const u8, ?*anyopaque) callconv(.c) ?*Bitmap,
    width: *const fn (*Bitmap) callconv(.c) c_int,
    height: *const fn (*Bitmap) callconv(.c) c_int,
    stride: *const fn (*Bitmap) callconv(.c) c_int,
    channels: *const fn (*Bitmap) callconv(.c) c_int,
    pixels: *const fn (*Bitmap) callconv(.c) [*]const u8,
    unref: *const fn (*Bitmap) callconv(.c) void,

    fn init() !Decoder {
        var lib = try std.DynLib.open("libgdk_pixbuf-2.0.so.0");
        errdefer lib.close();
        var self: Decoder = undefined;
        inline for (.{ "open", "width", "height", "stride", "channels", "pixels", "unref" }, .{ "gdk_pixbuf_new_from_file", "gdk_pixbuf_get_width", "gdk_pixbuf_get_height", "gdk_pixbuf_get_rowstride", "gdk_pixbuf_get_n_channels", "gdk_pixbuf_read_pixels", "g_object_unref" }) |field, symbol| {
            @field(self, field) = lib.lookup(@TypeOf(@field(self, field)), symbol) orelse return error.MissingPngDecoder;
        }
        self.library = lib;
        return self;
    }

    fn tile(self: Decoder, path: [:0]const u8, tint: [3]u8) !tiles.Tile {
        const bitmap = self.open(path, null) orelse return error.TextureDecodeFailed;
        defer self.unref(bitmap);
        const width = self.width(bitmap);
        const channels = self.channels(bitmap);
        if (width <= 0 or self.height(bitmap) < width or (channels != 3 and channels != 4)) return error.InvalidBlockTexture;
        const src = self.pixels(bitmap);
        const stride: usize = @intCast(self.stride(bitmap));
        const side: usize = @intCast(width);
        var out: tiles.Tile = undefined;
        for (0..tiles.side) |y| for (0..tiles.side) |x| {
            const i = (y * side / tiles.side) * stride + (x * side / tiles.side) * @as(usize, @intCast(channels));
            for (0..3) |k| out[y * tiles.side + x][k] = @intCast(@as(u16, src[i + k]) * tint[k] / 255);
            out[y * tiles.side + x][3] = if (channels == 4) src[i + 3] else 255;
        };
        return out;
    }
};
pub fn load(a: std.mem.Allocator, assets: []const u8) ![7]tiles.Tile {
    var decoder = try Decoder.init();
    defer decoder.library.close();
    const white = [3]u8{ 255, 255, 255 };
    const tints = [_][3]u8{ .{ 123, 173, 76 }, white, white, white, .{ 91, 147, 64 }, .{ 63, 118, 228 }, white };
    var result: [7]tiles.Tile = undefined;
    for ([_][]const u8{ "grass_block_top", "dirt", "stone", "oak_log", "oak_leaves", "water_still", "sand" }, tints, &result) |name, tint, *tile| {
        const path = try std.fmt.allocPrintSentinel(a, "{s}/minecraft/textures/block/{s}.png", .{ assets, name }, 0);
        defer a.free(path);
        tile.* = try decoder.tile(path, tint);
    }
    return result;
}
