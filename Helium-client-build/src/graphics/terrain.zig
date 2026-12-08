const std = @import("std");

const tiles = @import("tiles.zig");

pub fn packLayer(id: u16, tiled: bool, opaque_flag: bool) !u16 {
    if (id >= tiles.capacity) return error.InvalidSpriteId;
    const uv_flag: u16 = if (tiled) 0x4000 else 0;
    const opacity_flag: u16 = if (opaque_flag) 0x8000 else 0;
    return id | uv_flag | opacity_flag;
}

pub const Vertex = extern struct {
    position: [3]f32,
    uv: [2]u16,
    layer: u16,
    light: [2]u8,
    color: [4]u8,
};

comptime {
    if (@sizeOf(Vertex) != 24 or @offsetOf(Vertex, "uv") != 12 or
        @offsetOf(Vertex, "layer") != 16 or @offsetOf(Vertex, "light") != 18 or
        @offsetOf(Vertex, "color") != 20) @compileError("incompatible terrain vertex ABI");
}

pub const Mesh = struct {
    vertices: std.ArrayList(Vertex) = .empty,
    indices: std.ArrayList(u32) = .empty,

    pub fn validateSprites(self: Mesh, loaded: usize) !void {
        for (self.vertices.items) |v| {
            if ((v.layer & 0x3fff) >= loaded) return error.MissingTerrainSprite;
        }
    }

    pub fn deinit(self: *Mesh, a: std.mem.Allocator) void {
        self.vertices.deinit(a);
        self.indices.deinit(a);
    }

    fn quad(self: *Mesh, a: std.mem.Allocator, points: [4][3]f32, layer: u16, shade: u8) !void {
        const base: u32 = @intCast(self.vertices.items.len);
        const uv = [4][2]u16{ .{ 0, 32768 }, .{ 32768, 32768 }, .{ 32768, 0 }, .{ 0, 0 } };
        const packed_layer = try packLayer(layer, false, true);
        for (points, uv) |p, t| try self.vertices.append(a, .{
            .position = p,
            .uv = t,
            .layer = packed_layer,
            .light = .{ 240, 0 },
            .color = .{ shade, shade, shade, 255 },
        });
        for ([_]u32{ 0, 1, 2, 0, 2, 3 }) |i| try self.indices.append(a, base + i);
    }
};

fn height(x: i32, z: i32) i32 {
    if (x < 0 or z < 0 or x >= 16 or z >= 16) return 0;
    const dx = x - 7;
    const dz = z - 8;
    return 1 + @max(0, @divTrunc(70 - dx * dx - dz * dz, 12));
}

/// A single original section fixture. Emit top faces and exposed sides only.
pub fn fixture(a: std.mem.Allocator) !Mesh {
    var mesh = Mesh{};
    errdefer mesh.deinit(a);
    for (0..16) |iz| for (0..16) |ix| {
        const x: i32 = @intCast(ix);
        const z: i32 = @intCast(iz);
        const column_height = height(x, z);
        const west: f32 = @floatFromInt(x);
        const north: f32 = @floatFromInt(z);
        const east = west + 1;
        const south = north + 1;
        const top: f32 = @floatFromInt(column_height);
        try mesh.quad(a, .{ .{ west, top, south }, .{ east, top, south }, .{ east, top, north }, .{ west, top, north } }, if (column_height >= 6) 2 else 0, 255);
        for ([_][2]i32{ .{ -1, 0 }, .{ 1, 0 }, .{ 0, -1 }, .{ 0, 1 } }, 0..) |offset, face| {
            var level = height(x + offset[0], z + offset[1]);
            while (level < column_height) : (level += 1) {
                const bottom_y: f32 = @floatFromInt(level);
                const top_y = bottom_y + 1;
                const points: [4][3]f32 = switch (face) {
                    0 => .{ .{ west, bottom_y, north }, .{ west, bottom_y, south }, .{ west, top_y, south }, .{ west, top_y, north } },
                    1 => .{ .{ east, bottom_y, south }, .{ east, bottom_y, north }, .{ east, top_y, north }, .{ east, top_y, south } },
                    2 => .{ .{ east, bottom_y, north }, .{ west, bottom_y, north }, .{ west, top_y, north }, .{ east, top_y, north } },
                    else => .{ .{ west, bottom_y, south }, .{ east, bottom_y, south }, .{ east, top_y, south }, .{ west, top_y, south } },
                };
                try mesh.quad(a, points, 1, if (face < 2) 185 else 218);
            }
        }
    };
    return mesh;
}

test "fixture quads use reference indices, nondegenerate faces and section-local positions" {
    var mesh = try fixture(std.testing.allocator);
    defer mesh.deinit(std.testing.allocator);
    try std.testing.expect(mesh.vertices.items.len > 256 * 4);
    try std.testing.expectEqual(mesh.vertices.items.len / 4 * 6, mesh.indices.items.len);
    for (mesh.indices.items, 0..) |idx, i| {
        const pattern = [_]u32{ 0, 1, 2, 0, 2, 3 };
        try std.testing.expectEqual(i / 6 * 4 + pattern[i % 6], idx);
        for (mesh.vertices.items[idx].position) |v| try std.testing.expect(v >= 0 and v <= 16);
    }
    for (0..mesh.vertices.items.len / 4) |i| {
        const q = mesh.vertices.items[i * 4 ..][0..4];
        var area: f32 = 0;
        for (0..3) |j| {
            const k = (j + 1) % 3;
            area += @abs((q[1].position[j] - q[0].position[j]) * (q[2].position[k] - q[0].position[k]) -
                (q[1].position[k] - q[0].position[k]) * (q[2].position[j] - q[0].position[j]));
        }
        try std.testing.expectEqual(@as(f32, 1), area);
    }
}

test "sprite IDs exclude flag bits and must be resident before drawing" {
    try std.testing.expectEqual(@as(u16, 0xffff), try packLayer(16383, true, true));
    try std.testing.expectError(error.InvalidSpriteId, packLayer(16384, false, false));
    var mesh = try fixture(std.testing.allocator);
    defer mesh.deinit(std.testing.allocator);
    try mesh.validateSprites(3);
    try std.testing.expectError(error.MissingTerrainSprite, mesh.validateSprites(2));
}
