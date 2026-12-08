// SPDX-License-Identifier: LGPL-3.0-or-later
// Coordinate and section layouts from horizon-core/src/position.rs.
const std = @import("std");
pub const BlockPos = struct {
    x: i32,
    y: i32,
    z: i32,

    pub fn sectionIndex(p: BlockPos) usize {
        return @intCast((p.y & 15) << 8 | (p.z & 15) << 4 | (p.x & 15));
    }
    pub fn sectionRelative(p: BlockPos) u12 {
        return @intCast((p.x & 15) << 8 | (p.z & 15) << 4 | (p.y & 15));
    }
    pub fn section(p: BlockPos) SectionPos {
        return .{ .x = p.x >> 4, .y = p.y >> 4, .z = p.z >> 4 };
    }
    pub fn pack(p: BlockPos) i64 {
        return pack3(26, 12, p.x, p.y, p.z);
    }
    pub fn unpack(v: i64) BlockPos {
        return .{ .x = @intCast(v >> 38), .y = @as(i12, @truncate(v)), .z = @as(i26, @truncate(v >> 12)) };
    }
};
fn pack3(comptime horizontal: u6, comptime vertical: u6, x: i32, y: i32, z: i32) i64 {
    const H = std.meta.Int(.unsigned, horizontal);
    const V = std.meta.Int(.unsigned, vertical);
    const xx: H = @truncate(@as(u32, @bitCast(x)));
    const yy: V = @truncate(@as(u32, @bitCast(y)));
    const zz: H = @truncate(@as(u32, @bitCast(z)));
    return @bitCast((@as(u64, xx) << (horizontal + vertical)) | (@as(u64, zz) << vertical) | yy);
}
pub const SectionPos = struct {
    x: i32,
    y: i32,
    z: i32,
    pub fn pack(p: SectionPos) i64 {
        return pack3(22, 20, p.x, p.y, p.z);
    }
    pub fn unpack(v: i64) SectionPos {
        return .{ .x = @intCast(v >> 42), .y = @as(i20, @truncate(v)), .z = @as(i22, @truncate(v >> 20)) };
    }
    pub fn relativeToBlock(p: SectionPos, r: u12) BlockPos {
        return .{ .x = (p.x << 4) +% @as(i32, r >> 8), .y = (p.y << 4) +% @as(i32, r & 15), .z = (p.z << 4) +% @as(i32, (r >> 4) & 15) };
    }
};
pub const ChunkPos = struct {
    x: i32,
    z: i32,
    pub fn region(p: ChunkPos) ChunkPos {
        return .{ .x = p.x >> 5, .z = p.z >> 5 };
    }
    pub fn regionSlot(p: ChunkPos) u10 {
        return @intCast((p.x & 31) | ((p.z & 31) << 5));
    }
};
test "signed position widths and all section packet and storage coordinates" {
    const p = BlockPos{ .x = -33_554_432, .y = -2048, .z = 33_554_431 };
    try std.testing.expectEqual(p, BlockPos.unpack(p.pack()));
    const section = SectionPos{ .x = -2_097_152, .y = -524_288, .z = 2_097_151 };
    try std.testing.expectEqual(section, SectionPos.unpack(section.pack()));
    for (0..4096) |i| {
        const r: u12 = @intCast(i);
        const pos = (SectionPos{ .x = -1, .y = -1, .z = 1 }).relativeToBlock(r);
        try std.testing.expectEqual(r, pos.sectionRelative());
        try std.testing.expectEqual(((i & 15) << 8) | (i & 240) | (i >> 8), pos.sectionIndex());
    }
    const chunk = ChunkPos{ .x = -1, .z = -33 };
    try std.testing.expectEqual(ChunkPos{ .x = -1, .z = -2 }, chunk.region());
    try std.testing.expectEqual(1023, chunk.regionSlot());
}
