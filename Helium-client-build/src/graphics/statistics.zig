const std = @import("std");
const api = @import("device.zig");
const c = api.c;

pub const Statistics = struct {
    queries: c.VkQueryPool = null,
    pending: bool = false,
    draws: u64 = 0,
    triangles: u64 = 0,
    upload_bytes: u64 = 0,
    gpu_ticks: u128 = 0,
    gpu_samples: u64 = 0,
    cpu_record_ns: u64 = 0,

    pub fn init(dev: api.Device, enabled: bool) !Statistics {
        var self = Statistics{};
        if (enabled and dev.timestamp_bits != 0) {
            try api.check(c.vkCreateQueryPool(dev.handle, &.{
                .sType = c.VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO,
                .queryType = c.VK_QUERY_TYPE_TIMESTAMP,
                .queryCount = 2,
            }, null, &self.queries));
        }
        return self;
    }

    pub fn deinit(self: Statistics, dev: api.Device) void {
        c.vkDestroyQueryPool(dev.handle, self.queries, null);
    }

    pub fn collect(self: *Statistics, dev: api.Device) !void {
        if (!self.pending) return;
        var ticks: [2]u64 = undefined;
        try api.check(c.vkGetQueryPoolResults(dev.handle, self.queries, 0, 2, @sizeOf(@TypeOf(ticks)), &ticks, @sizeOf(u64), c.VK_QUERY_RESULT_64_BIT | c.VK_QUERY_RESULT_WAIT_BIT));
        const mask = @as(u64, std.math.maxInt(u64)) >> @as(u6, @intCast(64 - dev.timestamp_bits));
        self.gpu_ticks += (ticks[1] -% ticks[0]) & mask;
        self.gpu_samples += 1;
        self.pending = false;
    }

    pub fn report(self: Statistics, dev: api.Device, frames: u64, elapsed: u64) void {
        const seconds = @as(f64, @floatFromInt(elapsed)) / std.time.ns_per_s;
        const fps = if (seconds > 0) @as(f64, @floatFromInt(frames)) / seconds else 0;
        const cpu_us = @as(f64, @floatFromInt(self.cpu_record_ns)) / @as(f64, @floatFromInt(@max(1, self.draws))) / 1000;
        std.log.info("{d} presented, {d} submitted draws, {d} triangles, {d} staged bytes, {d:.1} FPS, CPU recording {d:.1} us/draw", .{ frames, self.draws, self.triangles, self.upload_bytes, fps, cpu_us });
        if (self.gpu_samples != 0) {
            const us = @as(f64, @floatFromInt(self.gpu_ticks)) * dev.timestamp_period / @as(f64, @floatFromInt(self.gpu_samples)) / 1000;
            std.log.info("GPU commands {d:.1} us/submission ({d} timestamp pairs)", .{ us, self.gpu_samples });
        } else std.log.info("GPU timestamps unavailable for this run", .{});
    }
};
