const api = @import("device.zig");
const c = api.c;

// The render pass has already transitioned this image to PRESENT_SRC_KHR.
pub fn record(command: c.VkCommandBuffer, image: c.VkImage, extent: c.VkExtent2D, buffer: c.VkBuffer) void {
    var barrier = c.VkImageMemoryBarrier{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .image = image,
        .subresourceRange = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .levelCount = 1, .layerCount = 1 },
        .srcQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
        .srcAccessMask = c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
        .dstAccessMask = c.VK_ACCESS_TRANSFER_READ_BIT,
        .oldLayout = c.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
        .newLayout = c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
    };
    c.vkCmdPipelineBarrier(command, c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, null, 0, null, 1, &barrier);
    c.vkCmdCopyImageToBuffer(command, image, c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, buffer, 1, &.{
        .imageSubresource = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .layerCount = 1 },
        .imageExtent = .{ .width = extent.width, .height = extent.height, .depth = 1 },
    });
    const host = c.VkMemoryBarrier{ .sType = c.VK_STRUCTURE_TYPE_MEMORY_BARRIER, .srcAccessMask = c.VK_ACCESS_TRANSFER_WRITE_BIT, .dstAccessMask = c.VK_ACCESS_HOST_READ_BIT };
    barrier.srcAccessMask = c.VK_ACCESS_TRANSFER_READ_BIT;
    barrier.dstAccessMask = 0;
    barrier.oldLayout = c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    barrier.newLayout = c.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
    c.vkCmdPipelineBarrier(command, c.VK_PIPELINE_STAGE_TRANSFER_BIT, c.VK_PIPELINE_STAGE_HOST_BIT | c.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 1, &host, 0, null, 1, &barrier);
}
