/// Metal shaders for the map view, compiled at runtime with `MTLDevice.makeLibrary(source:)`.
/// Keeping them in source form means the project builds without Xcode's optional Metal toolchain
/// component. Layouts must match `MapRenderer.Uniforms` / `MapRenderer.LineVertex`.
enum MapShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4x4 viewProjection;   // render space -> clip
        float4x4 worldToRender;    // ORB-SLAM3 world -> y-up render space
        float4 up;                 // world-space up (xyz)
        float2 heightRange;        // min/max height along `up` for the colour ramp
        float pointSize;
        float time;
    };

    struct PointOut {
        float4 position [[position]];
        float pointSize [[point_size]];
        float4 color;
    };

    struct LineVertex {
        packed_float3 position;
        packed_float4 color;
    };

    struct LineOut {
        float4 position [[position]];
        float4 color;
    };

    // mint (floor) -> lavender -> strawberry milk (ceiling)
    static float3 pastel(float t) {
        const float3 mint = float3(0.56, 0.93, 0.80);
        const float3 lavender = float3(0.78, 0.68, 1.00);
        const float3 pink = float3(1.00, 0.64, 0.78);
        return t < 0.5 ? mix(mint, lavender, t * 2.0) : mix(lavender, pink, (t - 0.5) * 2.0);
    }

    vertex PointOut point_vertex(const device packed_float3 *points [[buffer(0)]],
                                 constant Uniforms &u [[buffer(1)]],
                                 uint vid [[vertex_id]]) {
        const float3 p = float3(points[vid]);
        PointOut out;
        out.position = u.viewProjection * (u.worldToRender * float4(p, 1.0));
        const float h = dot(p, u.up.xyz);
        const float t = saturate((h - u.heightRange.x) / max(1e-4, u.heightRange.y - u.heightRange.x));
        out.color = float4(pastel(t), 0.95);
        out.pointSize = u.pointSize * clamp(2.0 / max(out.position.w, 0.05), 0.6, 1.6);
        return out;
    }

    fragment float4 point_fragment(PointOut in [[stage_in]], float2 pc [[point_coord]]) {
        const float d = length(pc - 0.5);
        if (d > 0.5) discard_fragment();
        const float soft = smoothstep(0.5, 0.3, d);
        return float4(in.color.rgb * (0.85 + 0.15 * soft), in.color.a * soft);
    }

    vertex LineOut line_vertex(const device LineVertex *vertices [[buffer(0)]],
                               constant Uniforms &u [[buffer(1)]],
                               uint vid [[vertex_id]]) {
        LineOut out;
        out.position = u.viewProjection * (u.worldToRender * float4(float3(vertices[vid].position), 1.0));
        out.color = float4(vertices[vid].color);
        return out;
    }

    fragment float4 line_fragment(LineOut in [[stage_in]]) {
        return in.color;
    }
    """
}
