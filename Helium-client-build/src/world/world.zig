const std = @import("std");

pub const Block = enum(u8) { air, grass, dirt, stone, oak_log, oak_leaves, water, sand };
pub const Pos = [3]i32;
pub const Section = struct {
    blocks: [4096]Block = .{.air} ** 4096,

    fn index(p: Pos) usize {
        const block = @import("../horizon/position.zig").BlockPos{ .x = p[0], .y = p[1], .z = p[2] };
        return block.sectionIndex();
    }
};

pub const World = struct {
    pub const min: Pos = .{ -32, 0, -32 };
    pub const max: Pos = .{ 32, 32, 32 };
    sections: [32]Section = .{Section{}} ** 32,

    pub fn inside(p: Pos) bool {
        for (0..3) |i| if (p[i] < min[i] or p[i] >= max[i]) return false;
        return true;
    }

    pub fn sectionIndex(p: Pos) usize {
        return @intCast(@divFloor(p[0] - min[0], 16) + 4 * (@divFloor(p[2] - min[2], 16) + 4 * @divFloor(p[1], 16)));
    }

    pub fn origin(section: usize) Pos {
        return .{ min[0] + 16 * @as(i32, @intCast(section % 4)), 16 * @as(i32, @intCast(section / 16)), min[2] + 16 * @as(i32, @intCast(section / 4 % 4)) };
    }

    pub fn get(self: *const World, p: Pos) Block {
        if (!inside(p)) return .air;
        return self.sections[sectionIndex(p)].blocks[Section.index(p)];
    }

    pub fn set(self: *World, p: Pos, block: Block) bool {
        if (!inside(p)) return false;
        const slot = &self.sections[sectionIndex(p)].blocks[Section.index(p)];
        if (slot.* == block) return false;
        slot.* = block;
        return true;
    }

    pub fn ground(x: i32, z: i32) i32 {
        const xf: f32 = @floatFromInt(x);
        const zf: f32 = @floatFromInt(z);
        return @intFromFloat(8 + 3 * @sin(xf * 0.12) + 2 * @cos(zf * 0.17) + 2 * @sin((xf + zf) * 0.21));
    }

    pub fn generate(self: *World) void {
        self.* = .{};
        for (0..64) |iz| for (0..64) |ix| {
            const x = min[0] + @as(i32, @intCast(ix));
            const z = min[2] + @as(i32, @intCast(iz));
            const h = ground(x, z);
            for (0..@intCast(h)) |iy| {
                const y: i32 = @intCast(iy);
                _ = self.set(.{ x, y, z }, if (y == h - 1) .grass else if (y >= h - 4) .dirt else .stone);
            }
        };
        const trees = [_][2]i32{ .{ -12, -20 }, .{ 3, -12 }, .{ 16, -19 }, .{ -22, -3 }, .{ 20, 5 }, .{ -8, 10 }, .{ 12, 22 }, .{ -21, 19 } };
        for (trees) |xz| {
            const x, const z = xz;
            const h = ground(x, z);
            for (0..5) |iy| _ = self.set(.{ x, h + @as(i32, @intCast(iy)), z }, .oak_log);
            for (0..4) |iy| for (0..5) |iz| for (0..5) |ix| {
                const dx = @as(i32, @intCast(ix)) - 2;
                const dz = @as(i32, @intCast(iz)) - 2;
                if (@abs(dx) + @abs(dz) > (if (iy == 3) @as(u32, 1) else 3)) continue;
                const p = Pos{ x + dx, h + 3 + @as(i32, @intCast(iy)), z + dz };
                if (self.get(p) == .air) _ = self.set(p, .oak_leaves);
            };
        }
    }
};

test "negative section edges have distinct blocks and a shared neighbor" {
    var world = World{};
    try std.testing.expect(world.set(.{ -1, 15, -1 }, .stone));
    try std.testing.expect(world.set(.{ 0, 16, -1 }, .grass));
    try std.testing.expectEqual(Block.stone, world.get(.{ -1, 15, -1 }));
    try std.testing.expectEqual(Block.grass, world.get(.{ 0, 16, -1 }));
    try std.testing.expect(!world.set(.{ 32, 0, 0 }, .stone));
}
