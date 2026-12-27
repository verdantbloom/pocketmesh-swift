#include <metal_stdlib>
using namespace metal;

// Must match Renderer.Uniforms.
struct Uniforms {
    float4x4 clip;
    // The camera axes.
    float4 right;
    float4 up;
    float4 viewer;
    float2 viewport;  // pixels
    float size;       // pixels
    float lift;       // clip space
};

struct SurfaceVertex {
    packed_float3 position;
    packed_float3 normal;
    packed_float3 color;
};

struct SurfaceFragment {
    float4 position [[position]];
    float3 normal;
    float3 color;
};

vertex SurfaceFragment surface_vertex(
    uint id [[vertex_id]], const device SurfaceVertex* vertices [[buffer(0)]], constant Uniforms& u [[buffer(1)]])
{
    const float3 n = vertices[id].normal;
    SurfaceFragment out;
    out.position = u.clip * float4(float3(vertices[id].position), 1);
    out.normal = float3(dot(n, u.right.xyz), dot(n, u.up.xyz), dot(n, u.viewer.xyz));
    out.color = vertices[id].color;
    return out;
}

fragment float4 surface_fragment(SurfaceFragment in [[stage_in]])
{
    // Open meshes show their back sides, which are lit like front sides.
    float3 n = normalize(in.normal);
    if (n.z < 0) { n = -n; }
    // The light moves with the viewer and comes from the upper left.
    const float light = 0.30 + 0.70 * saturate(dot(n, normalize(float3(-0.30, 0.40, 0.85))));
    return float4(in.color * light, 1);
}

struct FlatFragment {
    float4 position [[position]];
    float3 color;
};

struct End {
    packed_float3 position;
    packed_float3 color;
};

// Metal's own lines are one pixel wide. Each line is drawn as a rectangle of four corners instead.
vertex FlatFragment line_vertex(
    uint corner [[vertex_id]], uint line [[instance_id]], const device End* ends [[buffer(0)]],
    constant Uniforms& u [[buffer(1)]])
{
    const float4 a = u.clip * float4(float3(ends[line * 2].position), 1);
    const float4 b = u.clip * float4(float3(ends[line * 2 + 1].position), 1);
    const float2 along = (b.xy - a.xy) * u.viewport;
    const float size = length(along);
    const float2 unit = size > 0 ? along / size : float2(1, 0);
    float4 position = (corner & 2) ? b : a;
    position.xy += float2(-unit.y, unit.x) * ((corner & 1) ? 1.0 : -1.0) * u.size / u.viewport;
    position.z -= u.lift;
    return { position, ends[line * 2].color };
}

// A square around each vertex.
vertex FlatFragment point_vertex(
    uint corner [[vertex_id]], uint point [[instance_id]], const device End* points [[buffer(0)]],
    constant Uniforms& u [[buffer(1)]])
{
    float4 position = u.clip * float4(float3(points[point].position), 1);
    position.xy += float2((corner & 1) ? 1.0 : -1.0, (corner & 2) ? 1.0 : -1.0) * u.size / u.viewport;
    position.z -= u.lift;
    return { position, points[point].color };
}

fragment float4 flat_fragment(FlatFragment in [[stage_in]]) { return float4(in.color, 1); }
