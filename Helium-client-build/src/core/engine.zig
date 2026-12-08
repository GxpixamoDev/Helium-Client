const std = @import("std");

pub const Engine = struct {
    pub const State = enum { ready, running, stopped };
    pub const tick_ns: u64 = 50 * std.time.ns_per_ms;

    state: State = .ready,
    ticks: u64 = 0,
    remainder_ns: u64 = 0,

    pub fn start(self: *Engine) error{AlreadyStarted}!void {
        if (self.state != .ready) return error.AlreadyStarted;
        self.state = .running;
    }

    /// Returns the number of simulation steps due for this elapsed interval.
    /// Sub-tick time carries forward. An overflow leaves the clock intact.
    pub fn advance(self: *Engine, elapsed_ns: u64) error{ NotRunning, Overflow }!u64 {
        if (self.state != .running) return error.NotRunning;
        const elapsed = @as(u128, elapsed_ns) + self.remainder_ns;
        const steps: u64 = @intCast(elapsed / tick_ns);
        self.ticks = try std.math.add(u64, self.ticks, steps);
        self.remainder_ns = @intCast(elapsed % tick_ns);
        return steps;
    }

    pub fn stop(self: *Engine) error{NotRunning}!void {
        if (self.state != .running) return error.NotRunning;
        self.state = .stopped;
    }
};

test "each engine instance has a single lifetime" {
    var engine = Engine{};
    try std.testing.expectError(error.NotRunning, engine.advance(0));
    try std.testing.expectError(error.NotRunning, engine.stop());
    try engine.start();
    try std.testing.expectError(error.AlreadyStarted, engine.start());
    try engine.stop();
    try std.testing.expectEqual(Engine.State.stopped, engine.state);
    try std.testing.expectError(error.NotRunning, engine.advance(Engine.tick_ns));
    try std.testing.expectError(error.NotRunning, engine.stop());
    try std.testing.expectError(error.AlreadyStarted, engine.start());
}

test "irregular frame intervals preserve tick boundaries and remainder" {
    var engine = Engine{};
    try engine.start();
    try std.testing.expectEqual(0, try engine.advance(Engine.tick_ns - 1));
    try std.testing.expectEqual(1, try engine.advance(1));
    try std.testing.expectEqual(3, try engine.advance(3 * Engine.tick_ns + 7));
    try std.testing.expectEqual(0, try engine.advance(0));
    try std.testing.expectEqual(4, engine.ticks);
    try std.testing.expectEqual(7, engine.remainder_ns);
}

test "maximum delta preserves fractional time and overflow is transactional" {
    var engine = Engine{};
    try engine.start();
    _ = try engine.advance(Engine.tick_ns - 1);
    const max = std.math.maxInt(u64);
    const elapsed = @as(u128, max) + Engine.tick_ns - 1;
    try std.testing.expectEqual(elapsed / Engine.tick_ns, try engine.advance(max));
    try std.testing.expectEqual(elapsed % Engine.tick_ns, engine.remainder_ns);
    engine.ticks = max;
    const before = engine;
    try std.testing.expectError(error.Overflow, engine.advance(Engine.tick_ns + 1));
    try std.testing.expectEqualDeep(before, engine);
}
