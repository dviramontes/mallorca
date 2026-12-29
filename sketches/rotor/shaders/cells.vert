#version 410
in vec4 rect;
in vec4 tint;
in float glyph;
out vec2 uv;
out vec4 color;
flat out float solid;
void main() {
    vec2 c = vec2(gl_VertexID & 1, gl_VertexID >> 1);
    vec2 p = (rect.xy + c * rect.zw) / vec2(1080.0, 1920.0) * 2.0 - 1.0;
    gl_Position = vec4(p.x, -p.y, 0.0, 1.0);
    uv = vec2((glyph + c.x) / 95.0, c.y);
    color = tint;
    solid = glyph < 0.0 ? 1.0 : 0.0;
}
