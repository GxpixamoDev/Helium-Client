#version 450
layout(location=0) in vec3 position;
layout(location=1) in uvec2 packedUV;
layout(location=2) in uint layer;
layout(location=3) in vec4 color;
layout(location=4) in uvec2 light;
layout(location=0) out vec2 uv;
layout(location=1) flat out uint material;
layout(location=2) out vec3 tint;
layout(push_constant) uniform Camera { float yaw; float aspect; float scale; uint firstPerson; vec3 eye; float pitch; } camera;
void main() {
    vec3 p = position - vec3(8, 2.8, 8);
    float c = cos(camera.yaw), s = sin(camera.yaw);
    float across = c*p.x - s*p.z, towards = s*p.x + c*p.z;
    float up = 0.84*p.y - 0.54*towards;
    float nearAxis = 0.54*p.y + 0.84*towards;
    gl_Position = vec4(across*camera.scale/camera.aspect, -up*camera.scale, 0.5+nearAxis/48.0, 1);
    if (camera.firstPerson != 0u) {
        vec3 rel = position - camera.eye;
        float horizontal = rel.x*s - rel.z*c;
        float forward = horizontal*cos(camera.pitch) + rel.y*sin(camera.pitch);
        float vertical = rel.y*cos(camera.pitch) - horizontal*sin(camera.pitch);
        float right = rel.x*c + rel.z*s;
        gl_Position = vec4(right*1.37/camera.aspect, -vertical*1.37, 0.05, forward);
    }
    uv = vec2(packedUV) / (((layer & 0x4000u)!=0u) ? 32.0 : 32768.0);
    material = layer & 0x3fffu;
    tint = color.rgb * (0.22 + 0.78*float(max(light.x,light.y))/240.0);
}
