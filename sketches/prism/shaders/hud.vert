#version 410
uniform vec2 u_res;
layout(location = 0) in vec4 a_rect;
layout(location = 1) in vec4 a_tint;
out vec4 v_tint;
void main() {
    vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1);
    vec2 px = a_rect.xy + corner * a_rect.zw;
    vec2 ndc = (px / u_res) * 2.0 - 1.0;
    ndc.y = -ndc.y;
    gl_Position = vec4(ndc, 0.0, 1.0);
    v_tint = a_tint;
}
