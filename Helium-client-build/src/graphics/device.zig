const std = @import("std");
pub const c = @cImport({
    @cInclude("vulkan/vulkan.h");
    @cDefine("SDL_MAIN_HANDLED", "1");
    @cInclude("SDL3/SDL.h");
    @cInclude("SDL3/SDL_main.h");
    @cInclude("SDL3/SDL_vulkan.h");
});

pub fn check(result: c.VkResult) !void {
    if (result != c.VK_SUCCESS) {
        std.log.err("Vulkan result {d}", .{result});
        return error.VulkanFailure;
    }
}

pub fn sdl(ok: bool) !void {
    if (!ok) {
        std.log.err("SDL: {s}", .{c.SDL_GetError()});
        return error.SdlFailure;
    }
}

pub const Device = struct {
    instance: c.VkInstance = null,
    surface: c.VkSurfaceKHR = null,
    physical: c.VkPhysicalDevice = null,
    handle: c.VkDevice = null,
    queue: c.VkQueue = null,
    family: u32 = 0,
    timestamp_bits: u32 = 0,
    timestamp_period: f64 = 0,

    pub fn init(a: std.mem.Allocator, window: *c.SDL_Window) !Device {
        var dev = Device{};
        errdefer dev.deinit();
        var count: u32 = 0;
        const extensions = c.SDL_Vulkan_GetInstanceExtensions(&count);
        try sdl(extensions != null);
        const app = c.VkApplicationInfo{
            .sType = c.VK_STRUCTURE_TYPE_APPLICATION_INFO,
            .pApplicationName = "Helium Engine",
            .apiVersion = c.VK_API_VERSION_1_0,
        };
        try check(c.vkCreateInstance(&.{
            .sType = c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
            .pApplicationInfo = &app,
            .enabledExtensionCount = count,
            .ppEnabledExtensionNames = extensions,
        }, null, &dev.instance));
        try sdl(c.SDL_Vulkan_CreateSurface(window, dev.instance, null, &dev.surface));
        try check(c.vkEnumeratePhysicalDevices(dev.instance, &count, null));
        const devices = try a.alloc(c.VkPhysicalDevice, count);
        defer a.free(devices);
        try check(c.vkEnumeratePhysicalDevices(dev.instance, &count, devices.ptr));
        var best: u8 = 0;
        for (devices[0..count]) |gpu| {
            var families: u32 = 0;
            c.vkGetPhysicalDeviceQueueFamilyProperties(gpu, &families, null);
            const queues = try a.alloc(c.VkQueueFamilyProperties, families);
            defer a.free(queues);
            c.vkGetPhysicalDeviceQueueFamilyProperties(gpu, &families, queues.ptr);
            var n: u32 = 0;
            try check(c.vkEnumerateDeviceExtensionProperties(gpu, null, &n, null));
            const exts = try a.alloc(c.VkExtensionProperties, n);
            defer a.free(exts);
            try check(c.vkEnumerateDeviceExtensionProperties(gpu, null, &n, exts.ptr));
            for (exts[0..n]) |ext| {
                if (std.mem.eql(u8, std.mem.sliceTo(&ext.extensionName, 0), "VK_KHR_swapchain")) break;
            } else continue;
            var props: c.VkPhysicalDeviceProperties = undefined;
            c.vkGetPhysicalDeviceProperties(gpu, &props);
            const score: u8 = if (props.deviceType == c.VK_PHYSICAL_DEVICE_TYPE_CPU) 1 else 2;
            if (score <= best) continue;
            for (queues[0..families], 0..) |q, i| {
                var present: c.VkBool32 = 0;
                try check(c.vkGetPhysicalDeviceSurfaceSupportKHR(gpu, @intCast(i), dev.surface, &present));
                if ((q.queueFlags & c.VK_QUEUE_GRAPHICS_BIT) != 0 and present != 0) {
                    dev.physical = gpu;
                    dev.family = @intCast(i);
                    dev.timestamp_bits = q.timestampValidBits;
                    best = score;
                    break;
                }
            }
        }
        if (best == 0) return error.NoPresentableGraphicsDevice;
        var props: c.VkPhysicalDeviceProperties = undefined;
        var features: c.VkPhysicalDeviceFeatures = undefined;
        c.vkGetPhysicalDeviceProperties(dev.physical, &props);
        c.vkGetPhysicalDeviceFeatures(dev.physical, &features);
        dev.timestamp_period = props.limits.timestampPeriod;
        std.log.info("{s} ({x:0>4}:{x:0>4}), Vulkan {d}.{d}.{d}, graphics/present family {d}, array layers {d}, multiDrawIndirect={}, drawIndirectFirstInstance={}", .{
            std.mem.sliceTo(&props.deviceName, 0),
            props.vendorID,
            props.deviceID,
            props.apiVersion >> 22,
            (props.apiVersion >> 12) & 1023,
            props.apiVersion & 4095,
            dev.family,
            props.limits.maxImageArrayLayers,
            features.multiDrawIndirect != 0,
            features.drawIndirectFirstInstance != 0,
        });
        const priority: f32 = 1;
        const queue = c.VkDeviceQueueCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
            .queueFamilyIndex = dev.family,
            .queueCount = 1,
            .pQueuePriorities = &priority,
        };
        const exts = [_][*:0]const u8{"VK_KHR_swapchain"};
        try check(c.vkCreateDevice(dev.physical, &.{
            .sType = c.VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
            .queueCreateInfoCount = 1,
            .pQueueCreateInfos = &queue,
            .enabledExtensionCount = 1,
            .ppEnabledExtensionNames = &exts,
        }, null, &dev.handle));
        c.vkGetDeviceQueue(dev.handle, dev.family, 0, &dev.queue);
        return dev;
    }

    pub fn deinit(self: Device) void {
        if (self.handle != null) c.vkDestroyDevice(self.handle, null);
        if (self.surface != null) c.SDL_Vulkan_DestroySurface(self.instance, self.surface, null);
        if (self.instance != null) c.vkDestroyInstance(self.instance, null);
    }

    pub fn allocate(self: Device, req: c.VkMemoryRequirements, flags: c.VkMemoryPropertyFlags) !c.VkDeviceMemory {
        var props: c.VkPhysicalDeviceMemoryProperties = undefined;
        c.vkGetPhysicalDeviceMemoryProperties(self.physical, &props);
        for (props.memoryTypes[0..props.memoryTypeCount], 0..) |m, i| {
            if (req.memoryTypeBits & (@as(u32, 1) << @intCast(i)) == 0 or m.propertyFlags & flags != flags) continue;
            var memory: c.VkDeviceMemory = null;
            try check(c.vkAllocateMemory(self.handle, &.{
                .sType = c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                .allocationSize = req.size,
                .memoryTypeIndex = @intCast(i),
            }, null, &memory));
            return memory;
        }
        return error.NoCompatibleMemoryType;
    }
};

