// SPDX-License-Identifier: LGPL-3.0-or-later
// Saved section layout from horizon-world/src/chunk.rs and horizon-core/src/storage.rs.
const std = @import("std");
const Cursor = @import("nbt.zig").Cursor;
const data = @import("../world/world.zig");
const region = @import("region.zig");
const Block = data.Block;

// This is a visualization lookup. Palette names stay in the source save.
fn material(name: []const u8) Block {
    const eq = std.mem.eql;
    if (eq(u8, name, "minecraft:air") or eq(u8, name, "minecraft:cave_air") or eq(u8, name, "minecraft:void_air")) return .air;
    if (eq(u8, name, "minecraft:water") or eq(u8, name, "minecraft:bubble_column")) return .water;
    if (eq(u8, name, "minecraft:sand")) return .sand;
    if (eq(u8, name, "minecraft:grass_block")) return .grass;
    if (std.mem.endsWith(u8, name, "_log")) return .oak_log;
    if (std.mem.endsWith(u8, name, "_leaves")) return .oak_leaves;
    if (eq(u8, name, "minecraft:dirt") or eq(u8, name, "minecraft:rooted_dirt")) return .dirt;
    return .stone;
}

fn unpack(states: Cursor, out: *data.Section) !void {
    var palette = try states.field("palette", 9) orelse return error.MissingPalette;
    const tag = try palette.int(u8);
    if (tag != 8 and tag != 10) return error.InvalidPalette;
    const len = try palette.count();
    if (len == 0 or len > 4096) return error.InvalidPalette;
    var materials: [4096]Block = undefined;
    for (materials[0..len]) |*m| {
        if (tag == 8) {
            m.* = material(try palette.string());
            continue;
        }
        const entry = try palette.payload(10);
        // 26.3 stores a mixed list's string in a compound under the empty key.
        var name = try entry.field("id", 8) orelse try entry.field("", 8) orelse try entry.field("Name", 8) orelse return error.InvalidPalette;
        m.* = material(try name.string());
    }
    if (len == 1) {
        @memset(&out.blocks, materials[0]);
        return;
    }
    const bits: usize = @max(4, std.math.log2_int_ceil(usize, len));
    const per_word = 64 / bits;
    var words = try states.field("data", 12) orelse return error.MissingPackedData;
    if (try words.count() != std.math.divCeil(usize, 4096, per_word) catch unreachable) return error.InvalidPackedLength;
    var word: u64 = 0;
    const mask = (@as(u64, 1) << @intCast(bits)) - 1;
    for (&out.blocks, 0..) |*block, i| {
        if (i % per_word == 0) word = try words.int(u64);
        const id = word & mask;
        if (id >= len) return error.InvalidPaletteIndex;
        block.* = materials[id];
        word >>= @intCast(bits);
    }
}

const Sections = struct {
    list: Cursor,
    count: usize,
    fn init(bytes: []const u8) !Sections {
        var root = Cursor{ .bytes = bytes };
        if (try root.int(u8) != 10) return error.InvalidChunkRoot;
        _ = try root.string();
        var list = try root.field("sections", 9) orelse return error.MissingSections;
        if (try list.int(u8) != 10) return error.InvalidSectionList;
        return .{ .count = try list.count(), .list = list };
    }
    fn next(self: *Sections) !?struct { y: i32, states: ?Cursor } {
        if (self.count == 0) return null;
        self.count -= 1;
        const section = try self.list.payload(10);
        var y = try section.field("Y", 1) orelse return error.MissingSectionY;
        return .{ .y = try y.int(i8), .states = try section.field("block_states", 10) };
    }
};

