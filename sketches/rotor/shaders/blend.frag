#version 410
uniform sampler2D fresh;
uniform float share;
out vec4 color;
void main() { color = vec4(texelFetch(fresh, ivec2(gl_FragCoord.xy), 0).rg, 0.0, share); }
