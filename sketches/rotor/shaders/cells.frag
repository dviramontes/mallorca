#version 410
uniform sampler2D font;
in vec2 uv;
in vec4 color;
flat in float solid;
out vec4 pixel;
void main() { pixel = vec4(color.rgb, color.a * (solid > 0.5 ? 1.0 : texture(font, uv).r)); }
