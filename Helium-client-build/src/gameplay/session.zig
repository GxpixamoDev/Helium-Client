const std = @import("std");
const data = @import("../world/world.zig");
const World = data.World;
const Save = @import("../world/save.zig").Save;
const Player = @import("player.zig").Player;

pub const Session = struct {
    world: World,
    save: ?Save,
    player: Player,
    revision: u64 = 0,

    pub fn open(path: []const u8) !Session {
        var save = try Save.open(path);
        errdefer save.close();
        var world = World{};
        if (!try save.load(&world)) world.generate();
        return .{ .world = world, .save = save, .player = Player.spawn(&world) };
    }

    pub fn edit(self: *Session, place: bool) !bool {
        const save = self.save orelse return false;
        const hit = self.player.target(&self.world) orelse return false;
        const pos = if (place) hit.previous else hit.block;
        if (pos[1] == 0 or !World.inside(pos) or (place and self.player.intersects(pos))) return false;
        const old = self.world.get(pos);
        if (!self.world.set(pos, if (place) self.player.selected else .air)) return false;
        errdefer _ = self.world.set(pos, old);
        try save.write(&self.world);
        self.revision += 1;
        return true;
    }
};

test "break and place persist through the playable session entry point" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try tmp.dir.realpathAlloc(std.testing.allocator, ".");
    defer std.testing.allocator.free(path);
    var pos: data.Pos = undefined;
    {
        var game = try Session.open(path);
        defer game.save.?.close();
        game.player.pitch = -std.math.pi / 2.0;
        pos = game.player.target(&game.world).?.block;
        try std.testing.expect(try game.edit(false));
        game.player.selected = .stone;
        // Move away from the column so the edit does not intersect the body.
        game.player.position[1] += 0.25;
        try std.testing.expect(try game.edit(true));
    }
    var restored = try Session.open(path);
    defer restored.save.?.close();
    try std.testing.expectEqual(data.Block.stone, restored.world.get(pos));
}
