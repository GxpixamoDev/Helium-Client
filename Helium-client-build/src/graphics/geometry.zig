const std = @import("std");
const api = @import("device.zig");
const Mesh = @import("terrain.zig").Mesh;
pub const Geometry = struct {
    vertices: api.Buffer,
    indices: api.Buffer,
    count: u32,
    pub fn upload(dev: api.Device, mesh: *const Mesh) !Geometry {
        const vertices = try api.Buffer.upload(dev, std.mem.sliceAsBytes(mesh.vertices.items), api.c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
        errdefer vertices.deinit(dev);
        const indices = try api.Buffer.upload(dev, std.mem.sliceAsBytes(mesh.indices.items), api.c.VK_BUFFER_USAGE_INDEX_BUFFER_BIT);
        return .{ .vertices = vertices, .indices = indices, .count = @intCast(mesh.indices.items.len) };
    }
    pub fn deinit(self: Geometry, dev: api.Device) void {
        self.vertices.deinit(dev);
        self.indices.deinit(dev);
    }
};