pub const Buffer = struct {
    handle: c.VkBuffer = null,
    memory: c.VkDeviceMemory = null,

    pub fn upload(dev: Device, bytes: []const u8, usage: c.VkBufferUsageFlags) !Buffer {
        const buf = try init(dev, bytes.len, usage);
        errdefer buf.deinit(dev);
        var data: ?*anyopaque = null;
        try check(c.vkMapMemory(dev.handle, buf.memory, 0, bytes.len, 0, &data));
        @memcpy(@as([*]u8, @ptrCast(data.?))[0..bytes.len], bytes);
        c.vkUnmapMemory(dev.handle, buf.memory);
        return buf;
    }

    pub fn init(dev: Device, size: usize, usage: c.VkBufferUsageFlags) !Buffer {
        var buf = Buffer{};
        errdefer buf.deinit(dev);
        try check(c.vkCreateBuffer(dev.handle, &.{
            .sType = c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
            .size = size,
            .usage = usage,
            .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
        }, null, &buf.handle));
        var req: c.VkMemoryRequirements = undefined;
        c.vkGetBufferMemoryRequirements(dev.handle, buf.handle, &req);
        buf.memory = try dev.allocate(req, c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
        try check(c.vkBindBufferMemory(dev.handle, buf.handle, buf.memory, 0));
        return buf;
    }

    pub fn deinit(self: Buffer, dev: Device) void {
        c.vkDestroyBuffer(dev.handle, self.handle, null);
        c.vkFreeMemory(dev.handle, self.memory, null);
    }
};
