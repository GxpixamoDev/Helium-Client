// Local editable-world snapshot. Version and dimensions are checked before installing any blocks.
const std = @import("std");
const data = @import("world.zig");
const header = "HeliumWorld\x01\x04\x02\x04";
pub const Save = struct {
    dir: std.fs.Dir,
    lock: std.fs.File,

    pub fn open(path: []const u8) !Save {
        var dir = try std.fs.cwd().makeOpenPath(path, .{});
        errdefer dir.close();
        const lock = try dir.createFile("session.lock", .{ .truncate = false, .lock = .exclusive, .lock_nonblocking = true });
        return .{ .dir = dir, .lock = lock };
    }

    pub fn close(self: *Save) void {
        self.lock.close();
        self.dir.close();
    }

    pub fn load(self: Save, world: *data.World) !bool {
        const f = self.dir.openFile("blocks.hlw", .{}) catch |e| switch (e) {
            error.FileNotFound => return false,
            else => return e,
        };
        defer f.close();
        var magic: [header.len]u8 = undefined;
        if (try f.readAll(&magic) != magic.len or !std.mem.eql(u8, &magic, header)) return error.InvalidWorld;
        var candidate = data.World{};
        const bytes = std.mem.asBytes(&candidate.sections);
        if (try f.readAll(bytes) != bytes.len) return error.InvalidWorld;
        for (bytes) |block| if (block > @intFromEnum(data.Block.oak_leaves)) return error.InvalidWorld;
        var hash: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(bytes, &hash, .{});
        var saved_hash: [32]u8 = undefined;
        if (try f.readAll(&saved_hash) != 32 or !std.mem.eql(u8, &hash, &saved_hash) or try f.getEndPos() != header.len + bytes.len + 32) return error.InvalidWorld;
        world.* = candidate;
        return true;
    }

    pub fn write(self: Save, world: *const data.World) !void {
        var buffer: [8192]u8 = undefined;
        var file = try self.dir.atomicFile("blocks.hlw", .{ .write_buffer = &buffer });
        defer file.deinit();
        const bytes = std.mem.asBytes(&world.sections);
        var hash: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(bytes, &hash, .{});
        try file.file_writer.interface.writeAll(header);
        try file.file_writer.interface.writeAll(bytes);
        try file.file_writer.interface.writeAll(&hash);
        try file.flush();
        try file.file_writer.file.sync();
        try file.renameIntoPlace();
    }
};

test "round-trip edits, exclude simultaneous writers and reject corrupt saves" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try tmp.dir.realpathAlloc(std.testing.allocator, ".");
    defer std.testing.allocator.free(path);
    var save = try Save.open(path);
    defer save.close();
    try std.testing.expectError(error.WouldBlock, Save.open(path));
    var world = data.World{};
    world.generate();
    _ = world.set(.{ -3, 20, -9 }, .oak_log);
    try save.write(&world);
    var copy = data.World{};
    try std.testing.expect(try save.load(&copy));
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&world.sections), std.mem.asBytes(&copy.sections));
    try tmp.dir.writeFile(.{ .sub_path = "blocks.hlw", .data = "broken" });
    try std.testing.expectError(error.InvalidWorld, save.load(&copy));
}
