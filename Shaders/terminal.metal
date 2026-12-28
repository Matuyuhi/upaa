// Draws terminal cells. Each cell is one instance, drawn in two passes: background (including the lines) and glyph.
// Two passes so that the right half of a full-width glyph is not erased by the neighboring cell's background.
#include <metal_stdlib>
using namespace metal;

// Same layout as Cell in core/src/render/Cell.zig (32 bytes).
struct Cell {
    ushort2 pos;
    ushort2 glyph_pos;
    ushort2 glyph_size;
    short2 glyph_offset;
    uchar4 fg;
    uchar4 bg;
    uchar4 underline_color;
    uint flags;
};

// The values of Cell.Flags in core/src/render/Cell.zig that are drawn.
constant uint cell_underline = 1 << 0;
// The edges of the cell a cursor that is not a filled block draws.
constant uint cell_cursor_left = 1 << 2;
constant uint cell_cursor_top = 1 << 3;
constant uint cell_cursor_right = 1 << 4;
constant uint cell_cursor_bottom = 1 << 5;
constant uint cell_underline_double = 1 << 6;
constant uint cell_underline_curly = 1 << 7;
constant uint cell_underline_dotted = 1 << 8;
constant uint cell_underline_dashed = 1 << 9;
constant uint cell_strikethrough = 1 << 10;
constant uint cell_overline = 1 << 11;
constant uint cell_faint = 1 << 12;
constant uint cell_converting = 1 << 14;
constant uint cell_color = 1 << 15;

// How much of faint text (SGR 2) and its lines is drawn.
constant float faint_strength = 0.5;
// In underline thicknesses: from the top of a double underline's upper line to the top of its lower one, and how far
// a curly underline goes above and below its middle.
constant float double_step = 2.0;
constant float curl_height = 1.0;
// A dotted underline's dots and the gaps between them are each one thickness wide, stretched so a whole number fits
// the cell. A dashed one leaves the middle of the cell open, this much of its width.
constant float dot_period = 2.0;
constant float dash_gap = 1.0 / 3.0;
// Under text an input method converts, how thick the underline of the clause being converted is, and a dotted one under
// the rest, in cell heights. At least as thick as the other lines.
constant float clause_line = 0.1;
constant float clause_dots = 0.06;

struct Uniforms {
    float2 viewport_px;
    float2 cell_px;
    float2 atlas_px;
    // From the top-left of the drawing target to the top-left of the grid (margin).
    float2 origin_px;
    // From the top edge of the cell to the top edge of the underline (x), the thickness of every line (y), and from
    // the top edge of the cell to the top edge of the line through the text (z).
    float3 lines_px;
    // The default background color, with the opacity it is drawn at in alpha.
    float4 background;
    // The color of the cursor's edges, as thick as the underline.
    float4 cursor;
};

struct Varyings {
    float4 position [[position]];
    float4 color;
    float2 uv;
    uint flags [[flat]];
    // Used only when drawing a glyph with its own colors (cell_color): from its red to its green in the atlas, from that to
    // its blue, and from that to its alpha.
    float2 next_channel [[flat]];
    // Used only when drawing the background. Position within the cell, and the colors of the cell's underlines and of its
    // other lines.
    float2 cell_xy;
    float4 underline_color [[flat]];
    float4 line_color [[flat]];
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
    out.flags = cell.flags;
    out.next_channel = float2(0.0);
    out.cell_xy = corner(vertex_id) * u.cell_px;
    out.line_color = float4(cell.fg) / 255.0;
    out.underline_color = cell.underline_color.a == 0 ? out.line_color : float4(cell.underline_color) / 255.0;
    float edge = u.lines_px.y;
    out.cursor_edges = float4((cell.flags & cell_cursor_left) != 0 ? edge : 0.0,
                              (cell.flags & cell_cursor_top) != 0 ? edge : 0.0,
                              u.cell_px.x - ((cell.flags & cell_cursor_right) != 0 ? edge : 0.0),
                              u.cell_px.y - ((cell.flags & cell_cursor_bottom) != 0 ? edge : 0.0));
    out.cursor_color = u.cursor;
    return out;
}

