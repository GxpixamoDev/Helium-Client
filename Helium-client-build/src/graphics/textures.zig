const std = @import("std");
const api = @import("device.zig");
const tiles = @import("tiles.zig");
const c = api.c;
const check = api.check;
const Device = api.Device;

const Bank = struct {
    image: c.VkImage = null,
    memory: c.VkDeviceMemory = null,
    view: c.VkImageView = null,
};

pub const Textures = struct {
    sprite_count: usize,
    banks: [tiles.bank_count]Bank = [_]Bank{.{}} ** tiles.bank_count,
    sampler: c.VkSampler = null,
    layout: c.VkDescriptorSetLayout = null,
    pool: c.VkDescriptorPool = null,
    set: c.VkDescriptorSet = null,

    pub fn init(dev: Device, pixels: []const tiles.Tile) !Textures {
        if (pixels.len == 0 or pixels.len > tiles.capacity) return error.InvalidSpriteCount;
        var self = Textures{ .sprite_count = pixels.len };
        errdefer self.deinit(dev);
        var props: c.VkPhysicalDeviceProperties = undefined;
        c.vkGetPhysicalDeviceProperties(dev.physical, &props);
        if (@min(pixels.len, tiles.bank_size) > props.limits.maxImageArrayLayers) return error.InsufficientArrayLayers;
        const staging = try api.Buffer.upload(dev, std.mem.sliceAsBytes(pixels), c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
        defer staging.deinit(dev);
        var pool: c.VkCommandPool = null;
        try check(c.vkCreateCommandPool(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
            .flags = c.VK_COMMAND_POOL_CREATE_TRANSIENT_BIT,
            .queueFamilyIndex = dev.family,
        }, null, &pool));
        defer c.vkDestroyCommandPool(dev.handle, pool, null);
        var command: c.VkCommandBuffer = null;
        try check(c.vkAllocateCommandBuffers(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .commandPool = pool,
            .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
            .commandBufferCount = 1,
        }, &command));
        try check(c.vkBeginCommandBuffer(command, &.{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
        }));
        var start: usize = 0;
        while (start < pixels.len) : (start += tiles.bank_size) {
            const layers: u32 = @intCast(@min(tiles.bank_size, pixels.len - start));
            const bank = &self.banks[start / tiles.bank_size];
            try check(c.vkCreateImage(dev.handle, &.{
                .sType = c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
                .imageType = c.VK_IMAGE_TYPE_2D,
                .format = c.VK_FORMAT_R8G8B8A8_UNORM,
                .extent = .{ .width = tiles.side, .height = tiles.side, .depth = 1 },
                .mipLevels = 1,
                .arrayLayers = layers,
                .samples = c.VK_SAMPLE_COUNT_1_BIT,
                .tiling = c.VK_IMAGE_TILING_OPTIMAL,
                .usage = c.VK_IMAGE_USAGE_TRANSFER_DST_BIT | c.VK_IMAGE_USAGE_SAMPLED_BIT,
                .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
            }, null, &bank.image));
            var req: c.VkMemoryRequirements = undefined;
            c.vkGetImageMemoryRequirements(dev.handle, bank.image, &req);
            bank.memory = try dev.allocate(req, c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
            try check(c.vkBindImageMemory(dev.handle, bank.image, bank.memory, 0));
            const range = c.VkImageSubresourceRange{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .levelCount = 1, .layerCount = layers };
            try check(c.vkCreateImageView(dev.handle, &.{
                .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
                .image = bank.image,
                .viewType = c.VK_IMAGE_VIEW_TYPE_2D_ARRAY,
                .format = c.VK_FORMAT_R8G8B8A8_UNORM,
                .subresourceRange = range,
            }, null, &bank.view));
            var barrier = c.VkImageMemoryBarrier{
                .sType = c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
                .oldLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
                .newLayout = c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                .dstAccessMask = c.VK_ACCESS_TRANSFER_WRITE_BIT,
                .image = bank.image,
                .subresourceRange = range,
                .srcQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
                .dstQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
            };
            c.vkCmdPipelineBarrier(command, c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, null, 0, null, 1, &barrier);
            c.vkCmdCopyBufferToImage(command, staging.handle, bank.image, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &.{
                .bufferOffset = start * @sizeOf(tiles.Tile),
                .imageSubresource = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .layerCount = layers },
                .imageExtent = .{ .width = tiles.side, .height = tiles.side, .depth = 1 },
            });
            barrier.oldLayout = barrier.newLayout;
            barrier.newLayout = c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
            barrier.srcAccessMask = c.VK_ACCESS_TRANSFER_WRITE_BIT;
            barrier.dstAccessMask = c.VK_ACCESS_SHADER_READ_BIT;
            c.vkCmdPipelineBarrier(command, c.VK_PIPELINE_STAGE_TRANSFER_BIT, c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, null, 0, null, 1, &barrier);
        }
        try check(c.vkEndCommandBuffer(command));
        try check(c.vkQueueSubmit(dev.queue, 1, &.{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO,
            .commandBufferCount = 1,
            .pCommandBuffers = &command,
        }, null));
        // One synchronous startup upload; staging and the command pool can now be freed.
        try check(c.vkQueueWaitIdle(dev.queue));
        try check(c.vkCreateSampler(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
            .magFilter = c.VK_FILTER_NEAREST,
            .minFilter = c.VK_FILTER_NEAREST,
            .mipmapMode = c.VK_SAMPLER_MIPMAP_MODE_NEAREST,
            .addressModeU = c.VK_SAMPLER_ADDRESS_MODE_REPEAT,
            .addressModeV = c.VK_SAMPLER_ADDRESS_MODE_REPEAT,
            .addressModeW = c.VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        }, null, &self.sampler));
        const binding = c.VkDescriptorSetLayoutBinding{
            .binding = 0,
            .descriptorType = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
            .descriptorCount = tiles.bank_count,
            .stageFlags = c.VK_SHADER_STAGE_FRAGMENT_BIT,
        };
        try check(c.vkCreateDescriptorSetLayout(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
            .bindingCount = 1,
            .pBindings = &binding,
        }, null, &self.layout));
        const size = c.VkDescriptorPoolSize{ .type = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .descriptorCount = tiles.bank_count };
        try check(c.vkCreateDescriptorPool(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
            .maxSets = 1,
            .poolSizeCount = 1,
            .pPoolSizes = &size,
        }, null, &self.pool));
        try check(c.vkAllocateDescriptorSets(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
            .descriptorPool = self.pool,
            .descriptorSetCount = 1,
            .pSetLayouts = &self.layout,
        }, &self.set));
        var images: [tiles.bank_count]c.VkDescriptorImageInfo = undefined;
        for (self.banks, &images) |bank, *info| info.* = .{
            .sampler = self.sampler,
            .imageView = bank.view orelse self.banks[0].view,
            .imageLayout = c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
        };
        c.vkUpdateDescriptorSets(dev.handle, 1, &.{
            .sType = c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
            .dstSet = self.set,
            .descriptorCount = tiles.bank_count,
            .descriptorType = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
            .pImageInfo = &images,
        }, 0, null);
        return self;
    }

    pub fn deinit(self: Textures, dev: Device) void {
        c.vkDestroyDescriptorPool(dev.handle, self.pool, null);
        c.vkDestroyDescriptorSetLayout(dev.handle, self.layout, null);
        c.vkDestroySampler(dev.handle, self.sampler, null);
        for (self.banks) |bank| {
            c.vkDestroyImageView(dev.handle, bank.view, null);
            c.vkDestroyImage(dev.handle, bank.image, null);
            c.vkFreeMemory(dev.handle, bank.memory, null);
        }
    }
};
