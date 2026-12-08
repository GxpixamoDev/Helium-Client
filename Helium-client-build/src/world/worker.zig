// One in-flight snapshot. Edits arriving while it runs are coalesced by the caller.
const std = @import("std");
const World = @import("world.zig").World;
const mesher = @import("mesher.zig");
const Mesh = @import("../graphics/terrain.zig").Mesh;
pub const Worker = struct {
    allocator: std.mem.Allocator,
    snapshot: World = undefined,
    revision: u64 = 0,
    thread: ?std.Thread = null,
    done: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    result: anyerror!Mesh = undefined,

    pub fn start(self: *Worker, world: *const World, revision: u64) !void {
        std.debug.assert(self.thread == null);
        self.snapshot = world.*;
        self.revision = revision;
        self.done.store(false, .monotonic);
        self.thread = try std.Thread.spawn(.{}, run, .{self});
    }

    fn run(self: *Worker) void {
        self.result = mesher.build(self.allocator, &self.snapshot);
        self.done.store(true, .release);
    }

    pub fn take(self: *Worker) !?Mesh {
        if (self.thread == null or !self.done.load(.acquire)) return null;
        self.thread.?.join();
        self.thread = null;
        return try self.result;
    }

    pub fn deinit(self: *Worker) void {
        if (self.thread) |thread| {
            thread.join();
            if (self.result) |mesh| {
                var owned = mesh;
                owned.deinit(self.allocator);
            } else |_| {}
        }
    }
};
