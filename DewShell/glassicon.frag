#version 440
// Drizzle-style Inverse Liquid Glass Icon shader for Qt6 ShaderEffect.
// Build: qsb --qt6 -o glassicon.frag.qsb glassicon.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float glassMode;    // 0 = off, 2 = inverse
    float darkMode;     // 0 = light, 1 = dark
};

layout(binding = 1) uniform sampler2D source;

float sd_round_box(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
    vec2 uv = qt_TexCoord0;
    if (glassMode < 0.5) {
        vec4 c = texture(source, uv);
        fragColor = c * qt_Opacity;
        return;
    }

    vec2 local = uv * itemSize;
    float r = min(itemSize.x, itemSize.y) * 0.225;
    float d = sd_round_box(local - itemSize * 0.5, itemSize * 0.5 - vec2(1.0), r);
    float tile_mask = smoothstep(0.85, -0.85, d);
    float rim = smoothstep(-1.6, -0.4, d) * (1.0 - smoothstep(-0.2, 0.8, d));
    float ny = clamp(uv.y, 0.0, 1.0);

    // Adaptive frosted squircle tile
    vec3 tile_top = darkMode > 0.5 ? vec3(0.22, 0.24, 0.28) : vec3(0.92, 0.94, 0.98);
    vec3 tile_bot = darkMode > 0.5 ? vec3(0.12, 0.13, 0.16) : vec3(0.76, 0.79, 0.85);
    vec3 tile_rgb = mix(tile_top, tile_bot, ny);
    float tile_alpha = darkMode > 0.5 ? mix(0.42, 0.28, ny) : mix(0.32, 0.18, ny);
    float rim_alpha = mix(0.55, 0.18, ny) * rim;

    // Sample slightly inset icon texture for crisp inverse monochrome glyph
    vec2 icon_uv = (uv - 0.5) * 1.14 + 0.5;
    float in_bounds = step(0.0, icon_uv.x) * step(icon_uv.x, 1.0)
                    * step(0.0, icon_uv.y) * step(icon_uv.y, 1.0);
    vec2 clamped_uv = clamp(icon_uv, 0.002, 0.998);
    vec4 c = texture(source, clamped_uv) * in_bounds;

    float luma = dot(c.rgb, vec3(0.299, 0.587, 0.114));
    float step_uv = 0.018;
    float l_r = dot(texture(source, clamp(clamped_uv + vec2( step_uv, 0.0), 0.002, 0.998)).rgb, vec3(0.299, 0.587, 0.114));
    float l_l = dot(texture(source, clamp(clamped_uv + vec2(-step_uv, 0.0), 0.002, 0.998)).rgb, vec3(0.299, 0.587, 0.114));
    float l_u = dot(texture(source, clamp(clamped_uv + vec2(0.0,  step_uv), 0.002, 0.998)).rgb, vec3(0.299, 0.587, 0.114));
    float l_d = dot(texture(source, clamp(clamped_uv + vec2(0.0, -step_uv), 0.002, 0.998)).rgb, vec3(0.299, 0.587, 0.114));
    float avg_luma = (l_r + l_l + l_u + l_d) * 0.25;
    float edge = clamp(abs(luma - avg_luma) * 3.8, 0.0, 1.0);

    // Inverse glyph extraction: dark/detailed regions become bright frosted silver, bright fills stay subtle
    float inv_luma = 1.0 - luma;
    float glyph_strength = smoothstep(0.20, 0.88, inv_luma * 0.78 + edge * 0.65);
    float glyph_alpha = c.a * clamp(glyph_strength * 0.92, 0.0, 0.94);
    vec3 glyph_rgb = (darkMode > 0.5 ? vec3(0.95, 0.97, 1.0) : vec3(0.14, 0.16, 0.20)) * (0.86 + 0.14 * (1.0 - ny));

    vec3 out_rgb = mix(tile_rgb, glyph_rgb, glyph_alpha);
    float out_alpha = max(tile_alpha, glyph_alpha);
    out_rgb = mix(out_rgb, vec3(1.0), rim_alpha);
    out_alpha = max(out_alpha, rim_alpha);

    float final_a = out_alpha * tile_mask * qt_Opacity;
    fragColor = vec4(out_rgb * final_a, final_a);
}
