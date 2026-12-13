// Draws terminal cells. Each cell is one instance, drawn in two passes: background (including underline) and glyph.
// Two passes so that the right half of a full-width glyph is not erased by the neighboring cell's background.
#include <metal_stdlib>
using namespace metal;

// Same layout as Cell in core/src/render/Cell.zig (28 bytes).
struct Cell {
    ushort2 pos;
    ushort2 glyph_pos;
    ushort2 glyph_size;
    short2 glyph_offset;
    uchar4 fg;
    uchar4 bg;
    uint flags;
};

constant uint cell_underline = 1 << 0;
// The edges of the cell a cursor that is not a filled block draws.
constant uint cell_cursor_left = 1 << 2;
constant uint cell_cursor_top = 1 << 3;
constant uint cell_cursor_right = 1 << 4;
constant uint cell_cursor_bottom = 1 << 5;

struct Uniforms {
    float2 viewport_px;
    float2 cell_px;
    float2 atlas_px;
    // From the top-left of the drawing target to the top-left of the grid (margin).
    float2 origin_px;
    // From the top edge of the cell to the top edge of the underline (x), and the underline thickness (y).
    float2 underline_px;
    // The default background color, with the opacity it is drawn at in alpha.
    float4 background;
    // The color of the cursor's edges, as thick as the underline.
    float4 cursor;
};

struct Varyings {
    float4 position [[position]];
    float4 color;
    float2 uv;
    // Used only when drawing the background. Position within the cell, the underline band (top and bottom; an empty range if there is no underline), and color.
    float2 cell_xy;
    float2 underline_band [[flat]];
    float4 underline_color [[flat]];
    // Where the cursor's edges end on the left and at the top, and begin on the right and at the bottom (x, y, z, w);
    // the cell's own edge where the cursor has none there. And the cursor's color.
    float4 cursor_edges [[flat]];
    float4 cursor_color [[flat]];
};

// Quad made of a 4-vertex triangle strip.
static float2 corner(uint vertex_id) {
    return float2(vertex_id & 1, vertex_id >> 1);
}

// Converts top-left-origin pixel coordinates to clip space.
static float4 clip(float2 px, float2 viewport_px) {
    float2 ndc = px / viewport_px * 2.0 - 1.0;
    return float4(ndc.x, -ndc.y, 0.0, 1.0);
}

vertex Varyings background_vertex(uint vertex_id [[vertex_id]],
                                  uint instance_id [[instance_id]],
                                  const device Cell *cells [[buffer(0)]],
                                  constant Uniforms &u [[buffer(1)]]) {
    Cell cell = cells[instance_id];
    float2 px = u.origin_px + (float2(cell.pos) + corner(vertex_id)) * u.cell_px;
    Varyings out;
    out.position = clip(px, u.viewport_px);
    // A cell on the default background lets what is behind the view show through. Premultiplied by alpha.
    float4 bg = float4(cell.bg) / 255.0;
    float alpha = all(abs(bg.rgb - u.background.rgb) < 0.5 / 255.0) ? u.background.a : bg.a;
    out.color = float4(bg.rgb * alpha, alpha);
    out.uv = float2(0.0);
    out.cell_xy = corner(vertex_id) * u.cell_px;
    bool underlined = (cell.flags & cell_underline) != 0;
    out.underline_band = underlined ? float2(u.underline_px.x, u.underline_px.x + u.underline_px.y) : float2(0.0);
    out.underline_color = float4(cell.fg) / 255.0;
    float edge = u.underline_px.y;
    out.cursor_edges = float4((cell.flags & cell_cursor_left) != 0 ? edge : 0.0,
                              (cell.flags & cell_cursor_top) != 0 ? edge : 0.0,
                              u.cell_px.x - ((cell.flags & cell_cursor_right) != 0 ? edge : 0.0),
                              u.cell_px.y - ((cell.flags & cell_cursor_bottom) != 0 ? edge : 0.0));
    out.cursor_color = u.cursor;
    return out;
}

fragment float4 background_fragment(Varyings in [[stage_in]]) {
    bool on_cursor = any(in.cell_xy < in.cursor_edges.xy) || any(in.cell_xy >= in.cursor_edges.zw);
    bool on_underline = in.cell_xy.y >= in.underline_band.x && in.cell_xy.y < in.underline_band.y;
    return on_cursor ? in.cursor_color : on_underline ? in.underline_color : in.color;
}

vertex Varyings glyph_vertex(uint vertex_id [[vertex_id]],
                             uint instance_id [[instance_id]],
                             const device Cell *cells [[buffer(0)]],
                             constant Uniforms &u [[buffer(1)]]) {
    Cell cell = cells[instance_id];
    float2 size = float2(cell.glyph_size);
    float2 origin = u.origin_px + float2(cell.pos) * u.cell_px + float2(cell.glyph_offset);
    float2 px = origin + corner(vertex_id) * size;
    Varyings out;
    // A glyph of size 0 has zero area, so nothing is drawn.
    out.position = clip(px, u.viewport_px);
    out.color = float4(cell.fg) / 255.0;
    out.uv = (float2(cell.glyph_pos) + corner(vertex_id) * size) / u.atlas_px;
    out.cell_xy = float2(0.0);
    out.underline_band = float2(0.0);
    out.underline_color = float4(0.0);
    out.cursor_edges = float4(0.0);
    out.cursor_color = float4(0.0);
    return out;
}

fragment float4 glyph_fragment(Varyings in [[stage_in]],
                               texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler nearest(coord::normalized, filter::nearest);
    float coverage = atlas.sample(nearest, in.uv).r;
    return float4(in.color.rgb, in.color.a * coverage);
}
