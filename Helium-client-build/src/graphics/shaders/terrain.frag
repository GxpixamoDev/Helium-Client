#version 450
layout(location=0) in vec2 uv;
layout(location=1) flat in uint material;
layout(location=2) in vec3 tint;
layout(location=0) out vec4 pixel;
layout(set=0,binding=0) uniform sampler2DArray banks[8];

vec4 sprite() {
    vec3 address = vec3(uv, float(material % 2048u));
    vec2 dx = dFdx(uv), dy = dFdy(uv);
    // Constant descriptor indices work on Vulkan 1.0 without descriptor indexing.
    switch (material / 2048u) {
        case 0u: return textureGrad(banks[0], address, dx, dy);
        case 1u: return textureGrad(banks[1], address, dx, dy);
        case 2u: return textureGrad(banks[2], address, dx, dy);
        case 3u: return textureGrad(banks[3], address, dx, dy);
        case 4u: return textureGrad(banks[4], address, dx, dy);
        case 5u: return textureGrad(banks[5], address, dx, dy);
        case 6u: return textureGrad(banks[6], address, dx, dy);
        default: return textureGrad(banks[7], address, dx, dy);
    }
}

void main() {
    pixel = sprite() * vec4(tint, 1);
}
