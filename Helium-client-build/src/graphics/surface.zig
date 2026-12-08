const std = @import("std");
const api = @import("device.zig");
const c = api.c;
const check = api.check;
const Device = api.Device;
const Pipeline = @import("pipeline.zig").Pipeline;
const Upload = @import("frame_upload.zig");
const Statistics = @import("statistics.zig").Statistics;
const Textures = @import("textures.zig").Textures;
const Camera = @import("pipeline.zig").Camera;

fn imageView(dev: Device, image: c.VkImage, format: c.VkFormat, aspect: c.VkImageAspectFlags) !c.VkImageView {
    var view: c.VkImageView = null;
    try check(c.vkCreateImageView(dev.handle, &.{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .image = image,
        .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
        .format = format,
        .subresourceRange = .{ .aspectMask = aspect, .levelCount = 1, .layerCount = 1 },
    }, null, &view));
    return view;
}

const Image = struct { handle: c.VkImage = null, view: c.VkImageView = null, framebuffer: c.VkFramebuffer = null, finished: c.VkSemaphore = null };

pub const Surface = struct {
    swap: c.VkSwapchainKHR = null,
    extent: c.VkExtent2D = .{},
    images: []Image = &.{},
    depth: c.VkImage = null,
    depth_memory: c.VkDeviceMemory = null,
    depth_view: c.VkImageView = null,
    pipeline: Pipeline = .{},
    atlas: *const Textures,
    staging: ?Upload.FrameUpload = null,
    capture: ?api.Buffer = null,
    bgra: bool = false,
    pool: c.VkCommandPool = null,
    command: c.VkCommandBuffer = null,
    acquire: c.VkSemaphore = null,
    fence: c.VkFence = null,

    pub fn init(a: std.mem.Allocator, dev: Device, width: u32, height: u32, textures: *const Textures, capture: bool) !Surface {
        var self = Surface{ .atlas = textures };
        errdefer self.deinit(a, dev);
        self.staging = try Upload.FrameUpload.init(dev);
        var caps: c.VkSurfaceCapabilitiesKHR = undefined;
        try check(c.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(dev.physical, dev.surface, &caps));
        self.extent = if (caps.currentExtent.width != std.math.maxInt(u32)) caps.currentExtent else .{
            .width = std.math.clamp(width, caps.minImageExtent.width, caps.maxImageExtent.width),
            .height = std.math.clamp(height, caps.minImageExtent.height, caps.maxImageExtent.height),
        };
        if (self.extent.width == 0 or self.extent.height == 0) return error.SurfaceMinimized;
        var count: u32 = 0;
        try check(c.vkGetPhysicalDeviceSurfaceFormatsKHR(dev.physical, dev.surface, &count, null));
        if (count == 0) return error.NoSurfaceFormat;
        const formats = try a.alloc(c.VkSurfaceFormatKHR, count);
        defer a.free(formats);
        try check(c.vkGetPhysicalDeviceSurfaceFormatsKHR(dev.physical, dev.surface, &count, formats.ptr));
        var format = formats[0];
        for (formats[0..count]) |f| {
            if (f.format == c.VK_FORMAT_B8G8R8A8_SRGB and f.colorSpace == c.VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
                format = f;
                break;
            }
        }
        if (format.format == c.VK_FORMAT_UNDEFINED) format.format = c.VK_FORMAT_B8G8R8A8_SRGB;
        if (capture) {
            if (caps.supportedUsageFlags & c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT == 0) return error.NoSurfaceReadback;
            for (formats[0..count]) |f| {
                if (f.format == c.VK_FORMAT_B8G8R8A8_UNORM or f.format == c.VK_FORMAT_R8G8B8A8_UNORM) {
                    format = f;
                    break;
                }
            } else return error.NoUnormReadbackFormat;
            self.bgra = format.format == c.VK_FORMAT_B8G8R8A8_UNORM;
            self.capture = try api.Buffer.init(dev, @as(usize, self.extent.width) * self.extent.height * 4, c.VK_BUFFER_USAGE_TRANSFER_DST_BIT);
        }
        var image_count = caps.minImageCount + 1;
        if (caps.maxImageCount != 0) image_count = @min(image_count, caps.maxImageCount);
        const alpha = caps.supportedCompositeAlpha & (~caps.supportedCompositeAlpha +% 1);
        try check(c.vkCreateSwapchainKHR(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
            .surface = dev.surface,
            .minImageCount = image_count,
            .imageFormat = format.format,
            .imageColorSpace = format.colorSpace,
            .imageExtent = self.extent,
            .imageArrayLayers = 1,
            .imageUsage = @as(u32, c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) | (if (capture) @as(u32, c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT) else 0),
            .imageSharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
            .preTransform = caps.currentTransform,
            .compositeAlpha = alpha,
            .presentMode = c.VK_PRESENT_MODE_FIFO_KHR,
            .clipped = 1,
        }, null, &self.swap));
        var depth_format: c.VkFormat = c.VK_FORMAT_UNDEFINED;
        for ([_]c.VkFormat{ c.VK_FORMAT_D32_SFLOAT, c.VK_FORMAT_D16_UNORM }) |f| {
            var props: c.VkFormatProperties = undefined;
            c.vkGetPhysicalDeviceFormatProperties(dev.physical, f, &props);
            if (props.optimalTilingFeatures & c.VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT != 0) {
                depth_format = f;
                break;
            }
        }
        if (depth_format == c.VK_FORMAT_UNDEFINED) return error.NoDepthFormat;
        self.pipeline = try Pipeline.init(dev.handle, format.format, depth_format, self.extent, textures.layout);
        try check(c.vkCreateImage(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
            .imageType = c.VK_IMAGE_TYPE_2D,
            .format = depth_format,
            .extent = .{ .width = self.extent.width, .height = self.extent.height, .depth = 1 },
            .mipLevels = 1,
            .arrayLayers = 1,
            .samples = c.VK_SAMPLE_COUNT_1_BIT,
            .tiling = c.VK_IMAGE_TILING_OPTIMAL,
            .usage = c.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,
            .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
        }, null, &self.depth));
        var req: c.VkMemoryRequirements = undefined;
        c.vkGetImageMemoryRequirements(dev.handle, self.depth, &req);
        self.depth_memory = try dev.allocate(req, c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        try check(c.vkBindImageMemory(dev.handle, self.depth, self.depth_memory, 0));
        self.depth_view = try imageView(dev, self.depth, depth_format, c.VK_IMAGE_ASPECT_DEPTH_BIT);
        try check(c.vkGetSwapchainImagesKHR(dev.handle, self.swap, &count, null));
        const images = try a.alloc(c.VkImage, count);
        defer a.free(images);
        try check(c.vkGetSwapchainImagesKHR(dev.handle, self.swap, &count, images.ptr));
        self.images = try a.alloc(Image, count);
        @memset(self.images, .{});
        const sem = c.VkSemaphoreCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO };
        for (images[0..count], self.images) |image, *entry| {
            entry.handle = image;
            entry.view = try imageView(dev, image, format.format, c.VK_IMAGE_ASPECT_COLOR_BIT);
            const attachments = [_]c.VkImageView{ entry.view, self.depth_view };
            try check(c.vkCreateFramebuffer(dev.handle, &.{
                .sType = c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
                .renderPass = self.pipeline.pass,
                .attachmentCount = 2,
                .pAttachments = &attachments,
                .width = self.extent.width,
                .height = self.extent.height,
                .layers = 1,
            }, null, &entry.framebuffer));
            try check(c.vkCreateSemaphore(dev.handle, &sem, null, &entry.finished));
        }
        try check(c.vkCreateCommandPool(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
            .queueFamilyIndex = dev.family,
        }, null, &self.pool));
        try check(c.vkAllocateCommandBuffers(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .commandPool = self.pool,
            .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
            .commandBufferCount = 1,
        }, &self.command));
        try check(c.vkCreateSemaphore(dev.handle, &sem, null, &self.acquire));
        try check(c.vkCreateFence(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            .flags = c.VK_FENCE_CREATE_SIGNALED_BIT,
        }, null, &self.fence));
        std.log.info("FIFO swapchain {d}x{d}, {d} images, color format {d}, depth format {d}", .{
            self.extent.width,
            self.extent.height,
            count,
            format.format,
            depth_format,
        });
        return self;
    }

    pub fn deinit(self: Surface, a: std.mem.Allocator, dev: Device) void {
        _ = c.vkDeviceWaitIdle(dev.handle);
        if (self.staging) |staging| staging.deinit(dev);
        if (self.capture) |buffer| buffer.deinit(dev);
        c.vkDestroyFence(dev.handle, self.fence, null);
        c.vkDestroySemaphore(dev.handle, self.acquire, null);
        c.vkDestroyCommandPool(dev.handle, self.pool, null);
        for (self.images) |item| {
            c.vkDestroyFramebuffer(dev.handle, item.framebuffer, null);
            c.vkDestroyImageView(dev.handle, item.view, null);
            c.vkDestroySemaphore(dev.handle, item.finished, null);
        }
        a.free(self.images);
        c.vkDestroyImageView(dev.handle, self.depth_view, null);
        c.vkDestroyImage(dev.handle, self.depth, null);
        c.vkFreeMemory(dev.handle, self.depth_memory, null);
        self.pipeline.deinit(dev.handle);
        c.vkDestroySwapchainKHR(dev.handle, self.swap, null);
    }

    pub const DrawResult = enum { presented, recreate, retry };
    pub fn draw(self: Surface, dev: Device, vertices: api.Buffer, indices: api.Buffer, count: u32, camera: Camera, update: ?Upload.Update, stats: *Statistics, timing: bool) !DrawResult {
        try check(c.vkWaitForFences(dev.handle, 1, &self.fence, 1, std.math.maxInt(u64)));
        try stats.collect(dev);
        var index: u32 = 0;
        const acquired = c.vkAcquireNextImageKHR(dev.handle, self.swap, 100 * std.time.ns_per_ms, self.acquire, null, &index);
        if (acquired == c.VK_ERROR_OUT_OF_DATE_KHR) return .recreate;
        if (acquired == c.VK_TIMEOUT or acquired == c.VK_NOT_READY) return .retry;
        if (acquired != c.VK_SUBOPTIMAL_KHR) try check(acquired);
        const image = self.images[index];
        var record_timer = if (timing) try std.time.Timer.start() else null;
        try check(c.vkResetCommandPool(dev.handle, self.pool, 0));
        try check(c.vkBeginCommandBuffer(self.command, &.{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
        }));
        if (stats.queries != null) {
            c.vkCmdResetQueryPool(self.command, stats.queries, 0, 2);
            c.vkCmdWriteTimestamp(self.command, c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, stats.queries, 0);
        }
        if (update) |item| try self.staging.?.record(self.command, self.atlas, item);
        const sky: [4]f32 = if (camera.first_person != 0) .{ 0.34, 0.59, 0.87, 1 } else .{ 0.095, 0.15, 0.205, 1 };
        const clear = [_]c.VkClearValue{ .{ .color = .{ .float32 = sky } }, .{ .depthStencil = .{ .depth = 0, .stencil = 0 } } };
        c.vkCmdBeginRenderPass(self.command, &.{
            .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
            .renderPass = self.pipeline.pass,
            .framebuffer = image.framebuffer,
            .renderArea = .{ .extent = self.extent },
            .clearValueCount = 2,
            .pClearValues = &clear,
        }, c.VK_SUBPASS_CONTENTS_INLINE);
        c.vkCmdBindPipeline(self.command, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.pipeline.handle);
        const offset: c.VkDeviceSize = 0;
        c.vkCmdBindVertexBuffers(self.command, 0, 1, &vertices.handle, &offset);
        c.vkCmdBindIndexBuffer(self.command, indices.handle, 0, c.VK_INDEX_TYPE_UINT32);
        c.vkCmdPushConstants(self.command, self.pipeline.layout, c.VK_SHADER_STAGE_VERTEX_BIT, 0, @sizeOf(Camera), &camera);
        c.vkCmdBindDescriptorSets(self.command, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.pipeline.layout, 0, 1, &self.atlas.set, 0, null);
        c.vkCmdDrawIndexed(self.command, count, 1, 0, 0, 0);
        if (camera.first_person != 0) @import("hud.zig").draw(self.command, self.extent, camera.selected);
        c.vkCmdEndRenderPass(self.command);
        if (self.capture) |buffer| @import("readback.zig").record(self.command, image.handle, self.extent, buffer.handle);
        if (stats.queries != null) c.vkCmdWriteTimestamp(self.command, c.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, stats.queries, 1);
        try check(c.vkEndCommandBuffer(self.command));
        const record_ns = if (record_timer) |*timer| timer.read() else 0;
        const stage: c.VkPipelineStageFlags = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        try check(c.vkResetFences(dev.handle, 1, &self.fence));
        try check(c.vkQueueSubmit(dev.queue, 1, &.{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = &self.acquire,
            .pWaitDstStageMask = &stage,
            .commandBufferCount = 1,
            .pCommandBuffers = &self.command,
            .signalSemaphoreCount = 1,
            .pSignalSemaphores = &image.finished,
        }, self.fence));
        stats.pending = stats.queries != null;
        stats.draws += 1;
        stats.triangles += count / 3;
        stats.cpu_record_ns += record_ns;
        if (update != null) stats.upload_bytes += @sizeOf(@import("tiles.zig").Tile);
        const presented = c.vkQueuePresentKHR(dev.queue, &.{
            .sType = c.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = &image.finished,
            .swapchainCount = 1,
            .pSwapchains = &self.swap,
            .pImageIndices = &index,
        });
        if (presented == c.VK_ERROR_OUT_OF_DATE_KHR or presented == c.VK_SUBOPTIMAL_KHR) return .recreate;
        try check(presented);
        return if (acquired == c.VK_SUBOPTIMAL_KHR) .recreate else .presented;
    }
};
