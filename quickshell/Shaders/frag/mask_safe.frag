#version 450

// A rounded rectangle, or a concave corner, for windows under Hyprland's blur mask: the mask blurs a pixel fully or not
// at all, so no edge pixel may end up between its cut-off and the full paint.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float widthPx;
    float heightPx;
    float padPx;        // room around the shape for its antialiasing
    float borderWidth;
    float cut;          // alpha above which a pixel is blurred
    float shadow;       // alpha of a shadow just outside the shape
    float layers;       // how many of these edges are painted over each other
    float outerShadow;  // 1 when the shadow is another shape's and doesn't fade out under this edge
    vec4 cornerRadius;  // topLeft, topRight, bottomRight, bottomLeft
    vec4 disc;          // center and radii of the ellipse cut from a concave corner; z = 0 for a rounded rectangle
    vec4 fillColor;     // straight (non-premultiplied) rgba
    vec4 borderColor;   // straight rgba
} ubuf;

float sdShape(vec2 px, vec2 size) {
    vec2 hs = size * 0.5;
    vec2 p = px - hs;
    vec4 r = ubuf.cornerRadius;
    float rr = (p.x >= 0.0) ? (p.y >= 0.0 ? r.z : r.y) : (p.y >= 0.0 ? r.w : r.x);
    rr = clamp(rr, 0.0, min(hs.x, hs.y));
    vec2 q = abs(p) - hs + rr;
    float d = min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - rr;
    if (ubuf.disc.z <= 0.0)
        return d;
    vec2 e = px - ubuf.disc.xy;
    float k0 = length(e / ubuf.disc.zw);
    float k1 = length(e / (ubuf.disc.zw * ubuf.disc.zw));
    return max(d, -k0 * (k0 - 1.0) / max(k1, 1e-6));
}

void main() {
    vec2 size = vec2(ubuf.widthPx, ubuf.heightPx) - 2.0 * ubuf.padPx;
    vec2 px = qt_TexCoord0 * vec2(ubuf.widthPx, ubuf.heightPx) - ubuf.padPx;
    // One device pixel in item units, also under rotation.
    float pix = max(length(vec2(dFdx(px.x), dFdy(px.x))), 1e-4);
    float d = sdShape(px, size);
    float cov = clamp(0.5 - d / pix, 0.0, 1.0);
    if (cov <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }
    vec4 fill = vec4(ubuf.fillColor.rgb, 1.0) * ubuf.fillColor.a;
    vec4 col = fill * cov;
    if (ubuf.borderWidth > 0.0 && ubuf.borderColor.a > 0.0) {
        // Rounded to device pixels, and painted instead of the fill, both as Rectangle does.
        float bw = max(1.0, floor(ubuf.borderWidth / pix + 0.5)) * pix;
        float inner = clamp(0.5 - (d + bw) / pix, 0.0, 1.0);
        col = vec4(ubuf.borderColor.rgb, 1.0) * (ubuf.borderColor.a * (cov - inner)) + fill * inner;
    }
    float full = col.a / cov;
    // The shadow fades out under the shape over two device pixels, as elevation_rect.frag paints it.
    float under = ubuf.shadow * max(smoothstep(-pix, pix, d), ubuf.outerShadow);
    // Room for 8-bit rounding.
    float cap = clamp((ubuf.cut - 1.5 / 255.0 - under) / max(1.0 - under, 1e-3), 0.0, 1.0);
    cap = 1.0 - pow(1.0 - cap, 1.0 / ubuf.layers);
    if (cov < 1.0 && col.a > cap)
        col *= (col.a < (cap + full) * 0.5 ? cap : full) / col.a;
    fragColor = col * ubuf.qt_Opacity;
}
