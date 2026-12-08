// One persistent staging slot for the renderer's single frame in flight.
const std = @import("std");
const api = @import("device.zig");
const c = api.c;
const tiles = @import("tiles.zig");
const Textures = @import("textures.zig").Textures;

pub const Update = struct { sprite: u16, pixels: *const tiles.Tile };

pub const FrameUpload = struct {
    buffer: api.Buffer,
    mapped: *tiles.Tile,

    pub fn init(dev: api.Device) !FrameUpload {
        const buffer = try api.Buffer.init(dev, @sizeOf(tiles.Tile), c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
        errdefer buffer.deinit(dev);
        var address: ?*anyopaque = null;
        try api.check(c.vkMapMemory(dev.handle, buffer.memory, 0, @sizeOf(tiles.Tile), 0, &address));
        return .{ .buffer = buffer, .mapped = @ptrCast(address.?) };
    }

    pub fn deinit(self: FrameUpload, dev: api.Device) void {
        c.vkUnmapMemory(dev.handle, self.buffer.memory);
        self.buffer.deinit(dev);
    }

    // Called only after the previous submission's fence has signaled.
    pub fn record(self: FrameUpload, command: c.VkCommandBuffer, atlas: *const Textures, update: Update) !void {
        if (update.sprite >= atlas.sprite_count) return error.MissingTerrainSprite;
        self.mapped.* = update.pixels.*;
        const image = atlas.banks[update.sprite / tiles.bank_size].image;
        const layer = update.sprite % tiles.bank_size;
        var barrier = c.VkImageMemoryBarrier{
            .sType = c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
            .image = image,
            .subresourceRange = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .levelCount = 1, .baseArrayLayer = layer, .layerCount = 1 },
            .srcQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
            .dstQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
            .oldLayout = c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
            .newLayout = c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
            .srcAccessMask = c.VK_ACCESS_SHADER_READ_BIT,
            .dstAccessMask = c.VK_ACCESS_TRANSFER_WRITE_BIT,
        };
        c.vkCmdPipelineBarrier(command, c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, null, 0, null, 1, &barrier);
        c.vkCmdCopyBufferToImage(command, self.buffer.handle, image, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &.{
            .imageSubresource = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .baseArrayLayer = layer, .layerCount = 1 },
            .imageExtent = .{ .width = tiles.side, .height = tiles.side, .depth = 1 },
        });
        std.mem.swap(c.VkImageLayout, &barrier.oldLayout, &barrier.newLayout);
        std.mem.swap(c.VkAccessFlags, &barrier.srcAccessMask, &barrier.dstAccessMask);
        c.vkCmdPipelineBarrier(command, c.VK_PIPELINE_STAGE_TRANSFER_BIT, c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, null, 0, null, 1, &barrier);
    }
};