pub const View = struct { world: data.World, chunks: usize, base_y: i32 };
pub fn load(a: std.mem.Allocator, path: []const u8) !View {
    var root = try std.fs.cwd().openDir(path, .{});
    defer root.close();
    var dir = root.openDir("dimensions/minecraft/overworld/region", .{}) catch |e| switch (e) {
        error.FileNotFound => try root.openDir("region", .{}),
        else => return e,
    };
    defer dir.close();
    const center = try region.readChunk(a, dir, 0, 0) orelse return error.MissingOriginChunk;
    defer a.free(center);
    var sections = try Sections.init(center);
    var surface: ?i32 = null;
    while (try sections.next()) |s| {
        var section: data.Section = undefined;
        try unpack(s.states orelse continue, &section);
        for (0..16) |y| if (section.blocks[y * 256 + 12 * 16] != .air) {
            const height = s.y * 16 + @as(i32, @intCast(y));
            surface = @max(surface orelse height, height);
        };
    }
    const base = @divFloor((surface orelse 0) - 8, 16) * 16;
    var view = View{ .world = .{}, .chunks = 0, .base_y = base };
    for (0..4) |iz| for (0..4) |ix| {
        const x = @as(i32, @intCast(ix)) - 2;
        const z = @as(i32, @intCast(iz)) - 2;
        const bytes = if (x == 0 and z == 0) center else try region.readChunk(a, dir, x, z) orelse continue;
        defer if (bytes.ptr != center.ptr) a.free(bytes);
        var src = try Sections.init(bytes);
        var seen = [_]bool{ false, false };
        while (try src.next()) |s| {
            const local = s.y * 16 - base;
            if (local < 0 or local >= 32) continue;
            const layer: usize = @intCast(@divExact(local, 16));
            if (seen[layer]) return error.DuplicateSection;
            seen[layer] = true;
            const slot = data.World.sectionIndex(.{ x * 16, local, z * 16 });
            try unpack(s.states orelse continue, &view.world.sections[slot]);
        }
        view.chunks += 1;
    };
    return view;
}

test "five-bit Horizon section discards word padding and rejects invalid indices" {
    var encoded = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer encoded.deinit();
    const w = &encoded.writer;
    try w.writeAll("\x09\x00\x07palette\x0a");
    try w.writeInt(i32, 17, .big);
    for (0..17) |i| {
        const name = if (i == 16) "minecraft:dirt" else "minecraft:air";
        try w.writeAll("\x08\x00\x04Name");
        try w.writeInt(u16, @intCast(name.len), .big);
        try w.writeAll(name);
        try w.writeByte(0);
    }
    try w.writeAll("\x0c\x00\x04data");
    try w.writeInt(i32, 342, .big);
    const first = encoded.written().len;
    for (0..342) |_| try w.writeInt(u64, 0xf000000000000010, .big);
    try w.writeByte(0);
    var section: data.Section = undefined;
    try unpack(.{ .bytes = encoded.written() }, &section);
    for (section.blocks, 0..) |b, i| try std.testing.expectEqual(if (i % 12 == 0) Block.dirt else Block.air, b);
    encoded.written()[first + 7] = 17;
    try std.testing.expectError(error.InvalidPaletteIndex, unpack(.{ .bytes = encoded.written() }, &section));
}

test "26.3 palette supports strings, state ids and mixed-list wrappers" {
    var section: data.Section = undefined;
    const prefix = "\x09\x00\x07palette";
    try unpack(.{ .bytes = prefix ++ "\x08\x00\x00\x00\x01\x00\x0fminecraft:water\x00" }, &section);
    try std.testing.expectEqual(Block.water, section.blocks[4095]);
    try unpack(.{ .bytes = prefix ++ "\x0a\x00\x00\x00\x01\x08\x00\x02id\x00\x0eminecraft:sand\x00\x00" }, &section);
    try std.testing.expectEqual(Block.sand, section.blocks[4095]);
    try unpack(.{ .bytes = prefix ++ "\x0a\x00\x00\x00\x01\x08\x00\x00\x00\x0dminecraft:air\x00\x00" }, &section);
    try std.testing.expectEqual(Block.air, section.blocks[4095]);
}