// 1 where y is in the line whose top edge is at top, 0 elsewhere.
static float band(float y, float top, float thickness) {
    return y >= top && y < top + thickness ? 1.0 : 0.0;
}

// How much of the pixel at xy within the cell the cell's underlines (x) and its other lines (y) cover (0 to 1). cell and
// lines_px are Uniforms's.
static float2 lines(uint flags, float2 xy, float2 cell, float3 lines_px) {
    float top = lines_px.x;
    float thickness = lines_px.y;
    if ((flags & cell_converting) != 0) {
        thickness = max(thickness, round(cell.y * ((flags & cell_underline_dotted) != 0 ? clause_dots : clause_line)));
        top = min(top, cell.y - thickness);
    }
    float under = band(xy.y, top, thickness);
    float cover = 0.0;
    if ((flags & (cell_underline | cell_underline_double)) != 0) cover = under;
    if ((flags & cell_underline_double) != 0) cover = max(cover, band(xy.y, top - double_step * thickness, thickness));
    if ((flags & cell_underline_curly) != 0) {
        // One wave per cell, so it joins the next cell's. Its lowest point is the bottom of the plain underline.
        float height = curl_height * thickness;
        float middle = top + 0.5 * thickness - height + height * sin(xy.x / cell.x * 2.0 * M_PI_F);
        cover = max(cover, saturate(0.5 + 0.5 * thickness - abs(xy.y - middle)));
    }
    if ((flags & cell_underline_dotted) != 0) {
        float period = cell.x / max(1.0, round(cell.x / (dot_period * thickness)));
        cover = max(cover, fract(xy.x / period) < 0.5 ? under : 0.0);
    }
    if ((flags & cell_underline_dashed) != 0) cover = max(cover, abs(xy.x / cell.x - 0.5) >= 0.5 * dash_gap ? under : 0.0);
    float other = 0.0;
    if ((flags & cell_strikethrough) != 0) other = band(xy.y, lines_px.z, thickness);
    if ((flags & cell_overline) != 0) other = max(other, band(xy.y, 0.0, thickness));
    return float2(cover, other) * ((flags & cell_faint) != 0 ? faint_strength : 1.0);
}

fragment float4 background_fragment(Varyings in [[stage_in]],
                                    constant Uniforms &u [[buffer(1)]]) {
    bool on_cursor = any(in.cell_xy < in.cursor_edges.xy) || any(in.cell_xy >= in.cursor_edges.zw);
    float2 cover = lines(in.flags, in.cell_xy, u.cell_px, u.lines_px);
    float4 line_color = cover.x > cover.y ? in.underline_color : in.line_color;
    return on_cursor ? in.cursor_color : mix(in.color, line_color, max(cover.x, cover.y));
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
    if ((cell.flags & cell_faint) != 0) out.color.a *= faint_strength;
    out.uv = (float2(cell.glyph_pos) + corner(vertex_id) * size) / u.atlas_px;
    out.flags = cell.flags;
    out.next_channel = float2(size.x / u.atlas_px.x, 0.0);
    out.cell_xy = float2(0.0);
    out.underline_color = float4(0.0);
    out.line_color = float4(0.0);
    out.cursor_edges = float4(0.0);
    out.cursor_color = float4(0.0);
    return out;
}

fragment float4 glyph_fragment(Varyings in [[stage_in]],
                               texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler nearest(coord::normalized, filter::nearest);
    float first = atlas.sample(nearest, in.uv).r;
    if ((in.flags & cell_color) == 0) return float4(in.color.rgb, in.color.a * first);
    float3 color = float3(first, atlas.sample(nearest, in.uv + in.next_channel).r, atlas.sample(nearest, in.uv + 2.0 * in.next_channel).r);
    float alpha = atlas.sample(nearest, in.uv + 3.0 * in.next_channel).r;
    // Premultiplied by alpha in the atlas, and the blending multiplies by it.
    return alpha > 0.0 ? float4(color / alpha, in.color.a * alpha) : float4(0.0);
}
