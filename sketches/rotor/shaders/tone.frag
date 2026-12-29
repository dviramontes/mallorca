#version 410
uniform sampler2D image;
uniform int ink;
uniform vec3 dark, light, newer, older;
in vec2 uv;
out vec4 color;
void main() {
    vec2 d = texture(image, vec2(uv.x, 1.0 - uv.y)).rg;
    vec3 stain = d.x * (1.0 - newer * 0.55) + d.y * (1.0 - older * 0.45);
    vec3 glow = d.x * newer + d.y * older;
    color = vec4(ink == 1 ? light * exp(-stain * 1.1) : dark + (1.0 - dark) * (1.0 - exp(-glow * 1.25)), 1.0);
}
