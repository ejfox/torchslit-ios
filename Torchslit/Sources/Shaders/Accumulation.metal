#include <metal_stdlib>
using namespace metal;

// Max blend - brightest pixel wins (light trails)
kernel void accumulateMax(
    texture2d<float, access::read> input [[texture(0)]],
    texture2d<float, access::read_write> accumulator [[texture(1)]],
    constant uint &frameCount [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= input.get_width() || gid.y >= input.get_height()) {
        return;
    }

    float4 inputColor = input.read(gid);
    float4 accColor = accumulator.read(gid);

    // Take maximum of each channel
    float4 result = max(inputColor, accColor);

    accumulator.write(result, gid);
}

// Additive blend - pixels add together (classic long exposure)
kernel void accumulateAdd(
    texture2d<float, access::read> input [[texture(0)]],
    texture2d<float, access::read_write> accumulator [[texture(1)]],
    constant uint &frameCount [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= input.get_width() || gid.y >= input.get_height()) {
        return;
    }

    float4 inputColor = input.read(gid);
    float4 accColor = accumulator.read(gid);

    // Add with scaling to prevent blowout
    float scale = 1.0 / float(frameCount + 1);
    float4 result = accColor + inputColor * scale;

    // Soft clamp to prevent harsh clipping
    result = result / (result + 1.0); // Reinhard tone mapping

    accumulator.write(result, gid);
}

// Average blend - running average (smooth water, traffic)
kernel void accumulateAverage(
    texture2d<float, access::read> input [[texture(0)]],
    texture2d<float, access::read_write> accumulator [[texture(1)]],
    constant uint &frameCount [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= input.get_width() || gid.y >= input.get_height()) {
        return;
    }

    float4 inputColor = input.read(gid);
    float4 accColor = accumulator.read(gid);

    // Running average: new_avg = old_avg + (new_value - old_avg) / count
    float count = float(frameCount + 1);
    float4 result = accColor + (inputColor - accColor) / count;

    accumulator.write(result, gid);
}

// Screen blend - like additive but with highlight preservation
kernel void accumulateScreen(
    texture2d<float, access::read> input [[texture(0)]],
    texture2d<float, access::read_write> accumulator [[texture(1)]],
    constant uint &frameCount [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= input.get_width() || gid.y >= input.get_height()) {
        return;
    }

    float4 inputColor = input.read(gid);
    float4 accColor = accumulator.read(gid);

    // Screen blend: 1 - (1 - a) * (1 - b)
    float4 result = 1.0 - (1.0 - accColor) * (1.0 - inputColor * 0.1);

    accumulator.write(result, gid);
}
