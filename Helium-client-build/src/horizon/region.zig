// SPDX-License-Identifier: LGPL-3.0-or-later
// Read path from horizon-world/src/region.rs. Returned NBT belongs to the caller.
const std = @import("std");
const flate = std.compress.flate;
const limit = 16 * 1024 * 1024;

pub fn readChunk(a: std.mem.Allocator, dir: std.fs.Dir, x: i32, z: i32) !?[]u8 {
    var name: [96]u8 = undefined;
    const chunk = @import("position.zig").ChunkPos{ .x = x, .z = z };
    const region = chunk.region();
    const path = try std.fmt.bufPrint(&name, "r.{d}.{d}.mca", .{ region.x, region.z });
    const f = dir.openFile(path, .{}) catch |e| switch (e) {
        error.FileNotFound => return null,
        else => return e,
    };
    defer f.close();
    const slot: u64 = chunk.regionSlot();
    var loc: [4]u8 = undefined;
    if (try f.preadAll(&loc, slot * 4) != 4) return error.InvalidRegion;
    const sectors = std.mem.readInt(u24, loc[0..3], .big);
    if (sectors == 0 and loc[3] == 0) return null;
    if (sectors < 2 or loc[3] == 0) return error.InvalidRegion;
    const start = @as(u64, sectors) * 4096;
    var header: [5]u8 = undefined;
    if (try f.preadAll(&header, start) != 5) return error.InvalidRegion;
    const n = std.mem.readInt(u32, header[0..4], .big);
    if (n < 1 or n > @as(u32, loc[3]) * 4096 - 4) return error.InvalidRegion;
    const compressed = if (header[4] & 128 != 0) blk: {
        if (n != 1) return error.InvalidRegion;
        const side = try std.fmt.bufPrint(&name, "c.{d}.{d}.mcc", .{ x, z });
        break :blk try dir.readFileAlloc(a, side, limit);
    } else blk: {
        const data = try a.alloc(u8, n - 1);
        errdefer a.free(data);
        if (try f.preadAll(data, start + 5) != data.len) return error.InvalidRegion;
        break :blk data;
    };
    defer a.free(compressed);
    const format: flate.Container = switch (header[4] & 127) {
        1 => .gzip,
        2 => .zlib,
        3 => return try a.dupe(u8, compressed),
        else => return error.UnsupportedChunkCompression,
    };
    var source = std.Io.Reader.fixed(compressed);
    var window: [flate.max_window_len]u8 = undefined;
    var decode = flate.Decompress.init(&source, format, &window);
    return try decode.reader.allocRemaining(a, .limited(limit));
}
