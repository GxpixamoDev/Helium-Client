// GPU regression fixture. The ordinary client uses the same pipeline and descriptor bindings.
const std = @import("std");
const terrain = @import("terrain.zig");
const tiles = @import("tiles.zig");

const Mode = enum { ordinary, cropped, tiled, mirrored, rotated, reversed };
const Case = struct { layer: u16, mode: Mode = .ordinary, opaque_flag: bool = true };
const cases = [_]Case{
    .{ .layer = 0 },                    .{ .layer = 1, .mode = .cropped },        .{ .layer = 2, .mode = .tiled },
    .{ .layer = 1, .mode = .mirrored }, .{ .layer = 2, .mode = .rotated },        .{ .layer = 0, .mode = .reversed },
    .{ .layer = 2047 },                 .{ .layer = 2048, .opaque_flag = false }, .{ .layer = 4095 },
    .{ .layer = 4096 },                 .{ .layer = 6143 },                       .{ .layer = 6144 },
    .{ .layer = 8191 },                 .{ .layer = 8192 },                       .{ .layer = 10239 },
    .{ .layer = 10240 },                .{ .layer = 12287 },                      .{ .layer = 12288 },
    .{ .layer = 14335 },                .{ .layer = 14336 },                      .{ .layer = 16382 },
    .{ .layer = 16383 },                .{ .layer = 16383, .mode = .tiled },      .{ .layer = 16383, .mode = .reversed },
};

pub fn pixels(a: std.mem.Allocator) ![]tiles.Tile {
    const data = try a.alloc(tiles.Tile, tiles.capacity);
    for (data, 0..) |*tile, layer| for (tile, 0..) |*texel, index| {
        const x: u8 = @intCast(index % tiles.side);
        const y: u8 = @intCast(index / tiles.side);
        // Each coordinate and sprite ID has a distinguishable RGB signature.
        texel.* = .{
            @as(u8, @intCast((layer & 31) * 8)) ^ (x * 23),
            @as(u8, @intCast(((layer >> 5) & 31) * 8)) ^ (y * 29),
            @as(u8, @intCast((layer >> 10) * 16)) ^ (x * 7 + y * 11),
            255,
        };
    };
    return data;
}

const columns = 6;
const rows = 4;
const margin = 0.08;

pub fn mesh(a: std.mem.Allocator) !terrain.Mesh {
    var result = terrain.Mesh{};
    errdefer result.deinit(a);
    const ordinary = [4][2]u16{ .{ 0, 32768 }, .{ 32768, 32768 }, .{ 32768, 0 }, .{ 0, 0 } };
    for (cases, 0..) |case, index| {
        const col: f32 = @floatFromInt(index % columns);
        const row: f32 = @floatFromInt(index / columns);
        const is_tiled = case.mode == .tiled or case.mode == .mirrored or case.mode == .rotated;
        const uv: [4][2]u16 = switch (case.mode) {
            .ordinary, .reversed => ordinary,
            .cropped => .{ .{ 8192, 24576 }, .{ 24576, 24576 }, .{ 24576, 8192 }, .{ 8192, 8192 } },
            .tiled => .{ .{ 0, 96 }, .{ 64, 96 }, .{ 64, 0 }, .{ 0, 0 } },
            .mirrored => .{ .{ 64, 32 }, .{ 0, 32 }, .{ 0, 0 }, .{ 64, 0 } },
            .rotated => .{ .{ 64, 32 }, .{ 64, 0 }, .{ 0, 0 }, .{ 0, 32 } },
        };
        const corners = [4][2]f32{ .{ 0, 1 }, .{ 1, 1 }, .{ 1, 0 }, .{ 0, 0 } };
        const base: u32 = @intCast(result.vertices.items.len);
        for (corners, uv) |corner, texcoord| {
            const screen_x = (col + margin + corner[0] * (1 - 2 * margin)) / columns;
            const screen_y = (row + margin + corner[1] * (1 - 2 * margin)) / rows;
            // Inverse of the production orthographic camera at yaw=0, scale=aspect=1.
            try result.vertices.append(a, .{
                .position = .{ 8 + (2 * screen_x - 1), 2.8 + (1 - 2 * screen_y) / 0.84, 8 },
                .uv = texcoord,
                .layer = try terrain.packLayer(case.layer, is_tiled, case.opaque_flag),
                .light = .{ 240, 0 },
                .color = .{ 255, 255, 255, 255 },
            });
        }
        const order: [6]u32 = if (case.mode == .reversed) .{ 0, 2, 1, 0, 3, 2 } else .{ 0, 1, 2, 0, 2, 3 };
        // A second surface has the same projected corners and a smaller depth.
        // Swap submission order between two cells to catch both missing writes and wrong comparisons.
        if (index < 2) {
            const far_base: u32 = @intCast(result.vertices.items.len);
            for (0..4) |i| {
                var far = result.vertices.items[base + i];
                far.position[2] -= 2;
                far.position[1] -= 2 * 0.54 / 0.84;
                far.layer = try terrain.packLayer(12, false, true);
                try result.vertices.append(a, far);
            }
            const starts = if (index == 0) [2]u32{ far_base, base } else [2]u32{ base, far_base };
            for (starts) |start| for (order) |v| try result.indices.append(a, start + v);
        } else for (order) |v| try result.indices.append(a, base + v);
    }
    return result;
}

