// SPDX-License-Identifier: LGPL-3.0-or-later
// Read-only named-tag traversal ported from horizon-core/src/nbt.rs.
// Names and string payloads are borrowed in their disk encoding.
const std = @import("std");
pub const Cursor = struct {
    bytes: []const u8,

    pub fn take(c: *Cursor, n: usize) ![]const u8 {
        if (n > c.bytes.len) return error.TruncatedNbt;
        const out = c.bytes[0..n];
        c.bytes = c.bytes[n..];
        return out;
    }
    pub fn int(c: *Cursor, comptime T: type) !T {
        const bytes = try c.take(@sizeOf(T));
        return std.mem.readInt(T, bytes[0..@sizeOf(T)], .big);
    }
    pub fn string(c: *Cursor) ![]const u8 {
        return c.take(try c.int(u16));
    }
    pub fn count(c: *Cursor) !usize {
        return std.math.cast(usize, try c.int(i32)) orelse error.InvalidNbtCount;
    }
    fn skip(c: *Cursor, tag: u8, depth: usize) anyerror!void {
        if (depth > 128) return error.NbtTooDeep;
        switch (tag) {
            1, 2, 3, 4, 5, 6 => _ = try c.take(([_]u8{ 1, 2, 4, 8, 4, 8 })[tag - 1]),
            7, 11, 12 => {
                const n = try c.count();
                const width: usize = switch (tag) {
                    7 => 1,
                    11 => 4,
                    else => 8,
                };
                _ = try c.take(try std.math.mul(usize, n, width));
            },
            8 => _ = try c.string(),
            9 => {
                const child = try c.int(u8);
                const n = try c.count();
                if (n > c.bytes.len) return error.TruncatedNbt;
                for (0..n) |_| try c.skip(child, depth + 1);
            },
            10 => while (true) {
                const child = try c.int(u8);
                if (child == 0) break;
                _ = try c.string();
                try c.skip(child, depth + 1);
            },
            else => return error.InvalidNbtType,
        }
    }
    pub fn payload(c: *Cursor, tag: u8) !Cursor {
        const start = c.bytes;
        try c.skip(tag, 0);
        return .{ .bytes = start[0 .. start.len - c.bytes.len] };
    }
    pub fn field(compound: Cursor, name: []const u8, expected: u8) !?Cursor {
        var c = compound;
        while (true) {
            const tag = try c.int(u8);
            if (tag == 0) return null;
            const key = try c.string();
            const item = try c.payload(tag);
            if (std.mem.eql(u8, key, name)) {
                if (tag != expected) return error.InvalidNbtType;
                return item;
            }
        }
    }
};
test "reject truncated arrays and negative lengths" {
    var c = Cursor{ .bytes = &.{ 0, 0, 0, 2, 0 } };
    try std.testing.expectError(error.TruncatedNbt, c.payload(12));
    c.bytes = &.{ 255, 255, 255, 255 };
    try std.testing.expectError(error.InvalidNbtCount, c.payload(7));
}
