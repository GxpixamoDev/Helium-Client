# Hydrogen performance fix

The experimental Hydrogen toggle previously forced `DepthTest::InShader` on every supported adapter. On Linux/Vulkan (including AMD RADV), this bypassed the normal hardware early-depth culling path and could severely reduce FPS.

Hydrogen now only selects shader-side depth testing on Metal. Vulkan retains the adapter's supported early-depth test. For explicit profiling only, `HORIZON_GPU_CULL=shader` still forces the shader path so it can be A/B tested.

This change is source-level and was not compiled in this packaging environment because Cargo is unavailable here. Build on the target machine and compare both renderer settings in the same scene.
