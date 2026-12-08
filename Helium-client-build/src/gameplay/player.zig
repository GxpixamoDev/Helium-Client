const std = @import("std");
const data = @import("../world/world.zig");
const World = data.World;
const Pos = data.Pos;
pub const Vec = [3]f32;
pub const Input = struct { forward: f32 = 0, strafe: f32 = 0, jump: bool = false, sprint: bool = false };
pub const Hit = struct { block: Pos, previous: Pos };
fn cell(v: f32) i32 {
    return @intFromFloat(@floor(v));
}

pub const Player = struct {
    position: Vec = .{ 0.5, 18, 12.5 },
    yaw: f32 = 0,
    pitch: f32 = -0.20,
    vertical: f32 = 0,
    grounded: bool = false,
    selected: data.Block = .grass,

    pub fn spawn(world: *const World) Player {
        var player = Player{};
        var y: i32 = 31;
        while (y > 0 and world.get(.{ 0, y, 12 }) == .air) : (y -= 1) {}
        player.position[1] = @floatFromInt(y + 1);
        return player;
    }
    pub fn eye(self: Player) Vec {
        return .{ self.position[0], self.position[1] + 1.62, self.position[2] };
    }
    pub fn direction(self: Player) Vec {
        return .{ @sin(self.yaw) * @cos(self.pitch), @sin(self.pitch), -@cos(self.yaw) * @cos(self.pitch) };
    }

    fn bounds(p: Vec) [2]Pos {
        return .{ .{ cell(p[0] - 0.3 + 0.0001), cell(p[1] + 0.0001), cell(p[2] - 0.3 + 0.0001) }, .{ cell(p[0] + 0.3 - 0.0001), cell(p[1] + 1.8 - 0.0001), cell(p[2] + 0.3 - 0.0001) } };
    }

    pub fn intersects(self: Player, block: Pos) bool {
        const box = bounds(self.position);
        for (0..3) |axis| if (block[axis] < box[0][axis] or block[axis] > box[1][axis]) return false;
        return true;
    }

    fn blocked(world: *const World, p: Vec) bool {
        const box = bounds(p);
        var x = box[0][0];
        while (x <= box[1][0]) : (x += 1) {
            var y = box[0][1];
            while (y <= box[1][1]) : (y += 1) {
                var z = box[0][2];
                while (z <= box[1][2]) : (z += 1) {
                    if (x < World.min[0] or x >= World.max[0] or z < World.min[2] or z >= World.max[2] or y < 0 or world.get(.{ x, y, z }) != .air) return true;
                }
            }
        }
        return false;
    }

    fn move(self: *Player, world: *const World, axis: usize, delta: f32) bool {
        // Sweep in sub-block increments, then bisect only the first colliding interval.
        const steps: usize = @max(1, @as(usize, @intFromFloat(@ceil(@abs(delta) / 0.4))));
        const step = delta / @as(f32, @floatFromInt(steps));
        for (0..steps) |_| {
            var p = self.position;
            p[axis] += step;
            if (!blocked(world, p)) {
                self.position = p;
                continue;
            }
            var low: f32 = 0;
            var high: f32 = 1;
            for (0..14) |_| {
                const mid = (low + high) * 0.5;
                p[axis] = self.position[axis] + mid * step;
                if (blocked(world, p)) high = mid else low = mid;
            }
            self.position[axis] += low * step;
            return false;
        }
        return true;
    }

    pub fn tick(self: *Player, world: *const World, input: Input) void {
        const dt: f32 = 0.05;
        const length = @max(1, @sqrt(input.forward * input.forward + input.strafe * input.strafe));
        const distance = (if (input.sprint) @as(f32, 5.6) else 4.3) * dt / length;
        const s = @sin(self.yaw);
        const c = @cos(self.yaw);
        _ = self.move(world, 0, (s * input.forward + c * input.strafe) * distance);
        _ = self.move(world, 2, (-c * input.forward + s * input.strafe) * distance);
        if (input.jump and self.grounded) self.vertical = 8.4;
        self.vertical = @max(-45, self.vertical - 26 * dt);
        const free = self.move(world, 1, self.vertical * dt);
        self.grounded = !free and self.vertical < 0;
        if (!free) self.vertical = 0;
    }

    pub fn target(self: Player, world: *const World) ?Hit {
        const start = self.eye();
        const dir = self.direction();
        var p = Pos{ cell(start[0]), cell(start[1]), cell(start[2]) };
        var step: Pos = undefined;
        var next: Vec = undefined;
        var stride: Vec = undefined;
        for (0..3) |axis| {
            step[axis] = if (dir[axis] < 0) -1 else 1;
            stride[axis] = if (@abs(dir[axis]) < 0.000001) std.math.inf(f32) else 1 / @abs(dir[axis]);
            const edge: f32 = @floatFromInt(p[axis] + @as(i32, if (step[axis] > 0) 1 else 0));
            next[axis] = if (std.math.isInf(stride[axis])) stride[axis] else (edge - start[axis]) / dir[axis];
        }
        while (true) {
            var axis: usize = 0;
            if (next[1] < next[axis]) axis = 1;
            if (next[2] < next[axis]) axis = 2;
            if (next[axis] > 6) return null;
            const previous = p;
            p[axis] += step[axis];
            if (world.get(p) != .air) return .{ .block = p, .previous = previous };
            next[axis] += stride[axis];
        }
    }
};

test "player lands, jumps, and targets the near face without hitting distant blocks" {
    var world = World{};
    _ = world.set(.{ 0, 0, 0 }, .stone);
    var p = Player{ .position = .{ 0.5, 3, 0.5 }, .pitch = 0 };
    for (0..40) |_| p.tick(&world, .{});
    try std.testing.expect(p.grounded);
    try std.testing.expectApproxEqAbs(@as(f32, 1), p.position[1], 0.001);
    _ = world.set(.{ 0, 2, -3 }, .stone);
    const hit = p.target(&world).?;
    try std.testing.expectEqual(Pos{ 0, 2, -3 }, hit.block);
    try std.testing.expectEqual(Pos{ 0, 2, -2 }, hit.previous);
    p.tick(&world, .{ .jump = true });
    try std.testing.expect(!p.grounded and p.position[1] > 1.3);
}
