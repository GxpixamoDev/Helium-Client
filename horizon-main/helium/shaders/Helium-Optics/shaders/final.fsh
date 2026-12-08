#version 120
#define SATURATION 1.15 // [0.0 0.5 0.75 1.0 1.15 1.3 1.5]
#define MOTION_STRENGTH 0.0 // [0.0 0.2 0.4 0.6 0.8]
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
varying vec2 uv;
void main() {
    vec3 color = texture2D(colortex0, uv).rgb;
    if (MOTION_STRENGTH > 0.0) {
        float depth = texture2D(depthtex0, uv).r;
        vec4 view = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
        vec4 world = gbufferModelViewInverse * (view / view.w);
        vec3 shift = cameraPosition - previousCameraPosition;
        vec4 prev = gbufferPreviousProjection * gbufferPreviousModelView * vec4(world.xyz + shift, 1.0);
        if (prev.w > 0.001 && dot(shift,shift) < 64.0 && depth > 0.5) {
            vec2 motion = uv - (prev.xy / prev.w * 0.5 + 0.5);
            motion *= min(1.0, 0.035 / max(length(motion), 0.00001)) * MOTION_STRENGTH;
            float weights = 1.0;
            for (int i = 1; i <= 4; ++i) {
                vec2 at = clamp(uv - motion * float(i) / 4.0, vec2(0.001), vec2(0.999));
                float weight = 1.0 - smoothstep(0.0002,0.003,abs(texture2D(depthtex0,at).r-depth));
                color += texture2D(colortex0,at).rgb * weight;
                weights += weight;
            }
            color /= weights;
        }
    }
    float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
    gl_FragColor = vec4(mix(vec3(luma), color, SATURATION), 1.0);
}