pub fn verify(bytes: []const u8, width: u32, height: u32, bgra: bool, source: []const tiles.Tile) !void {
    if (width < columns * 24 or height < rows * 24) return error.ProbeWindowTooSmall;
    const w: f64 = @floatFromInt(width);
    const h: f64 = @floatFromInt(height);
    for (cases, 0..) |case, index| {
        const col: f64 = @floatFromInt(index % columns);
        const row: f64 = @floatFromInt(index / columns);
        for (0..8) |iy| for (0..8) |ix| {
            const x: usize = @intFromFloat((col + margin + (1 - 2 * margin) * (@as(f64, @floatFromInt(ix)) + 0.31) / 8) * w / columns);
            const y: usize = @intFromFloat((row + margin + (1 - 2 * margin) * (@as(f64, @floatFromInt(iy)) + 0.31) / 8) * h / rows);
            // Evaluate the oracle at the actual pixel center, independent of the packed vertex UVs.
            const s = ((@as(f64, @floatFromInt(x)) + 0.5) * columns / w - col - margin) / (1 - 2 * margin);
            const t = ((@as(f64, @floatFromInt(y)) + 0.5) * rows / h - row - margin) / (1 - 2 * margin);
            const uv: [2]f64 = switch (case.mode) {
                .ordinary, .reversed => .{ s, t },
                .cropped => .{ 0.25 + s * 0.5, 0.25 + t * 0.5 },
                .tiled => .{ 2 * s, 3 * t },
                .mirrored => .{ 2 * (1 - s), t },
                .rotated => .{ 2 * t, 1 - s },
            };
            const tx: usize = @intFromFloat(@floor(uv[0] * tiles.side));
            const ty: usize = @intFromFloat(@floor(uv[1] * tiles.side));
            const expected: [4]u8 = if (case.mode == .reversed) .{ 24, 38, 52, 255 } else source[case.layer][(ty % tiles.side) * tiles.side + tx % tiles.side];
            const offset = (y * width + x) * 4;
            var got = bytes[offset..][0..4].*;
            if (bgra) std.mem.swap(u8, &got[0], &got[2]);
            if (!std.mem.eql(u8, &got, &expected)) {
                std.log.err("case {d} ({s}, sprite {d}), pixel ({d},{d}): expected {any}, got {any}", .{ index, @tagName(case.mode), case.layer, x, y, expected, got });
                return error.TextureProbeMismatch;
            }
        };
    }
    std.log.info("texture probe passed: {d} cases, {d} exact RGBA comparisons", .{ cases.len, cases.len * 64 });
}
