#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float widthPx;
    float heightPx;
    float radiusPx;
} ubuf;

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 halfSize = vec2(ubuf.widthPx, ubuf.heightPx) * 0.5;
    float radius = min(ubuf.radiusPx, min(halfSize.x, halfSize.y));
    vec2 corner = abs((qt_TexCoord0 - 0.5) * halfSize * 2.0) - halfSize + radius;
    float distance = length(max(corner, 0.0)) + min(max(corner.x, corner.y), 0.0) - radius;
    float coverage = clamp(0.5 - distance, 0.0, 1.0);
    fragColor = texture(source, qt_TexCoord0) * coverage * ubuf.qt_Opacity;
}
