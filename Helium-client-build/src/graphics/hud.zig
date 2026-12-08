const c = @import("device.zig").c;

fn rect(cmd: c.VkCommandBuffer, x: i32, y: i32, width: u32, height: u32, color: [4]f32) void {
    const att = c.VkClearAttachment{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .clearValue = .{ .color = .{ .float32 = color } } };
    const r = c.VkClearRect{ .rect = .{ .offset = .{ .x = x, .y = y }, .extent = .{ .width = width, .height = height } }, .layerCount = 1 };
    c.vkCmdClearAttachments(cmd, 1, &att, 1, &r);
}

pub fn draw(cmd: c.VkCommandBuffer, extent: c.VkExtent2D, selected: u32) void {
    if (extent.width < 160 or extent.height < 100) return;
    const cx: i32 = @intCast(extent.width / 2);
    const cy: i32 = @intCast(extent.height / 2);
    const bottom: i32 = @as(i32, @intCast(extent.height)) - 12;
    const dark = [4]f32{ 0.04, 0.04, 0.04, 1 };
    const white = [4]f32{ 0.96, 0.98, 1, 1 };
    rect(cmd, cx - 6, cy - 1, 13, 3, dark);
    rect(cmd, cx - 1, cy - 6, 3, 13, dark);
    rect(cmd, cx - 5, cy, 11, 1, white);
    rect(cmd, cx, cy - 5, 1, 11, white);
    if (selected == 0) return;
    const colors = [5][4]f32{ .{ 0.14, 0.38, 0.06, 1 }, .{ 0.26, 0.13, 0.05, 1 }, .{ 0.36, 0.4, 0.30, 1 }, .{ 0.18, 0.09, 0.04, 1 }, .{ 0.07, 0.26, 0.05, 1 } };
    for (colors, 0..) |color, i| {
        const x = cx - 60 + 24 * @as(i32, @intCast(i));
        rect(cmd, x, bottom - 23, 23, 23, if (i + 1 == selected) white else dark);
        rect(cmd, x + 3, bottom - 20, 17, 17, color);
    }
}
