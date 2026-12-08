const std = @import("std");
const api = @import("device.zig");
const c = api.c;
const Vertex = @import("terrain.zig").Vertex;

pub const Camera = extern struct { yaw: f32 = 0.66, aspect: f32 = 1, scale: f32 = 0.103, first_person: u32 = 0, eye: [3]f32 = .{ 0, 0, 0 }, pitch: f32 = 0, selected: u32 = 1 };

fn shader(device: c.VkDevice, comptime file: []const u8) !c.VkShaderModule {
    const bytes align(4) = @embedFile(file).*;
    var module: c.VkShaderModule = null;
    try api.check(c.vkCreateShaderModule(device, &.{
        .sType = c.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
        .codeSize = bytes.len,
        .pCode = @ptrCast(&bytes),
    }, null, &module));
    return module;
}

pub const Pipeline = struct {
    pass: c.VkRenderPass = null,
    layout: c.VkPipelineLayout = null,
    handle: c.VkPipeline = null,

    pub fn init(device: c.VkDevice, format: c.VkFormat, depth: c.VkFormat, extent: c.VkExtent2D, textures: c.VkDescriptorSetLayout) !Pipeline {
        var result = Pipeline{};
        errdefer result.deinit(device);
        const attachments = [_]c.VkAttachmentDescription{
            .{
                .format = format,
                .samples = c.VK_SAMPLE_COUNT_1_BIT,
                .loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR,
                .storeOp = c.VK_ATTACHMENT_STORE_OP_STORE,
                .stencilLoadOp = c.VK_ATTACHMENT_LOAD_OP_DONT_CARE,
                .stencilStoreOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
                .finalLayout = c.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
            },
            .{
                .format = depth,
                .samples = c.VK_SAMPLE_COUNT_1_BIT,
                .loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR,
                .storeOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
                .stencilLoadOp = c.VK_ATTACHMENT_LOAD_OP_DONT_CARE,
                .stencilStoreOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
                .finalLayout = c.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
            },
        };
        const color_ref = c.VkAttachmentReference{ .attachment = 0, .layout = c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL };
        const depth_ref = c.VkAttachmentReference{ .attachment = 1, .layout = c.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL };
        const subpass = c.VkSubpassDescription{
            .pipelineBindPoint = c.VK_PIPELINE_BIND_POINT_GRAPHICS,
            .colorAttachmentCount = 1,
            .pColorAttachments = &color_ref,
            .pDepthStencilAttachment = &depth_ref,
        };
        const stages = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | c.VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | c.VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT;
        const dependency = c.VkSubpassDependency{
            .srcSubpass = c.VK_SUBPASS_EXTERNAL,
            .dstSubpass = 0,
            .srcStageMask = stages,
            .dstStageMask = stages,
            .dstAccessMask = c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | c.VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT,
        };
        try api.check(c.vkCreateRenderPass(device, &.{
            .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
            .attachmentCount = 2,
            .pAttachments = &attachments,
            .subpassCount = 1,
            .pSubpasses = &subpass,
            .dependencyCount = 1,
            .pDependencies = &dependency,
        }, null, &result.pass));
        const push = c.VkPushConstantRange{ .stageFlags = c.VK_SHADER_STAGE_VERTEX_BIT, .size = @sizeOf(Camera) };
        try api.check(c.vkCreatePipelineLayout(device, &.{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
            .setLayoutCount = 1,
            .pSetLayouts = &textures,
            .pushConstantRangeCount = 1,
            .pPushConstantRanges = &push,
        }, null, &result.layout));
        const vert = try shader(device, "shaders/terrain.vert.spv");
        defer c.vkDestroyShaderModule(device, vert, null);
        const frag = try shader(device, "shaders/terrain.frag.spv");
        defer c.vkDestroyShaderModule(device, frag, null);
        const shaders = [_]c.VkPipelineShaderStageCreateInfo{
            .{
                .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                .stage = c.VK_SHADER_STAGE_VERTEX_BIT,
                .module = vert,
                .pName = "main",
            },
            .{
                .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                .stage = c.VK_SHADER_STAGE_FRAGMENT_BIT,
                .module = frag,
                .pName = "main",
            },
        };
        const binding = c.VkVertexInputBindingDescription{ .stride = @sizeOf(Vertex), .inputRate = c.VK_VERTEX_INPUT_RATE_VERTEX };
        const attrs = [_]c.VkVertexInputAttributeDescription{
            .{ .location = 0, .format = c.VK_FORMAT_R32G32B32_SFLOAT, .offset = @offsetOf(Vertex, "position") },
            .{ .location = 1, .format = c.VK_FORMAT_R16G16_UINT, .offset = @offsetOf(Vertex, "uv") },
            .{ .location = 2, .format = c.VK_FORMAT_R16_UINT, .offset = @offsetOf(Vertex, "layer") },
            .{ .location = 4, .format = c.VK_FORMAT_R8G8_UINT, .offset = @offsetOf(Vertex, "light") },
            .{ .location = 3, .format = c.VK_FORMAT_R8G8B8A8_UNORM, .offset = @offsetOf(Vertex, "color") },
        };
        const input = c.VkPipelineVertexInputStateCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
            .vertexBindingDescriptionCount = 1,
            .pVertexBindingDescriptions = &binding,
            .vertexAttributeDescriptionCount = attrs.len,
            .pVertexAttributeDescriptions = &attrs,
        };
        const assembly = c.VkPipelineInputAssemblyStateCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
            .topology = c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
        };
        const viewport = c.VkViewport{ .width = @floatFromInt(extent.width), .height = @floatFromInt(extent.height), .maxDepth = 1 };
        const scissor = c.VkRect2D{ .extent = extent };
        const view = c.VkPipelineViewportStateCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
            .viewportCount = 1,
            .pViewports = &viewport,
            .scissorCount = 1,
            .pScissors = &scissor,
        };
        const raster = c.VkPipelineRasterizationStateCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
            .polygonMode = c.VK_POLYGON_MODE_FILL,
            .cullMode = c.VK_CULL_MODE_BACK_BIT,
            .frontFace = c.VK_FRONT_FACE_COUNTER_CLOCKWISE,
            .lineWidth = 1,
        };
        const msaa = c.VkPipelineMultisampleStateCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
            .rasterizationSamples = c.VK_SAMPLE_COUNT_1_BIT,
        };
        const z = c.VkPipelineDepthStencilStateCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
            .depthTestEnable = 1,
            .depthWriteEnable = 1,
            .depthCompareOp = c.VK_COMPARE_OP_GREATER,
        };
        const blend_attachment = c.VkPipelineColorBlendAttachmentState{ .colorWriteMask = 0xf };
        const blend = c.VkPipelineColorBlendStateCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
            .attachmentCount = 1,
            .pAttachments = &blend_attachment,
        };
        const info = c.VkGraphicsPipelineCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
            .stageCount = 2,
            .pStages = &shaders,
            .pVertexInputState = &input,
            .pInputAssemblyState = &assembly,
            .pViewportState = &view,
            .pRasterizationState = &raster,
            .pMultisampleState = &msaa,
            .pDepthStencilState = &z,
            .pColorBlendState = &blend,
            .layout = result.layout,
            .renderPass = result.pass,
        };
        try api.check(c.vkCreateGraphicsPipelines(device, null, 1, &info, null, &result.handle));
        return result;
    }

    pub fn deinit(self: Pipeline, device: c.VkDevice) void {
        c.vkDestroyPipeline(device, self.handle, null);
        c.vkDestroyPipelineLayout(device, self.layout, null);
        c.vkDestroyRenderPass(device, self.pass, null);
    }
};
