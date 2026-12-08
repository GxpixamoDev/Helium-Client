const std = @import("std");
const data = @import("world.zig");
const terrain = @import("../graphics/terrain.zig");
const World = data.World;
const Pos = data.Pos;

// Face-local U and V axes have an outward cross product. Positive faces lie on the next plane.
const Face = struct { axis: usize, sign: i32, u: usize, v: usize, shade: u8 };
const faces = [_]Face{
    .{ .axis = 0, .sign = -1, .u = 2, .v = 1, .shade = 180 }, .{ .axis = 0, .sign = 1, .u = 1, .v = 2, .shade = 180 },
    .{ .axis = 1, .sign = -1, .u = 0, .v = 2, .shade = 135 }, .{ .axis = 1, .sign = 1, .u = 2, .v = 0, .shade = 255 },
    .{ .axis = 2, .sign = -1, .u = 1, .v = 0, .shade = 207 }, .{ .axis = 2, .sign = 1, .u = 0, .v = 1, .shade = 207 },
};

fn sprite(block: data.Block, face: Face) u8 {
    return switch (block) {
        .air => unreachable,
        .grass => if (face.axis == 1 and face.sign == 1) 0 else 1,
        .dirt => 1,
        .stone => 2,
        .oak_log => 3,
        .oak_leaves => 4,
        .water => 5,
        .sand => 6,
    };
}

fn rectangle(mesh: *terrain.Mesh, a: std.mem.Allocator, face: Face, origin: Pos, w: usize, h: usize, id: u8) !void {
    const base: u32 = @intCast(mesh.vertices.items.len);
    const packed_layer = try terrain.packLayer(id, true, true);
    const corners = [4][2]usize{ .{ 0, 0 }, .{ w, 0 }, .{ w, h }, .{ 0, h } };
    for (corners) |corner| {
        var p = origin;
        p[face.u] += @intCast(corner[0]);
        p[face.v] += @intCast(corner[1]);
        if (face.sign > 0) p[face.axis] += 1;
        // Use horizontal coordinates for U and increasing height for decreasing V on side faces.
        const uv: [2]u16 = if (face.u == 1) .{ @intCast(corner[1] * 32), @intCast((w - corner[0]) * 32) } else if (face.v == 1) .{ @intCast(corner[0] * 32), @intCast((h - corner[1]) * 32) } else .{ @intCast(corner[0] * 32), @intCast(corner[1] * 32) };
        try mesh.vertices.append(a, .{ .position = .{ @floatFromInt(p[0]), @floatFromInt(p[1]), @floatFromInt(p[2]) }, .uv = uv, .layer = packed_layer, .light = .{ 240, 0 }, .color = .{ face.shade, face.shade, face.shade, 255 } });
    }
    for ([_]u32{ 0, 1, 2, 0, 2, 3 }) |i| try mesh.indices.append(a, base + i);
}

pub fn section(mesh: *terrain.Mesh, a: std.mem.Allocator, world: *const World, key: usize, merge: bool) !void {
    const origin = World.origin(key);
    for (faces) |face| for (0..16) |slice| {
        var mask = [_]u8{0} ** 256;
        var p = origin;
        p[face.axis] += @intCast(slice);
        for (0..16) |v| for (0..16) |u| {
            p[face.u] = origin[face.u] + @as(i32, @intCast(u));
            p[face.v] = origin[face.v] + @as(i32, @intCast(v));
            const block = world.get(p);
            if (block == .air) continue;
            var neighbor = p;
            neighbor[face.axis] += face.sign;
            if (world.get(neighbor) == .air) mask[v * 16 + u] = 1 + sprite(block, face);
        };
        for (0..16) |v| for (0..16) |u| {
            const value = mask[v * 16 + u];
            if (value == 0) continue;
            var w: usize = 1;
            var h: usize = 1;
            if (merge) {
                while (u + w < 16 and mask[v * 16 + u + w] == value) w += 1;
                rows: while (v + h < 16) {
                    for (mask[(v + h) * 16 + u ..][0..w]) |cell| if (cell != value) break :rows;
                    h += 1;
                }
            }
            for (v..v + h) |row| @memset(mask[row * 16 + u ..][0..w], 0);
            p[face.u] = origin[face.u] + @as(i32, @intCast(u));
            p[face.v] = origin[face.v] + @as(i32, @intCast(v));
            try rectangle(mesh, a, face, p, w, h, value - 1);
        };
    };
}

pub fn build(a: std.mem.Allocator, world: *const World) !terrain.Mesh {
    var mesh = terrain.Mesh{};
    errdefer mesh.deinit(a);
    for (0..world.sections.len) |key| try section(&mesh, a, world, key, true);
    return mesh;
}

test "adjacent cubes merge across compatible faces and hide shared section seams" {
    var world = World{};
    for ([_]i32{ -2, -1, 0 }) |x| _ = world.set(.{ x, 1, 0 }, .stone);
    var greedy = try build(std.testing.allocator, &world);
    defer greedy.deinit(std.testing.allocator);
    try std.testing.expectEqual(10, greedy.vertices.items.len / 4);
    var plain = terrain.Mesh{};
    defer plain.deinit(std.testing.allocator);
    for (0..32) |key| try section(&plain, std.testing.allocator, &world, key, false);
    try std.testing.expectEqual(14, plain.vertices.items.len / 4);
}
